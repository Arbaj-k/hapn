-- Unify new Hapn chat sessions with the primary Supabase Auth identity.
-- Existing anonymous Auth identities remain valid for backward compatibility;
-- no legacy users, messages, conversations, reports, or block records are deleted.
begin;

-- Keep the block-control table available even when the older phase migration
-- is still waiting in the production reconciliation queue.
create table if not exists public.chat_user_blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  blocked_nickname text not null default 'Blocked user'
    check (pg_catalog.char_length(blocked_nickname) between 2 and 20),
  created_at timestamptz not null default pg_catalog.now(),
  constraint chat_user_blocks_pk primary key (blocker_id, blocked_id),
  constraint chat_user_blocks_no_self check (blocker_id <> blocked_id)
);
alter table public.chat_user_blocks enable row level security;
revoke all on table public.chat_user_blocks from public, anon, authenticated;
grant select, insert, delete on table public.chat_user_blocks to authenticated;
create index if not exists chat_user_blocks_blocked_id_idx
  on public.chat_user_blocks(blocked_id, blocker_id);

create table if not exists public.chat_user_identities (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null,
  created_at timestamptz not null default pg_catalog.now(),
  constraint chat_user_identities_nickname_format
    check (
      nickname ~ '^[A-Z][a-z]{2,10}[A-Z][a-z]{2,10}[0-9]{2}
);
create unique index if not exists chat_user_identities_nickname_ci
  on public.chat_user_identities (pg_catalog.lower(nickname));
alter table public.chat_user_identities enable row level security;
revoke all on table public.chat_user_identities from public, anon, authenticated;

-- The server, not localStorage or a request parameter, assigns each account its
-- stable anonymous display nickname. Existing chat names are reused when safe.
create or replace function public.get_or_create_chat_nickname()
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_candidate text;
  v_adjectives text[] := array[
    'Blue','Quiet','Happy','Swift','Bright','Cosmic','Silver','Sunny',
    'Clever','Misty','Calm','Golden','Brave','Kind','Lucky','Velvet'
  ];
  v_nouns text[] := array[
    'Mango','Tiger','Comet','Panda','Fox','Falcon','Pixel','Cedar',
    'Otter','Star','River','Maple','Koala','Orbit','Robin','Cloud'
  ];
  v_attempt integer;
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  select i.nickname into v_candidate
  from public.chat_user_identities i
  where i.user_id = v_uid;

  if v_candidate is not null then
    return v_candidate;
  end if;

  -- Prefer a nickname already used by this account in the legacy chat tables.
  select prior.nickname into v_candidate
  from (
    select q.nickname, q.queued_at as used_at
    from public.chat_match_queue q where q.user_id = v_uid
    union all
    select m.nickname, m.created_at
    from public.chat_messages m where m.user_id = v_uid
    union all
    select m.nickname, m.created_at
    from public.chat_private_messages m where m.sender_id = v_uid
  ) prior
  where prior.nickname ~ '^[A-Z][a-z]{2,10}[A-Z][a-z]{2,10}[0-9]{2}
  order by prior.used_at desc
  limit 1;

  if v_candidate is not null then
    begin
      insert into public.chat_user_identities(user_id, nickname)
      values (v_uid, v_candidate)
      on conflict (user_id) do nothing;
    exception when unique_violation then
      v_candidate := null;
    end;
  end if;

  if v_candidate is null or not exists (
    select 1 from public.chat_user_identities i where i.user_id = v_uid
  ) then
    for v_attempt in 1..100 loop
      v_candidate :=
        v_adjectives[1 + floor(pg_catalog.random() * pg_catalog.array_length(v_adjectives, 1))::integer]
        || v_nouns[1 + floor(pg_catalog.random() * pg_catalog.array_length(v_nouns, 1))::integer]
        || (10 + floor(pg_catalog.random() * 90)::integer)::text;
      begin
        insert into public.chat_user_identities(user_id, nickname)
        values (v_uid, v_candidate)
        on conflict (user_id) do nothing;
        exit;
      exception when unique_violation then
        v_candidate := null;
      end;
      if exists (select 1 from public.chat_user_identities i where i.user_id = v_uid) then
        exit;
      end if;
    end loop;
  end if;

  select i.nickname into v_candidate
  from public.chat_user_identities i
  where i.user_id = v_uid;

  if v_candidate is null then
    raise exception 'Could not allocate a chat nickname. Please retry.' using errcode = 'P0001';
  end if;
  return v_candidate;
end;
$function$;
revoke all on function public.get_or_create_chat_nickname() from public, anon;
grant execute on function public.get_or_create_chat_nickname() to authenticated;

-- Enforce the account's server-assigned nickname on every user-authored message.
-- The AI helper response is rendered locally and is never written as a user message.
create or replace function public.hapn_assign_chat_sender_identity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  if tg_table_name = 'chat_messages' then
    if new.user_id is distinct from v_uid then
      raise exception 'Chat message sender does not match the signed-in account'
        using errcode = '42501';
    end if;
  elsif tg_table_name = 'chat_private_messages' then
    if new.sender_id is distinct from v_uid then
      raise exception 'Private-chat sender does not match the signed-in account'
        using errcode = '42501';
    end if;
  else
    raise exception 'Unsupported chat message table';
  end if;

  new.nickname := public.get_or_create_chat_nickname();
  return new;
end;
$function$;
revoke all on function public.hapn_assign_chat_sender_identity() from public, anon, authenticated;

drop trigger if exists hapn_assign_chat_message_identity on public.chat_messages;
create trigger hapn_assign_chat_message_identity
before insert on public.chat_messages
for each row execute function public.hapn_assign_chat_sender_identity();

drop trigger if exists hapn_assign_private_chat_message_identity on public.chat_private_messages;
create trigger hapn_assign_private_chat_message_identity
before insert on public.chat_private_messages
for each row execute function public.hapn_assign_chat_sender_identity();


-- Legacy anonymous users and normal Hapn users now share the same participant
-- policies. A real account's name/email/profile is never selected for chat UI.
drop policy if exists "Anonymous sessions insert own chat messages" on public.chat_messages;
create policy "Authenticated chat users insert own messages"
on public.chat_messages for insert to authenticated
with check (
  (select auth.uid()) = user_id
  and deleted_at is null
  and exists (
    select 1 from public.chat_rooms r
    where r.id = chat_messages.room_id and r.is_open
  )
);
drop policy if exists "Anonymous sessions read recent chat" on public.chat_messages;
create policy "Authenticated chat users read recent chat"
on public.chat_messages for select to authenticated
using (
  deleted_at is null
  and created_at > pg_catalog.now() - interval '24 hours'
);

drop policy if exists "Anonymous sessions report chat messages" on public.chat_reports;
create policy "Authenticated chat users report messages"
on public.chat_reports for insert to authenticated
with check (
  (select auth.uid()) = reporter_id
  and exists (
    select 1 from public.chat_messages m
    where m.id = chat_reports.message_id and m.deleted_at is null
  )
);
drop policy if exists "Anonymous sessions read own reports" on public.chat_reports;
create policy "Authenticated chat users read own reports"
on public.chat_reports for select to authenticated
using ((select auth.uid()) = reporter_id);

drop policy if exists chat_private_messages_participant_insert on public.chat_private_messages;
create policy chat_private_messages_participant_insert
on public.chat_private_messages for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1 from public.chat_private_conversations c
    where c.id = chat_private_messages.conversation_id
      and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
  )
);

