begin;
CREATE OR REPLACE FUNCTION public.chat_match_start(p_nickname text)
 RETURNS TABLE(matched boolean, out_conversation_id uuid, out_partner_nickname text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  v_nickname text;
  v_self public.chat_match_queue%rowtype;
  v_partner public.chat_match_queue%rowtype;
  v_conversation uuid;
  v_rate public.chat_match_rate_limits%rowtype;
  v_has_queue boolean := false;
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;
  if not public.is_my_college_feature_enabled('anonchat') then
    raise exception 'Anonymous Chat is currently disabled for your college' using errcode = '42501';
  end if;
  v_nickname := public.get_or_create_chat_nickname();

  perform pg_catalog.pg_advisory_xact_lock(784221);
  delete from public.chat_match_queue q
  where q.status = 'waiting'
    and q.queued_at < pg_catalog.now() - interval '15 minutes';

  select q.* into v_self
  from public.chat_match_queue q
  where q.user_id = v_uid
  limit 1;
  v_has_queue := found;

  if v_has_queue and v_self.status = 'matched' and v_self.conversation_id is not null
     and exists (
       select 1 from public.chat_private_conversations c
       where c.id = v_self.conversation_id and c.ended_at is null
     ) then
    return query select true, v_self.conversation_id,
      coalesce((select q2.nickname from public.chat_match_queue q2
                where q2.user_id = v_self.matched_user_id), 'CampusMate');
    return;
  end if;

  if v_has_queue and v_self.status = 'matched' then
    delete from public.chat_match_queue q where q.user_id = v_uid;
    v_has_queue := false;
  end if;

  -- Existing waiting users may poll without consuming another join attempt.
  if not v_has_queue then
    insert into public.chat_match_rate_limits(user_id, window_started_at, attempts, last_join_at)
    values (v_uid, pg_catalog.now(), 0, null)
    on conflict (user_id) do nothing;
    select * into v_rate
    from public.chat_match_rate_limits
    where user_id = v_uid
    for update;

    if not v_rate.allow_immediate_next and v_rate.last_join_at is not null
       and v_rate.last_join_at > pg_catalog.now() - interval '15 seconds' then
      raise exception 'Please wait a few seconds before joining the queue again.' using errcode = 'P0001';
    end if;
    if v_rate.window_started_at > pg_catalog.now() - interval '10 minutes'
       and v_rate.attempts >= 8 then
      raise exception 'Too many matching attempts. Please try again later.' using errcode = 'P0001';
    end if;
    update public.chat_match_rate_limits
    set attempts = case when window_started_at <= pg_catalog.now() - interval '10 minutes'
                        then 1 else attempts + 1 end,
        window_started_at = case when window_started_at <= pg_catalog.now() - interval '10 minutes'
                                  then pg_catalog.now() else window_started_at end,
        last_join_at = pg_catalog.now(),
        allow_immediate_next = false
    where user_id = v_uid;
  end if;

  select q.* into v_partner
  from public.chat_match_queue q
  where q.status = 'waiting'
    and q.user_id <> v_uid
    and not exists (
      select 1 from public.chat_user_blocks b
      where (b.blocker_id = v_uid and b.blocked_id = q.user_id)
         or (b.blocker_id = q.user_id and b.blocked_id = v_uid)
    )
  order by q.queued_at
  limit 1
  for update skip locked;

  if not found then
    insert into public.chat_match_queue(user_id, nickname, status, queued_at)
    values (v_uid, v_nickname, 'waiting', pg_catalog.now())
    on conflict (user_id) do update
      set nickname = excluded.nickname
      where public.chat_match_queue.status = 'waiting';
    return query select false, null::uuid, null::text;
    return;
  end if;

  delete from public.chat_match_queue where user_id = v_uid;
  v_conversation := pg_catalog.gen_random_uuid();
  insert into public.chat_private_conversations(id, user_a, user_b)
  values (v_conversation, v_partner.user_id, v_uid);

  update public.chat_match_queue
  set status = 'matched', conversation_id = v_conversation, matched_user_id = v_uid
  where user_id = v_partner.user_id and status = 'waiting';
  if not found then
    delete from public.chat_private_conversations where id = v_conversation;
    insert into public.chat_match_queue(user_id, nickname, status, queued_at)
    values (v_uid, v_nickname, 'waiting', pg_catalog.now())
    on conflict (user_id) do update
      set nickname = excluded.nickname, status = 'waiting',
          conversation_id = null, matched_user_id = null, queued_at = excluded.queued_at;
    return query select false, null::uuid, null::text;
    return;
  end if;

  insert into public.chat_match_queue(user_id, nickname, status, conversation_id, matched_user_id, queued_at)
  values (v_uid, v_nickname, 'matched', v_conversation, v_partner.user_id, pg_catalog.now())
  on conflict (user_id) do update
    set nickname = excluded.nickname, status = 'matched',
        conversation_id = excluded.conversation_id, matched_user_id = excluded.matched_user_id;
  return query select true, v_conversation, v_partner.nickname;
end;
$function$
;
commit;