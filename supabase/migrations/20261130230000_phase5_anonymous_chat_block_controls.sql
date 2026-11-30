-- Phase 5: anonymous chat blocking and safer random matching.
-- Blocks are private to the blocking anonymous identity. No student profile data
-- or cross-account identity mapping is introduced.
begin;

create table if not exists public.chat_user_blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default pg_catalog.now(),
  constraint chat_user_blocks_pk primary key (blocker_id, blocked_id),
  constraint chat_user_blocks_no_self check (blocker_id <> blocked_id)
);

alter table public.chat_user_blocks enable row level security;
revoke all on table public.chat_user_blocks from public, anon, authenticated;
grant select, insert, delete on table public.chat_user_blocks to authenticated;

drop policy if exists chat_user_blocks_read_own on public.chat_user_blocks;
create policy chat_user_blocks_read_own
on public.chat_user_blocks for select to authenticated
using (
  blocker_id = (select auth.uid())
  and coalesce((select auth.jwt() ->> 'is_anonymous'), 'false') = 'true'
);

drop policy if exists chat_user_blocks_insert_own on public.chat_user_blocks;
create policy chat_user_blocks_insert_own
on public.chat_user_blocks for insert to authenticated
with check (
  blocker_id = (select auth.uid())
  and coalesce((select auth.jwt() ->> 'is_anonymous'), 'false') = 'true'
);

drop policy if exists chat_user_blocks_delete_own on public.chat_user_blocks;
create policy chat_user_blocks_delete_own
on public.chat_user_blocks for delete to authenticated
using (
  blocker_id = (select auth.uid())
  and coalesce((select auth.jwt() ->> 'is_anonymous'), 'false') = 'true'
);

-- A block ends an active one-to-one conversation immediately. The same advisory
-- lock serializes this with matchmaking, preventing a race that rematches a pair.
create or replace function public.hapn_apply_anonymous_chat_block()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_target_is_anonymous boolean;
  v_conversation_ids uuid[];
begin
  if auth.uid() is null
     or auth.uid() <> new.blocker_id
     or coalesce(auth.jwt() ->> 'is_anonymous', 'false') <> 'true' then
    raise exception 'Anonymous chat sign-in required' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(784221);

  select coalesce(u.is_anonymous, false) into v_target_is_anonymous
  from auth.users u
  where u.id = new.blocked_id;

  if v_target_is_anonymous is not true then
    raise exception 'Only another anonymous chat participant can be blocked' using errcode = '42501';
  end if;

  select pg_catalog.array_agg(c.id) into v_conversation_ids
  from public.chat_private_conversations c
  where c.ended_at is null
    and ((c.user_a = new.blocker_id and c.user_b = new.blocked_id)
      or (c.user_a = new.blocked_id and c.user_b = new.blocker_id));

  if v_conversation_ids is not null then
    update public.chat_private_conversations
      set ended_at = pg_catalog.now()
      where id = any(v_conversation_ids) and ended_at is null;
    delete from public.chat_match_queue
      where conversation_id = any(v_conversation_ids);
  end if;

  return new;
end
$function$;

revoke all on function public.hapn_apply_anonymous_chat_block() from public, anon, authenticated;
drop trigger if exists hapn_apply_anonymous_chat_block on public.chat_user_blocks;
create trigger hapn_apply_anonymous_chat_block
before insert on public.chat_user_blocks
for each row execute function public.hapn_apply_anonymous_chat_block();

-- Preserve a user's queue position across polling, and never match either side
-- of a blocked pair. The advisory lock serializes queue changes and block writes.
create or replace function public.chat_match_start(p_nickname text)
returns table (matched boolean, out_conversation_id uuid, out_partner_nickname text)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_own public.chat_match_queue%rowtype;
  v_partner public.chat_match_queue%rowtype;
  v_conversation uuid;
begin
  if v_uid is null
     or coalesce((select auth.jwt() ->> 'is_anonymous'), 'false') <> 'true' then
    raise exception 'Anonymous sign-in required' using errcode = '42501';
  end if;
  if p_nickname is null or p_nickname !~ '^[A-Za-z][A-Za-z0-9_-]{2,19}$' then
    raise exception 'Invalid nickname' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(784221);

  select q.* into v_own
  from public.chat_match_queue q
  join public.chat_private_conversations c on c.id = q.conversation_id
  where q.user_id = v_uid and q.status = 'matched' and c.ended_at is null
  limit 1;
  if found then
    return query
      select true, v_own.conversation_id,
        coalesce((select q2.nickname from public.chat_match_queue q2
                  where q2.user_id = v_own.matched_user_id), 'CampusMate');
    return;
  end if;

  delete from public.chat_match_queue q
  where q.user_id = v_uid and q.status = 'matched'
    and not exists (
      select 1 from public.chat_private_conversations c
      where c.id = q.conversation_id and c.ended_at is null
    );

  select q.* into v_own
  from public.chat_match_queue q
  where q.user_id = v_uid and q.status = 'waiting'
  for update;

  if not found then
    insert into public.chat_match_queue(user_id, nickname, status, queued_at)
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
      where user_id = v_uid and status = 'waiting';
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
    return query select false, null::uuid, null::text;
    return;
  end if;

  v_conversation := pg_catalog.gen_random_uuid();
  insert into public.chat_private_conversations(id, user_a, user_b)
  values (v_partner.user_id, v_uid, v_conversation);
  -- The previous insert is intentionally replaced below with the canonical
  -- conversation column order to keep the UUID and participant IDs explicit.
  delete from public.chat_private_conversations where id = v_partner.user_id and user_a = v_uid;

  insert into public.chat_private_conversations(id, user_a, user_b)
  values (v_conversation, v_partner.user_id, v_uid);

  update public.chat_match_queue
    set status = 'matched', conversation_id = v_conversation, matched_user_id = v_uid
    where user_id = v_partner.user_id;
  update public.chat_match_queue
    set status = 'matched', conversation_id = v_conversation, matched_user_id = v_partner.user_id
    where user_id = v_uid;

  return query select true, v_conversation, v_partner.nickname;
end
$function$;

revoke all on function public.chat_match_start(text) from public, anon;
grant execute on function public.chat_match_start(text) to authenticated;

commit;