-- Private-chat reports remain participant-only and must target an open conversation.
drop policy if exists chat_private_reports_participant_insert on public.chat_private_reports;
create policy chat_private_reports_participant_insert
on public.chat_private_reports for insert to authenticated
with check (
  reporter_id = (select auth.uid())
  and exists (
    select 1
    from public.chat_private_messages m
    join public.chat_private_conversations c on c.id = m.conversation_id
    where m.id = chat_private_reports.message_id
      and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
  )
);

create or replace function public.hapn_guard_private_chat_report_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_id uuid;
begin
  if new.reporter_id is distinct from (select auth.uid()) then
    raise exception 'Only the reporting participant may submit a private-chat report'
      using errcode = '42501';
  end if;

  select c.id into v_conversation_id
  from public.chat_private_messages m
  join public.chat_private_conversations c on c.id = m.conversation_id
  where m.id = new.message_id
    and c.ended_at is null
    and (select auth.uid()) in (c.user_a, c.user_b)
  for update of c;

  if v_conversation_id is null then
    raise exception 'The private conversation has ended or the message is unavailable'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;
revoke all on function public.hapn_guard_private_chat_report_insert()
  from public, anon, authenticated;

-- Existing block rows stay private to their blocker. The same control now
-- works for both legacy anonymous Auth identities and normal Hapn accounts.
drop policy if exists chat_user_blocks_read_own on public.chat_user_blocks;
create policy chat_user_blocks_read_own
on public.chat_user_blocks for select to authenticated
using (blocker_id = (select auth.uid()));
drop policy if exists chat_user_blocks_insert_own on public.chat_user_blocks;
create policy chat_user_blocks_insert_own
on public.chat_user_blocks for insert to authenticated
with check (
  blocker_id = (select auth.uid())
  and blocked_id <> (select auth.uid())
);
drop policy if exists chat_user_blocks_delete_own on public.chat_user_blocks;
create policy chat_user_blocks_delete_own
on public.chat_user_blocks for delete to authenticated
using (blocker_id = (select auth.uid()));

create or replace function public.hapn_apply_anonymous_chat_block()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_ids uuid[];
begin
  if auth.uid() is null
     or auth.uid() <> new.blocker_id
     or new.blocked_id = new.blocker_id then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(784221);

  if not exists (select 1 from auth.users u where u.id = new.blocked_id) then
    raise exception 'Chat participant not found' using errcode = '23503';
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
end;
$function$;

drop trigger if exists hapn_apply_anonymous_chat_block on public.chat_user_blocks;
create trigger hapn_apply_anonymous_chat_block
before insert on public.chat_user_blocks
for each row execute function public.hapn_apply_anonymous_chat_block();

-- Match only authenticated users. Nicknames are server-owned; the legacy RPC
-- argument is retained temporarily for deployed clients but is ignored.
create or replace function public.chat_match_start(p_nickname text)
returns table (matched boolean, out_conversation_id uuid, out_partner_nickname text)
language plpgsql
security definer
set search_path = ''
as $function$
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
$function$;

create or replace function public.chat_match_leave()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_conversation uuid;
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(784221);
  select conversation_id into v_conversation
  from public.chat_match_queue where user_id = v_uid;
  if v_conversation is not null then
    insert into public.chat_match_rate_limits(user_id, window_started_at, attempts, last_join_at, allow_immediate_next)
    values (v_uid, pg_catalog.now(), 0, null, true)
    on conflict (user_id) do update set allow_immediate_next = true;
    update public.chat_private_conversations
      set ended_at = pg_catalog.now()
      where id = v_conversation and ended_at is null;
    delete from public.chat_match_queue where conversation_id = v_conversation;
  else
    delete from public.chat_match_queue where user_id = v_uid;
  end if;
