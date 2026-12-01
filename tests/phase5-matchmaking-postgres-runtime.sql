\set ON_ERROR_STOP on

-- Isolated PostgreSQL runtime fixture for the Phase 5 matchmaking follow-up.
-- This runs only against the ephemeral CI service database.
create extension if not exists pgcrypto;
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;

create schema auth;
create table auth.users (
  id uuid primary key,
  is_anonymous boolean not null default true
);
create function auth.jwt()
returns jsonb language sql stable
as $function$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$function$;
create function auth.uid()
returns uuid language sql stable
as $function$
  select nullif(auth.jwt() ->> 'sub', '')::uuid
$function$;
grant usage on schema auth to authenticated;
grant execute on function auth.jwt(), auth.uid() to authenticated;

create table public.chat_private_conversations (
  id uuid primary key,
  user_a uuid not null references auth.users(id),
  user_b uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  ended_at timestamptz
);
create table public.chat_match_queue (
  user_id uuid primary key references auth.users(id),
  nickname text not null,
  status text not null check (status in ('waiting','matched')),
  conversation_id uuid,
  queued_at timestamptz not null default now(),
  matched_user_id uuid references auth.users(id)
);
create table public.chat_match_rate_limits (
  user_id uuid primary key references auth.users(id) on delete cascade,
  window_started_at timestamptz not null default now(),
  attempts integer not null default 0 check (attempts >= 0),
  last_join_at timestamptz,
  allow_immediate_next boolean not null default false
);
grant usage on schema public to authenticated;

insert into auth.users(id,is_anonymous) values
 ('10000000-0000-4000-8000-000000000001',true),
 ('10000000-0000-4000-8000-000000000002',true),
 ('10000000-0000-4000-8000-000000000003',true),
 ('10000000-0000-4000-8000-000000000004',false);

\i supabase/migrations/20261130230000_phase5_anonymous_chat_block_controls.sql
\i supabase/migrations/20261201170000_phase5_restore_matchmaking_rate_limits.sql

-- Match the currently deployed leave RPC so its immediate-next allowance is exercised.
create function public.chat_match_leave()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_is_anonymous boolean := coalesce((select auth.jwt()) ->> 'is_anonymous', 'false') = 'true';
  v_conversation uuid;
begin
  if v_uid is null or not v_is_anonymous then
    raise exception 'Anonymous sign-in required' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(784221);
  select conversation_id into v_conversation
  from public.chat_match_queue where user_id = v_uid;
  if v_conversation is not null then
    insert into public.chat_match_rate_limits
      (user_id,window_started_at,attempts,last_join_at,allow_immediate_next)
    values (v_uid,pg_catalog.now(),0,null,true)
    on conflict (user_id) do update set allow_immediate_next=true;
    update public.chat_private_conversations
      set ended_at=pg_catalog.now()
      where id=v_conversation and ended_at is null;
    delete from public.chat_match_queue where conversation_id=v_conversation;
  else
    delete from public.chat_match_queue where user_id=v_uid;
  end if;
end
$function$;

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":true}',false);
select * from public.chat_match_start('Alpha123');
do $first_join$
begin
  if (select attempts from public.chat_match_rate_limits where user_id=auth.uid()) <> 1 then
    raise exception 'First queue entry must consume exactly one attempt';
  end if;
end
$first_join$;

-- Repeated waiting polls must not consume further attempts.
select * from public.chat_match_start('Alpha456');
select * from public.chat_match_start('Alpha789');
do $polling$
begin
  if (select attempts from public.chat_match_rate_limits where user_id=auth.uid()) <> 1 then
    raise exception 'Waiting-row polling consumed an extra matchmaking attempt';
  end if;
end
$polling$;

-- A fresh queue entry inside the cooldown must be rejected.
delete from public.chat_match_queue where user_id=auth.uid();
do $cooldown$
begin
  begin
    perform * from public.chat_match_start('Alpha123');
    raise exception 'FAIL: 15-second matchmaking cooldown was bypassed';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Please wait a few seconds%' then raise; end if;
    raise notice 'PASS: 15-second cooldown enforced';
  end;
end
$cooldown$;

-- Simulate elapsed cooldown between attempts, then verify the 8-attempt window.
do $attempt_cap$
declare i integer;
begin
  for i in 2..8 loop
    delete from public.chat_match_queue where user_id=auth.uid();
    update public.chat_match_rate_limits
      set last_join_at=now()-interval '16 seconds'
      where user_id=auth.uid();
    perform * from public.chat_match_start('Alpha123');
  end loop;

  delete from public.chat_match_queue where user_id=auth.uid();
  update public.chat_match_rate_limits
    set last_join_at=now()-interval '16 seconds'
    where user_id=auth.uid();

  begin
    perform * from public.chat_match_start('Alpha123');
    raise exception 'FAIL: ninth matchmaking attempt was accepted';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Too many matching attempts%' then raise; end if;
    raise notice 'PASS: 8-attempt/10-minute cap enforced';
  end;

  if (select attempts from public.chat_match_rate_limits where user_id=auth.uid()) <> 8 then
    raise exception 'Rejected ninth attempt changed the attempt counter';
  end if;
