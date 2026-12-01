-- Restore anonymous matchmaking anti-abuse limits while retaining Phase 5 block exclusion.
-- This follow-up preserves the block migration's active-conversation and stale-queue handling.
begin;

do $preflight$
begin
  if to_regclass('public.chat_match_queue') is null
     or to_regclass('public.chat_match_rate_limits') is null
     or to_regclass('public.chat_user_blocks') is null
     or to_regclass('public.chat_private_conversations') is null then
    raise exception 'Required anonymous chat matchmaking tables are missing; aborting migration';
  end if;
end
$preflight$;

create or replace function public.chat_match_start(p_nickname text)
returns table (matched boolean, out_conversation_id uuid, out_partner_nickname text)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_self public.chat_match_queue%rowtype;
  v_partner public.chat_match_queue%rowtype;
  v_rate public.chat_match_rate_limits%rowtype;
  v_conversation uuid;
begin
  if v_uid is null
     or coalesce((select auth.jwt() ->> 'is_anonymous'), 'false') <> 'true' then
    raise exception 'Anonymous sign-in required' using errcode = '42501';
  end if;
  if p_nickname is null or p_nickname !~ '^[A-Za-z][A-Za-z0-9_-]{2,19}$' then
    raise exception 'Invalid nickname' using errcode = '22023';
  end if;

  -- Serialize joins, leaves, and block inserts with the same production lock.
  perform pg_catalog.pg_advisory_xact_lock(784221);

  delete from public.chat_match_queue q
  where q.status = 'waiting'
    and q.queued_at < pg_catalog.now() - interval '15 minutes';

  -- An active matched conversation is returned as-is, as in the block migration.
  select q.* into v_self
  from public.chat_match_queue q
  join public.chat_private_conversations c on c.id = q.conversation_id
  where q.user_id = v_uid
    and q.status = 'matched'
    and c.ended_at is null
  limit 1;

  if found then
    return query
      select true, v_self.conversation_id,
        coalesce(
          (select q2.nickname from public.chat_match_queue q2
           where q2.user_id = v_self.matched_user_id),
          'CampusMate'
        );
    return;
  end if;

  -- Remove stale matched rows before treating this as a fresh queue entry.
  delete from public.chat_match_queue q
  where q.user_id = v_uid
    and q.status = 'matched'
    and not exists (
      select 1
      from public.chat_private_conversations c
      where c.id = q.conversation_id
        and c.ended_at is null
    );

  -- Preserve an existing waiting row; polling it must not consume an attempt.
  select q.* into v_self
  from public.chat_match_queue q
  where q.user_id = v_uid
    and q.status = 'waiting'
  for update;

  if not found then
    insert into public.chat_match_rate_limits
      (user_id, window_started_at, attempts, last_join_at)
    values (v_uid, pg_catalog.now(), 0, null)
    on conflict (user_id) do nothing;

    select r.* into v_rate
    from public.chat_match_rate_limits r
    where r.user_id = v_uid
    for update;

    if not v_rate.allow_immediate_next
       and v_rate.last_join_at is not null
       and v_rate.last_join_at > pg_catalog.now() - interval '15 seconds' then
      raise exception 'Please wait a few seconds before joining the queue again.'
        using errcode = 'P0001';
    end if;

    if v_rate.window_started_at > pg_catalog.now() - interval '10 minutes'
       and v_rate.attempts >= 8 then
      raise exception 'Too many matching attempts. Please try again later.'
        using errcode = 'P0001';
    end if;

    update public.chat_match_rate_limits
    set attempts = case
          when window_started_at <= pg_catalog.now() - interval '10 minutes' then 1
          else attempts + 1
        end,
        window_started_at = case
          when window_started_at <= pg_catalog.now() - interval '10 minutes' then pg_catalog.now()
          else window_started_at
        end,
        last_join_at = pg_catalog.now(),
        allow_immediate_next = false
    where user_id = v_uid;

    insert into public.chat_match_queue (user_id, nickname, status, queued_at)
    values (v_uid, p_nickname, 'waiting', pg_catalog.now())
    on conflict (user_id) do update
      set nickname = excluded.nickname,
          status = 'waiting',
          conversation_id = null,
          matched_user_id = null,
          queued_at = excluded.queued_at;
  else
    update public.chat_match_queue
    set nickname = p_nickname
    where user_id = v_uid
      and status = 'waiting';
  end if;

  select q.* into v_partner
  from public.chat_match_queue q
  where q.status = 'waiting'
    and q.user_id <> v_uid
    and not exists (
      select 1
      from public.chat_user_blocks b
      where (b.blocker_id = v_uid and b.blocked_id = q.user_id)
         or (b.blocker_id = q.user_id and b.blocked_id = v_uid)
    )
  order by q.queued_at
  limit 1
  for update skip locked;

  if not found then
    return query select false, null::uuid, null::text;
    return;
  end if;

  v_conversation := pg_catalog.gen_random_uuid();
  insert into public.chat_private_conversations (id, user_a, user_b)
  values (v_conversation, v_partner.user_id, v_uid);

  update public.chat_match_queue
  set status = 'matched',
      conversation_id = v_conversation,
      matched_user_id = v_uid
  where user_id = v_partner.user_id
    and status = 'waiting';

  if not found then
    delete from public.chat_private_conversations
    where id = v_conversation;

    -- The advisory lock should make this unreachable, but retain safe recovery.
    insert into public.chat_match_queue (user_id, nickname, status, queued_at)
    values (v_uid, p_nickname, 'waiting', pg_catalog.now())
    on conflict (user_id) do update
      set nickname = excluded.nickname,
          status = 'waiting',
          conversation_id = null,
          matched_user_id = null,
          queued_at = excluded.queued_at;

    return query select false, null::uuid, null::text;
    return;
  end if;

  update public.chat_match_queue
  set status = 'matched',
      conversation_id = v_conversation,
      matched_user_id = v_partner.user_id
  where user_id = v_uid
    and status = 'waiting';

  return query select true, v_conversation, v_partner.nickname;
end
$function$;

revoke all on function public.chat_match_start(text) from public, anon;
grant execute on function public.chat_match_start(text) to authenticated;

commit;