end;
$function$;

revoke all on function public.chat_match_start(text) from public, anon;
grant execute on function public.chat_match_start(text) to authenticated;
revoke all on function public.chat_match_leave() from public, anon;
grant execute on function public.chat_match_leave() to authenticated;

-- Browser clients need only the operations used by the chat UI. Queue changes,
-- conversation lifecycle, moderation updates and destructive report actions
-- remain inside reviewed SECURITY DEFINER/service-role workflows.
revoke insert, update, delete, truncate on public.chat_match_queue
  from public, anon, authenticated;
grant select on public.chat_match_queue to authenticated;

revoke update, delete, truncate on public.chat_messages
  from public, anon, authenticated;
grant select, insert on public.chat_messages to authenticated;

revoke update, delete, truncate on public.chat_private_messages
  from public, anon, authenticated;
grant select, insert on public.chat_private_messages to authenticated;

revoke insert, update, delete, truncate on public.chat_private_conversations
  from public, anon, authenticated;
grant select on public.chat_private_conversations to authenticated;

revoke update, delete, truncate on public.chat_reports
  from public, anon, authenticated;
grant select, insert on public.chat_reports to authenticated;

revoke update, delete, truncate on public.chat_private_reports
  from public, anon, authenticated;
grant select, insert on public.chat_private_reports to authenticated;

commit;

      and pg_catalog.lower(nickname) !~ '(admin|moderator|support|staff|hapn|echo|official)'
    )
);
create unique index if not exists chat_user_identities_nickname_ci
  on public.chat_user_identities (pg_catalog.lower(nickname));
alter table public.chat_user_identities enable row level security;
revoke all on table public.chat_user_identities from public, anon, authenticated;

-- The server, not localStorage or a request parameter, assigns each account its
-- stable anonymous display nickname. Existing chat names are reused when safe.
create or replace function public.get_or_create_chat_nickname()
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_candidate text;
  v_adjectives text[] := array[
    'Blue','Quiet','Happy','Swift','Bright','Cosmic','Silver','Sunny',
    'Clever','Misty','Calm','Golden','Brave','Kind','Lucky','Velvet'
  ];
  v_nouns text[] := array[
    'Mango','Tiger','Comet','Panda','Fox','Falcon','Pixel','Cedar',
    'Otter','Star','River','Maple','Koala','Orbit','Robin','Cloud'
  ];
  v_attempt integer;
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  select i.nickname into v_candidate
  from public.chat_user_identities i
  where i.user_id = v_uid;

  if v_candidate is not null then
    return v_candidate;
  end if;

  -- Prefer a nickname already used by this account in the legacy chat tables.
  select prior.nickname into v_candidate
  from (
    select q.nickname, q.queued_at as used_at
    from public.chat_match_queue q where q.user_id = v_uid
    union all
    select m.nickname, m.created_at
    from public.chat_messages m where m.user_id = v_uid
    union all
    select m.nickname, m.created_at
    from public.chat_private_messages m where m.sender_id = v_uid
  ) prior
  where prior.nickname ~ '^[A-Za-z][A-Za-z0-9_-]{2,19}$'
  order by prior.used_at desc
  limit 1;

  if v_candidate is not null then
    begin
      insert into public.chat_user_identities(user_id, nickname)
      values (v_uid, v_candidate)
      on conflict (user_id) do nothing;
    exception when unique_violation then
      v_candidate := null;
    end;
  end if;

  if v_candidate is null or not exists (
    select 1 from public.chat_user_identities i where i.user_id = v_uid
  ) then
    for v_attempt in 1..100 loop
      v_candidate :=
        v_adjectives[1 + floor(pg_catalog.random() * pg_catalog.array_length(v_adjectives, 1))::integer]
        || v_nouns[1 + floor(pg_catalog.random() * pg_catalog.array_length(v_nouns, 1))::integer]
        || (10 + floor(pg_catalog.random() * 90)::integer)::text;
      begin
        insert into public.chat_user_identities(user_id, nickname)
        values (v_uid, v_candidate)
        on conflict (user_id) do nothing;
        exit;
      exception when unique_violation then
        v_candidate := null;
      end;
      if exists (select 1 from public.chat_user_identities i where i.user_id = v_uid) then
        exit;
      end if;
    end loop;
  end if;

  select i.nickname into v_candidate
  from public.chat_user_identities i
  where i.user_id = v_uid;

  if v_candidate is null then
    raise exception 'Could not allocate a chat nickname. Please retry.' using errcode = 'P0001';
  end if;
  return v_candidate;
end;
$function$;
revoke all on function public.get_or_create_chat_nickname() from public, anon;
grant execute on function public.get_or_create_chat_nickname() to authenticated;

-- Enforce the account's server-assigned nickname on every user-authored message.
-- The AI helper response is rendered locally and is never written as a user message.
create or replace function public.hapn_assign_chat_sender_identity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  if tg_table_name = 'chat_messages' then
    if new.user_id is distinct from v_uid then
      raise exception 'Chat message sender does not match the signed-in account'
        using errcode = '42501';
    end if;
  elsif tg_table_name = 'chat_private_messages' then
    if new.sender_id is distinct from v_uid then
      raise exception 'Private-chat sender does not match the signed-in account'
        using errcode = '42501';
    end if;
  else
    raise exception 'Unsupported chat message table';
  end if;

  new.nickname := public.get_or_create_chat_nickname();
  return new;
end;
$function$;
revoke all on function public.hapn_assign_chat_sender_identity() from public, anon, authenticated;