end
$attempt_cap$;

-- Bidirectional blocks prevent a match; removing the block permits a subsequent poll to match.
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":true}',false);
select * from public.chat_match_start('Bravo123');
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000003","is_anonymous":true}',false);
insert into public.chat_user_blocks(blocker_id,blocked_id,blocked_nickname)
values ('10000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000002','Bravo123');
select * from public.chat_match_start('Charlie123');
do $blocked$
begin
  if exists (select 1 from public.chat_private_conversations
    where ended_at is null
      and ((user_a='10000000-0000-4000-8000-000000000002' and user_b='10000000-0000-4000-8000-000000000003')
        or (user_a='10000000-0000-4000-8000-000000000003' and user_b='10000000-0000-4000-8000-000000000002'))) then
    raise exception 'Blocked pair was matched';
  end if;
end
$blocked$;
delete from public.chat_user_blocks
where blocker_id=auth.uid() and blocked_id='10000000-0000-4000-8000-000000000002';
select * from public.chat_match_start('Charlie456');
do $unblocked$
begin
  if not exists (select 1 from public.chat_private_conversations
    where ended_at is null
      and ((user_a='10000000-0000-4000-8000-000000000002' and user_b='10000000-0000-4000-8000-000000000003')
        or (user_a='10000000-0000-4000-8000-000000000003' and user_b='10000000-0000-4000-8000-000000000002'))) then
    raise exception 'Unblocked pair did not match on subsequent poll';
  end if;
end
$unblocked$;

-- Existing open matches are reused; ended conversations are cleaned up before rejoining.
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":true}',false);
select * from public.chat_match_start('Bravo456');
do $active$
begin
  if not exists (select 1 from public.chat_match_queue
    where user_id=auth.uid() and status='matched' and conversation_id is not null) then
    raise exception 'Active matched conversation was not retained';
  end if;
end
$active$;

-- Leaving an active match must grant exactly one immediate next join.
update public.chat_match_rate_limits
set last_join_at=now()
where user_id=auth.uid();
select public.chat_match_leave();
do $leave_flag$
begin
  if not (select allow_immediate_next from public.chat_match_rate_limits where user_id=auth.uid()) then
    raise exception 'chat_match_leave did not set allow_immediate_next';
  end if;
end
$leave_flag$;
select * from public.chat_match_start('Bravo789');
do $leave_rejoin$
begin
  if (select allow_immediate_next from public.chat_match_rate_limits where user_id=auth.uid()) then
    raise exception 'Immediate-next allowance was not consumed by rejoin';
  end if;
  if not exists (select 1 from public.chat_match_queue
    where user_id=auth.uid() and status='waiting') then
    raise exception 'Immediate rejoin after leave did not enter waiting queue';
  end if;
end
$leave_rejoin$;

-- Re-form a match after leave so the ended-conversation stale-row path is exercised.
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000003","is_anonymous":true}',false);
update public.chat_match_rate_limits
set last_join_at=now()-interval '16 seconds'
where user_id=auth.uid();
select * from public.chat_match_start('Charlie789');
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":true}',false);
select * from public.chat_match_start('Bravo890');

update public.chat_private_conversations c
set ended_at=now()
where c.id=(select q.conversation_id from public.chat_match_queue q where q.user_id=auth.uid());
update public.chat_match_rate_limits
set last_join_at=now()-interval '16 seconds'
where user_id=auth.uid();
select * from public.chat_match_start('Bravo789');
do $stale$
begin
  if not exists (select 1 from public.chat_match_queue
    where user_id=auth.uid() and status='waiting' and conversation_id is null) then
    raise exception 'Ended conversation left a stale matched queue row';
  end if;
end
$stale$;

-- A regular authenticated (non-anonymous) user cannot enter the random-match queue.
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000004","is_anonymous":false}',false);
do $non_anonymous$
begin
  begin
    perform * from public.chat_match_start('Student123');
    raise exception 'FAIL: non-anonymous user entered anonymous matchmaking';
  exception when insufficient_privilege then
    raise notice 'PASS: non-anonymous matchmaking denied';
  end;
end
$non_anonymous$;

\echo 'Phase 5 matchmaking PostgreSQL runtime checks passed.'