drop trigger if exists hapn_assign_chat_message_identity on public.chat_messages;
create trigger hapn_assign_chat_message_identity
before insert on public.chat_messages
for each row execute function public.hapn_assign_chat_sender_identity();

drop trigger if exists hapn_assign_private_chat_message_identity on public.chat_private_messages;
create trigger hapn_assign_private_chat_message_identity
before insert on public.chat_private_messages
for each row execute function public.hapn_assign_chat_sender_identity();


-- Legacy anonymous users and normal Hapn users now share the same participant
-- policies. A real account's name/email/profile is never selected for chat UI.
drop policy if exists "Anonymous sessions insert own chat messages" on public.chat_messages;
create policy "Authenticated chat users insert own messages"
on public.chat_messages for insert to authenticated
with check (
  (select auth.uid()) = user_id
  and deleted_at is null
  and exists (
    select 1 from public.chat_rooms r
    where r.id = chat_messages.room_id and r.is_open
  )
);
drop policy if exists "Anonymous sessions read recent chat" on public.chat_messages;
create policy "Authenticated chat users read recent chat"
on public.chat_messages for select to authenticated
using (
  deleted_at is null
  and created_at > pg_catalog.now() - interval '24 hours'
);

drop policy if exists "Anonymous sessions report chat messages" on public.chat_reports;
create policy "Authenticated chat users report messages"
on public.chat_reports for insert to authenticated
with check (
  (select auth.uid()) = reporter_id
  and exists (
    select 1 from public.chat_messages m
    where m.id = chat_reports.message_id and m.deleted_at is null
  )
);
drop policy if exists "Anonymous sessions read own reports" on public.chat_reports;
create policy "Authenticated chat users read own reports"
on public.chat_reports for select to authenticated
using ((select auth.uid()) = reporter_id);

drop policy if exists chat_private_messages_participant_insert on public.chat_private_messages;
create policy chat_private_messages_participant_insert
on public.chat_private_messages for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1 from public.chat_private_conversations c
    where c.id = chat_private_messages.conversation_id
      and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
  )
);

-- Private-chat reports remain participant-only and must target an open conversation.
drop policy if exists chat_private_reports_participant_insert on public.chat_private_reports;
create policy chat_private_reports_participant_insert
on public.chat_private_reports for insert to authenticated
with check (
  reporter_id = (select auth.uid())
  and exists (
    select 1
    from public.chat_private_messages m
    join public.chat_private_conversations c on c.id = m.conversation_id
    where m.id = chat_private_reports.message_id
      and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
  )
);

create or replace function public.hapn_guard_private_chat_report_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_id uuid;
begin
  if new.reporter_id is distinct from (select auth.uid()) then
    raise exception 'Only the reporting participant may submit a private-chat report'
      using errcode = '42501';
  end if;

  select c.id into v_conversation_id
  from public.chat_private_messages m
  join public.chat_private_conversations c on c.id = m.conversation_id
  where m.id = new.message_id
    and c.ended_at is null
    and (select auth.uid()) in (c.user_a, c.user_b)
  for update of c;

  if v_conversation_id is null then
    raise exception 'The private conversation has ended or the message is unavailable'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;
revoke all on function public.hapn_guard_private_chat_report_insert()
  from public, anon, authenticated;

-- Existing block rows stay private to their blocker. The same control now
-- works for both legacy anonymous Auth identities and normal Hapn accounts.
drop policy if exists chat_user_blocks_read_own on public.chat_user_blocks;
create policy chat_user_blocks_read_own
on public.chat_user_blocks for select to authenticated
using (blocker_id = (select auth.uid()));
drop policy if exists chat_user_blocks_insert_own on public.chat_user_blocks;
create policy chat_user_blocks_insert_own
on public.chat_user_blocks for insert to authenticated
with check (
  blocker_id = (select auth.uid())
  and blocked_id <> (select auth.uid())
);
drop policy if exists chat_user_blocks_delete_own on public.chat_user_blocks;
create policy chat_user_blocks_delete_own
on public.chat_user_blocks for delete to authenticated
using (blocker_id = (select auth.uid()));

create or replace function public.hapn_apply_anonymous_chat_block()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_ids uuid[];
begin
  if auth.uid() is null
     or auth.uid() <> new.blocker_id
     or new.blocked_id = new.blocker_id then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(784221);

  if not exists (select 1 from auth.users u where u.id = new.blocked_id) then
    raise exception 'Chat participant not found' using errcode = '23503';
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
end;
$function$;

drop trigger if exists hapn_apply_anonymous_chat_block on public.chat_user_blocks;
create trigger hapn_apply_anonymous_chat_block
before insert on public.chat_user_blocks
for each row execute function public.hapn_apply_anonymous_chat_block();

-- Match only authenticated users. Nicknames are server-owned; the legacy RPC
-- argument is retained temporarily for deployed clients but is ignored.
create or replace function public.chat_match_start(p_nickname text)
returns table (matched boolean, out_conversation_id uuid, out_partner_nickname text)
language plpgsql
security definer
set search_path = ''
as $function$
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
$function$;

create or replace function public.chat_match_leave()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_conversation uuid;
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(784221);
  select conversation_id into v_conversation
  from public.chat_match_queue where user_id = v_uid;
  if v_conversation is not null then
    insert into public.chat_match_rate_limits(user_id, window_started_at, attempts, last_join_at, allow_immediate_next)
    values (v_uid, pg_catalog.now(), 0, null, true)
    on conflict (user_id) do update set allow_immediate_next = true;
    update public.chat_private_conversations
      set ended_at = pg_catalog.now()
      where id = v_conversation and ended_at is null;
    delete from public.chat_match_queue where conversation_id = v_conversation;
  else
    delete from public.chat_match_queue where user_id = v_uid;
  end if;
end;
$function$;

revoke all on function public.chat_match_start(text) from public, anon;
grant execute on function public.chat_match_start(text) to authenticated;
revoke all on function public.chat_match_leave() from public, anon;
grant execute on function public.chat_match_leave() to authenticated;

-- Browser clients need only the operations used by the chat UI. Queue changes,
-- conversation lifecycle, moderation updates and destructive report actions
-- remain inside reviewed SECURITY DEFINER/service-role workflows.
revoke insert, update, delete, truncate on public.chat_match_queue
  from public, anon, authenticated;
grant select on public.chat_match_queue to authenticated;

revoke update, delete, truncate on public.chat_messages
  from public, anon, authenticated;
grant select, insert on public.chat_messages to authenticated;

revoke update, delete, truncate on public.chat_private_messages
  from public, anon, authenticated;
grant select, insert on public.chat_private_messages to authenticated;

revoke insert, update, delete, truncate on public.chat_private_conversations
  from public, anon, authenticated;
grant select on public.chat_private_conversations to authenticated;

revoke update, delete, truncate on public.chat_reports
  from public, anon, authenticated;
grant select, insert on public.chat_reports to authenticated;

revoke update, delete, truncate on public.chat_private_reports
  from public, anon, authenticated;
grant select, insert on public.chat_private_reports to authenticated;

commit;

    and pg_catalog.lower(prior.nickname) !~ '(admin|moderator|support|staff|hapn|echo|official)'
  order by prior.used_at desc
  limit 1;

  if v_candidate is not null then
    begin
      insert into public.chat_user_identities(user_id, nickname)
      values (v_uid, v_candidate)
      on conflict (user_id) do nothing;
    exception when unique_violation then
      v_candidate := null;
    end;
  end if;

  if v_candidate is null or not exists (
    select 1 from public.chat_user_identities i where i.user_id = v_uid
  ) then
    for v_attempt in 1..100 loop
      v_candidate :=
        v_adjectives[1 + floor(pg_catalog.random() * pg_catalog.array_length(v_adjectives, 1))::integer]
        || v_nouns[1 + floor(pg_catalog.random() * pg_catalog.array_length(v_nouns, 1))::integer]
        || (10 + floor(pg_catalog.random() * 90)::integer)::text;
      begin
        insert into public.chat_user_identities(user_id, nickname)
        values (v_uid, v_candidate)
        on conflict (user_id) do nothing;
        exit;
      exception when unique_violation then
        v_candidate := null;
      end;
      if exists (select 1 from public.chat_user_identities i where i.user_id = v_uid) then
        exit;
      end if;
    end loop;
  end if;

  select i.nickname into v_candidate
  from public.chat_user_identities i
  where i.user_id = v_uid;

  if v_candidate is null then
    raise exception 'Could not allocate a chat nickname. Please retry.' using errcode = 'P0001';
  end if;
  return v_candidate;
end;
$function$;
revoke all on function public.get_or_create_chat_nickname() from public, anon;
grant execute on function public.get_or_create_chat_nickname() to authenticated;

-- Enforce the account's server-assigned nickname on every user-authored message.
-- The AI helper response is rendered locally and is never written as a user message.
create or replace function public.hapn_assign_chat_sender_identity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  if tg_table_name = 'chat_messages' then
    if new.user_id is distinct from v_uid then
      raise exception 'Chat message sender does not match the signed-in account'
        using errcode = '42501';
    end if;
  elsif tg_table_name = 'chat_private_messages' then
    if new.sender_id is distinct from v_uid then
      raise exception 'Private-chat sender does not match the signed-in account'
        using errcode = '42501';
    end if;
  else
    raise exception 'Unsupported chat message table';
  end if;

  new.nickname := public.get_or_create_chat_nickname();
  return new;
end;
$function$;
revoke all on function public.hapn_assign_chat_sender_identity() from public, anon, authenticated;

drop trigger if exists hapn_assign_chat_message_identity on public.chat_messages;
create trigger hapn_assign_chat_message_identity
before insert on public.chat_messages
for each row execute function public.hapn_assign_chat_sender_identity();

drop trigger if exists hapn_assign_private_chat_message_identity on public.chat_private_messages;
create trigger hapn_assign_private_chat_message_identity
before insert on public.chat_private_messages
for each row execute function public.hapn_assign_chat_sender_identity();


-- Legacy anonymous users and normal Hapn users now share the same participant
-- policies. A real account's name/email/profile is never selected for chat UI.
drop policy if exists "Anonymous sessions insert own chat messages" on public.chat_messages;
create policy "Authenticated chat users insert own messages"
on public.chat_messages for insert to authenticated
with check (
  (select auth.uid()) = user_id
  and deleted_at is null
  and exists (
    select 1 from public.chat_rooms r
    where r.id = chat_messages.room_id and r.is_open
  )
);
drop policy if exists "Anonymous sessions read recent chat" on public.chat_messages;
create policy "Authenticated chat users read recent chat"
on public.chat_messages for select to authenticated
using (
  deleted_at is null
  and created_at > pg_catalog.now() - interval '24 hours'
);

drop policy if exists "Anonymous sessions report chat messages" on public.chat_reports;
create policy "Authenticated chat users report messages"
on public.chat_reports for insert to authenticated
with check (
  (select auth.uid()) = reporter_id
  and exists (
    select 1 from public.chat_messages m
    where m.id = chat_reports.message_id and m.deleted_at is null
  )
);
drop policy if exists "Anonymous sessions read own reports" on public.chat_reports;
create policy "Authenticated chat users read own reports"
on public.chat_reports for select to authenticated
using ((select auth.uid()) = reporter_id);

drop policy if exists chat_private_messages_participant_insert on public.chat_private_messages;
create policy chat_private_messages_participant_insert
on public.chat_private_messages for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1 from public.chat_private_conversations c
    where c.id = chat_private_messages.conversation_id
      and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
  )
);

-- Private-chat reports remain participant-only and must target an open conversation.
drop policy if exists chat_private_reports_participant_insert on public.chat_private_reports;
create policy chat_private_reports_participant_insert
on public.chat_private_reports for insert to authenticated
with check (
  reporter_id = (select auth.uid())
  and exists (
    select 1
    from public.chat_private_messages m
    join public.chat_private_conversations c on c.id = m.conversation_id
    where m.id = chat_private_reports.message_id
      and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
  )
);

create or replace function public.hapn_guard_private_chat_report_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_id uuid;
begin
  if new.reporter_id is distinct from (select auth.uid()) then
    raise exception 'Only the reporting participant may submit a private-chat report'
      using errcode = '42501';
  end if;

  select c.id into v_conversation_id
  from public.chat_private_messages m
  join public.chat_private_conversations c on c.id = m.conversation_id
  where m.id = new.message_id
    and c.ended_at is null
    and (select auth.uid()) in (c.user_a, c.user_b)
  for update of c;

  if v_conversation_id is null then
    raise exception 'The private conversation has ended or the message is unavailable'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;
revoke all on function public.hapn_guard_private_chat_report_insert()
  from public, anon, authenticated;

-- Existing block rows stay private to their blocker. The same control now
-- works for both legacy anonymous Auth identities and normal Hapn accounts.
drop policy if exists chat_user_blocks_read_own on public.chat_user_blocks;
create policy chat_user_blocks_read_own
on public.chat_user_blocks for select to authenticated
using (blocker_id = (select auth.uid()));
drop policy if exists chat_user_blocks_insert_own on public.chat_user_blocks;
create policy chat_user_blocks_insert_own
on public.chat_user_blocks for insert to authenticated
with check (
  blocker_id = (select auth.uid())
  and blocked_id <> (select auth.uid())
);
drop policy if exists chat_user_blocks_delete_own on public.chat_user_blocks;
create policy chat_user_blocks_delete_own
on public.chat_user_blocks for delete to authenticated
using (blocker_id = (select auth.uid()));

create or replace function public.hapn_apply_anonymous_chat_block()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_ids uuid[];
begin
  if auth.uid() is null
     or auth.uid() <> new.blocker_id
     or new.blocked_id = new.blocker_id then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(784221);

  if not exists (select 1 from auth.users u where u.id = new.blocked_id) then
    raise exception 'Chat participant not found' using errcode = '23503';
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
end;
$function$;

drop trigger if exists hapn_apply_anonymous_chat_block on public.chat_user_blocks;
create trigger hapn_apply_anonymous_chat_block
before insert on public.chat_user_blocks
for each row execute function public.hapn_apply_anonymous_chat_block();

-- Match only authenticated users. Nicknames are server-owned; the legacy RPC
-- argument is retained temporarily for deployed clients but is ignored.
create or replace function public.chat_match_start(p_nickname text)
returns table (matched boolean, out_conversation_id uuid, out_partner_nickname text)
language plpgsql
security definer
set search_path = ''
as $function$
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
$function$;

create or replace function public.chat_match_leave()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_conversation uuid;
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(784221);
  select conversation_id into v_conversation
  from public.chat_match_queue where user_id = v_uid;
  if v_conversation is not null then
    insert into public.chat_match_rate_limits(user_id, window_started_at, attempts, last_join_at, allow_immediate_next)
    values (v_uid, pg_catalog.now(), 0, null, true)
    on conflict (user_id) do update set allow_immediate_next = true;
    update public.chat_private_conversations
      set ended_at = pg_catalog.now()
      where id = v_conversation and ended_at is null;
    delete from public.chat_match_queue where conversation_id = v_conversation;
  else
    delete from public.chat_match_queue where user_id = v_uid;
  end if;
end;
$function$;

revoke all on function public.chat_match_start(text) from public, anon;
grant execute on function public.chat_match_start(text) to authenticated;
revoke all on function public.chat_match_leave() from public, anon;
grant execute on function public.chat_match_leave() to authenticated;

-- Browser clients need only the operations used by the chat UI. Queue changes,
-- conversation lifecycle, moderation updates and destructive report actions
-- remain inside reviewed SECURITY DEFINER/service-role workflows.
revoke insert, update, delete, truncate on public.chat_match_queue
  from public, anon, authenticated;
grant select on public.chat_match_queue to authenticated;

revoke update, delete, truncate on public.chat_messages
  from public, anon, authenticated;
grant select, insert on public.chat_messages to authenticated;

revoke update, delete, truncate on public.chat_private_messages
  from public, anon, authenticated;
grant select, insert on public.chat_private_messages to authenticated;

revoke insert, update, delete, truncate on public.chat_private_conversations
  from public, anon, authenticated;
grant select on public.chat_private_conversations to authenticated;

revoke update, delete, truncate on public.chat_reports
  from public, anon, authenticated;
grant select, insert on public.chat_reports to authenticated;

revoke update, delete, truncate on public.chat_private_reports
  from public, anon, authenticated;
grant select, insert on public.chat_private_reports to authenticated;

commit;

      and pg_catalog.lower(nickname) !~ '(admin|moderator|support|staff|hapn|echo|official)'
    )
);
create unique index if not exists chat_user_identities_nickname_ci
  on public.chat_user_identities (pg_catalog.lower(nickname));
alter table public.chat_user_identities enable row level security;
revoke all on table public.chat_user_identities from public, anon, authenticated;

-- The server, not localStorage or a request parameter, assigns each account its
-- stable anonymous display nickname. Existing chat names are reused when safe.
create or replace function public.get_or_create_chat_nickname()
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_candidate text;
  v_adjectives text[] := array[
    'Blue','Quiet','Happy','Swift','Bright','Cosmic','Silver','Sunny',
    'Clever','Misty','Calm','Golden','Brave','Kind','Lucky','Velvet'
  ];
  v_nouns text[] := array[
    'Mango','Tiger','Comet','Panda','Fox','Falcon','Pixel','Cedar',
    'Otter','Star','River','Maple','Koala','Orbit','Robin','Cloud'
  ];
  v_attempt integer;
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  select i.nickname into v_candidate
  from public.chat_user_identities i
  where i.user_id = v_uid;

  if v_candidate is not null then
    return v_candidate;
  end if;

  -- Prefer a nickname already used by this account in the legacy chat tables.
  select prior.nickname into v_candidate
  from (
    select q.nickname, q.queued_at as used_at
    from public.chat_match_queue q where q.user_id = v_uid
    union all
    select m.nickname, m.created_at
    from public.chat_messages m where m.user_id = v_uid
    union all
    select m.nickname, m.created_at
    from public.chat_private_messages m where m.sender_id = v_uid
  ) prior
  where prior.nickname ~ '^[A-Za-z][A-Za-z0-9_-]{2,19}$'
  order by prior.used_at desc
  limit 1;

  if v_candidate is not null then
    begin
      insert into public.chat_user_identities(user_id, nickname)
      values (v_uid, v_candidate)
      on conflict (user_id) do nothing;
    exception when unique_violation then
      v_candidate := null;
    end;
  end if;

  if v_candidate is null or not exists (
    select 1 from public.chat_user_identities i where i.user_id = v_uid
  ) then
    for v_attempt in 1..100 loop
      v_candidate :=
        v_adjectives[1 + floor(pg_catalog.random() * pg_catalog.array_length(v_adjectives, 1))::integer]
        || v_nouns[1 + floor(pg_catalog.random() * pg_catalog.array_length(v_nouns, 1))::integer]
        || (10 + floor(pg_catalog.random() * 90)::integer)::text;
      begin
        insert into public.chat_user_identities(user_id, nickname)
        values (v_uid, v_candidate)
        on conflict (user_id) do nothing;
        exit;
      exception when unique_violation then
        v_candidate := null;
      end;
      if exists (select 1 from public.chat_user_identities i where i.user_id = v_uid) then
        exit;
      end if;
    end loop;
  end if;

  select i.nickname into v_candidate
  from public.chat_user_identities i
  where i.user_id = v_uid;

  if v_candidate is null then
    raise exception 'Could not allocate a chat nickname. Please retry.' using errcode = 'P0001';
  end if;
  return v_candidate;
end;
$function$;
revoke all on function public.get_or_create_chat_nickname() from public, anon;
grant execute on function public.get_or_create_chat_nickname() to authenticated;

-- Enforce the account's server-assigned nickname on every user-authored message.
-- The AI helper response is rendered locally and is never written as a user message.
create or replace function public.hapn_assign_chat_sender_identity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  if tg_table_name = 'chat_messages' then
    if new.user_id is distinct from v_uid then
      raise exception 'Chat message sender does not match the signed-in account'
        using errcode = '42501';
    end if;
  elsif tg_table_name = 'chat_private_messages' then
    if new.sender_id is distinct from v_uid then
      raise exception 'Private-chat sender does not match the signed-in account'
        using errcode = '42501';
    end if;
  else
    raise exception 'Unsupported chat message table';
  end if;

  new.nickname := public.get_or_create_chat_nickname();
  return new;
end;
$function$;
revoke all on function public.hapn_assign_chat_sender_identity() from public, anon, authenticated;

drop trigger if exists hapn_assign_chat_message_identity on public.chat_messages;
create trigger hapn_assign_chat_message_identity
before insert on public.chat_messages
for each row execute function public.hapn_assign_chat_sender_identity();

drop trigger if exists hapn_assign_private_chat_message_identity on public.chat_private_messages;
create trigger hapn_assign_private_chat_message_identity
before insert on public.chat_private_messages
for each row execute function public.hapn_assign_chat_sender_identity();


-- Legacy anonymous users and normal Hapn users now share the same participant
-- policies. A real account's name/email/profile is never selected for chat UI.
drop policy if exists "Anonymous sessions insert own chat messages" on public.chat_messages;
create policy "Authenticated chat users insert own messages"
on public.chat_messages for insert to authenticated
with check (
  (select auth.uid()) = user_id
  and deleted_at is null
  and exists (
    select 1 from public.chat_rooms r
    where r.id = chat_messages.room_id and r.is_open
  )
);
drop policy if exists "Anonymous sessions read recent chat" on public.chat_messages;
create policy "Authenticated chat users read recent chat"
on public.chat_messages for select to authenticated
using (
  deleted_at is null
  and created_at > pg_catalog.now() - interval '24 hours'
);

drop policy if exists "Anonymous sessions report chat messages" on public.chat_reports;
create policy "Authenticated chat users report messages"
on public.chat_reports for insert to authenticated
with check (
  (select auth.uid()) = reporter_id
  and exists (
    select 1 from public.chat_messages m
    where m.id = chat_reports.message_id and m.deleted_at is null
  )
);
drop policy if exists "Anonymous sessions read own reports" on public.chat_reports;
create policy "Authenticated chat users read own reports"
on public.chat_reports for select to authenticated
using ((select auth.uid()) = reporter_id);

drop policy if exists chat_private_messages_participant_insert on public.chat_private_messages;
create policy chat_private_messages_participant_insert
on public.chat_private_messages for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1 from public.chat_private_conversations c
    where c.id = chat_private_messages.conversation_id
      and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
  )
);

-- Private-chat reports remain participant-only and must target an open conversation.
drop policy if exists chat_private_reports_participant_insert on public.chat_private_reports;
create policy chat_private_reports_participant_insert
on public.chat_private_reports for insert to authenticated
with check (
  reporter_id = (select auth.uid())
  and exists (
    select 1
    from public.chat_private_messages m
    join public.chat_private_conversations c on c.id = m.conversation_id
    where m.id = chat_private_reports.message_id
      and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
  )
);

create or replace function public.hapn_guard_private_chat_report_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_id uuid;
begin
  if new.reporter_id is distinct from (select auth.uid()) then
    raise exception 'Only the reporting participant may submit a private-chat report'
      using errcode = '42501';
  end if;

  select c.id into v_conversation_id
  from public.chat_private_messages m
  join public.chat_private_conversations c on c.id = m.conversation_id
  where m.id = new.message_id
    and c.ended_at is null
    and (select auth.uid()) in (c.user_a, c.user_b)
  for update of c;

  if v_conversation_id is null then
    raise exception 'The private conversation has ended or the message is unavailable'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;
revoke all on function public.hapn_guard_private_chat_report_insert()
  from public, anon, authenticated;

-- Existing block rows stay private to their blocker. The same control now
-- works for both legacy anonymous Auth identities and normal Hapn accounts.
drop policy if exists chat_user_blocks_read_own on public.chat_user_blocks;
create policy chat_user_blocks_read_own
on public.chat_user_blocks for select to authenticated
using (blocker_id = (select auth.uid()));
drop policy if exists chat_user_blocks_insert_own on public.chat_user_blocks;
create policy chat_user_blocks_insert_own
on public.chat_user_blocks for insert to authenticated
with check (
  blocker_id = (select auth.uid())
  and blocked_id <> (select auth.uid())
);
drop policy if exists chat_user_blocks_delete_own on public.chat_user_blocks;
create policy chat_user_blocks_delete_own
on public.chat_user_blocks for delete to authenticated
using (blocker_id = (select auth.uid()));

create or replace function public.hapn_apply_anonymous_chat_block()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_ids uuid[];
begin
  if auth.uid() is null
     or auth.uid() <> new.blocker_id
     or new.blocked_id = new.blocker_id then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(784221);

  if not exists (select 1 from auth.users u where u.id = new.blocked_id) then
    raise exception 'Chat participant not found' using errcode = '23503';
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
end;
$function$;

drop trigger if exists hapn_apply_anonymous_chat_block on public.chat_user_blocks;
create trigger hapn_apply_anonymous_chat_block
before insert on public.chat_user_blocks
for each row execute function public.hapn_apply_anonymous_chat_block();

-- Match only authenticated users. Nicknames are server-owned; the legacy RPC
-- argument is retained temporarily for deployed clients but is ignored.
create or replace function public.chat_match_start(p_nickname text)
returns table (matched boolean, out_conversation_id uuid, out_partner_nickname text)
language plpgsql
security definer
set search_path = ''
as $function$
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
$function$;

create or replace function public.chat_match_leave()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_conversation uuid;
begin
  if v_uid is null then
    raise exception 'Hapn account sign-in required' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(784221);
  select conversation_id into v_conversation
  from public.chat_match_queue where user_id = v_uid;
  if v_conversation is not null then
    insert into public.chat_match_rate_limits(user_id, window_started_at, attempts, last_join_at, allow_immediate_next)
    values (v_uid, pg_catalog.now(), 0, null, true)
    on conflict (user_id) do update set allow_immediate_next = true;
    update public.chat_private_conversations
      set ended_at = pg_catalog.now()
      where id = v_conversation and ended_at is null;
    delete from public.chat_match_queue where conversation_id = v_conversation;
  else
    delete from public.chat_match_queue where user_id = v_uid;
  end if;
end;
$function$;

revoke all on function public.chat_match_start(text) from public, anon;
grant execute on function public.chat_match_start(text) to authenticated;
revoke all on function public.chat_match_leave() from public, anon;
grant execute on function public.chat_match_leave() to authenticated;

-- Browser clients need only the operations used by the chat UI. Queue changes,
-- conversation lifecycle, moderation updates and destructive report actions
-- remain inside reviewed SECURITY DEFINER/service-role workflows.
revoke insert, update, delete, truncate on public.chat_match_queue
  from public, anon, authenticated;
grant select on public.chat_match_queue to authenticated;

revoke update, delete, truncate on public.chat_messages
  from public, anon, authenticated;
grant select, insert on public.chat_messages to authenticated;

revoke update, delete, truncate on public.chat_private_messages
  from public, anon, authenticated;
grant select, insert on public.chat_private_messages to authenticated;

revoke insert, update, delete, truncate on public.chat_private_conversations
  from public, anon, authenticated;
grant select on public.chat_private_conversations to authenticated;

revoke update, delete, truncate on public.chat_reports
  from public, anon, authenticated;
grant select, insert on public.chat_reports to authenticated;

revoke update, delete, truncate on public.chat_private_reports
  from public, anon, authenticated;
grant select, insert on public.chat_private_reports to authenticated;

commit;
