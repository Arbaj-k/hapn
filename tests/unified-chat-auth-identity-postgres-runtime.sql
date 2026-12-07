\set ON_ERROR_STOP on

do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
end
$roles$;

create schema auth;
create table auth.users (
  id uuid primary key,
  is_anonymous boolean not null default false
);
create or replace function auth.jwt()
returns jsonb language sql stable
as $function$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$function$;
create or replace function auth.uid()
returns uuid language sql stable
as $function$
  select nullif(auth.jwt() ->> 'sub', '')::uuid
$function$;
grant usage on schema auth to authenticated;
grant execute on function auth.jwt(), auth.uid() to authenticated;

create table public.chat_rooms(id text primary key,is_open boolean not null default true);
alter table public.chat_rooms enable row level security;
create policy "Chat rooms readable by visitors"
on public.chat_rooms for select to anon,authenticated using (is_open=true);
grant select on public.chat_rooms to anon,authenticated;
create table public.chat_messages(
 id uuid primary key default gen_random_uuid(),
 room_id text not null references public.chat_rooms(id),
 user_id uuid not null references auth.users(id),
 nickname text not null,
 body text not null,
 created_at timestamptz not null default now(),
 deleted_at timestamptz,
 reply_to_id uuid,
 reply_to_nickname text,
 reply_to_body text
);
create table public.chat_private_conversations(
 id uuid primary key,
 user_a uuid not null references auth.users(id),
 user_b uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 ended_at timestamptz
);
create table public.chat_private_messages(
 id uuid primary key default gen_random_uuid(),
 conversation_id uuid not null references public.chat_private_conversations(id),
 sender_id uuid not null references auth.users(id),
 nickname text not null,
 body text not null,
 created_at timestamptz not null default now(),
 deleted_at timestamptz
);
create table public.chat_reports(
 id uuid primary key default gen_random_uuid(),
 reporter_id uuid not null references auth.users(id),
 message_id uuid not null references public.chat_messages(id),
 reason text not null,
 status text not null default 'open'
);
create table public.chat_private_reports(
 id uuid primary key default gen_random_uuid(),
 reporter_id uuid not null references auth.users(id),
 message_id uuid not null references public.chat_private_messages(id),
 reason text not null,
 status text not null default 'open'
);
create table public.chat_match_queue(
 user_id uuid primary key references auth.users(id),
 nickname text not null,
 status text not null check(status in ('waiting','matched')),
 conversation_id uuid,
 matched_user_id uuid references auth.users(id),
 queued_at timestamptz not null default now()
);
create table public.chat_match_rate_limits(
 user_id uuid primary key references auth.users(id),
 window_started_at timestamptz not null default now(),
 attempts integer not null default 0,
 last_join_at timestamptz,
 allow_immediate_next boolean not null default false
);

alter table public.chat_messages enable row level security;
alter table public.chat_private_messages enable row level security;
alter table public.chat_private_conversations enable row level security;
alter table public.chat_reports enable row level security;
alter table public.chat_private_reports enable row level security;

create policy "Anonymous sessions insert own chat messages"
on public.chat_messages for insert to authenticated
with check ((select auth.jwt() ->> 'is_anonymous')='true' and user_id=(select auth.uid()));
create policy "Anonymous sessions read recent chat"
on public.chat_messages for select to authenticated
using ((select auth.jwt() ->> 'is_anonymous')='true' and deleted_at is null);
create policy "Anonymous sessions report chat messages"
on public.chat_reports for insert to authenticated
with check ((select auth.jwt() ->> 'is_anonymous')='true' and reporter_id=(select auth.uid()));
create policy "Anonymous sessions read own reports"
on public.chat_reports for select to authenticated
using ((select auth.jwt() ->> 'is_anonymous')='true' and reporter_id=(select auth.uid()));
create policy chat_private_messages_participant_insert
on public.chat_private_messages for insert to authenticated
with check (sender_id=(select auth.uid()) and (select auth.jwt() ->> 'is_anonymous')='true');
create policy chat_private_messages_participant_read
on public.chat_private_messages for select to authenticated
using (exists(select 1 from public.chat_private_conversations c where c.id=conversation_id and (select auth.uid()) in (c.user_a,c.user_b)));
create policy chat_private_participant_read
on public.chat_private_conversations for select to authenticated
using ((select auth.uid()) in (user_a,user_b));
create policy chat_private_reports_participant_insert
on public.chat_private_reports for insert to authenticated
with check (reporter_id=(select auth.uid()) and (select auth.jwt() ->> 'is_anonymous')='true');
create policy chat_private_reports_own_read
on public.chat_private_reports for select to authenticated
using (reporter_id=(select auth.uid()));

-- Simulate over-broad pre-migration browser ACLs.
grant all on public.chat_messages,public.chat_private_messages,public.chat_private_conversations,
 public.chat_reports,public.chat_private_reports,public.chat_match_queue to authenticated;

insert into auth.users(id,is_anonymous) values
 ('10000000-0000-4000-8000-000000000001',false),
 ('10000000-0000-4000-8000-000000000002',false),
 ('10000000-0000-4000-8000-000000000003',false),
 ('10000000-0000-4000-8000-000000000004',false),
 ('10000000-0000-4000-8000-000000000005',true);

insert into public.chat_rooms(id,is_open) values ('group',true);
-- Preserve legacy chat history while assigning a new server-owned nickname.
insert into public.chat_messages(room_id,user_id,nickname,body)
values ('group','10000000-0000-4000-8000-000000000005','QuietPanda77','legacy message');

-- Seed a legacy private conversation/message before the new sender trigger exists.
insert into public.chat_private_conversations(id,user_a,user_b)
values ('20000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002');
insert into public.chat_private_messages(id,conversation_id,sender_id,nickname,body)
values ('30000000-0000-4000-8000-000000000001',
 '20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','OldNick','test');

\ir ../supabase/migrations/20261202000100_unify_chat_auth_identity.sql

do $least_privilege$
begin
 if has_table_privilege('authenticated','public.chat_messages','UPDATE')
    or has_table_privilege('authenticated','public.chat_messages','DELETE')
    or has_table_privilege('authenticated','public.chat_messages','TRUNCATE')
    or has_table_privilege('authenticated','public.chat_private_messages','UPDATE')
    or has_table_privilege('authenticated','public.chat_private_messages','DELETE')
    or has_table_privilege('authenticated','public.chat_private_messages','TRUNCATE')
    or has_table_privilege('authenticated','public.chat_private_reports','UPDATE')
    or has_table_privilege('authenticated','public.chat_private_reports','DELETE')
    or has_table_privilege('authenticated','public.chat_reports','UPDATE')
    or has_table_privilege('authenticated','public.chat_reports','DELETE')
    or has_table_privilege('authenticated','public.chat_private_conversations','INSERT')
    or has_table_privilege('authenticated','public.chat_private_conversations','UPDATE')
    or has_table_privilege('authenticated','public.chat_match_queue','INSERT')
    or has_table_privilege('authenticated','public.chat_match_queue','UPDATE')
    or has_table_privilege('authenticated','public.chat_match_queue','DELETE') then
   raise exception 'Browser chat table privileges remain broader than required';
 end if;
 if not has_table_privilege('authenticated','public.chat_messages','INSERT')
    or not has_table_privilege('authenticated','public.chat_messages','SELECT')
    or not has_table_privilege('authenticated','public.chat_private_messages','INSERT')
    or not has_table_privilege('authenticated','public.chat_private_messages','SELECT')
    or not has_table_privilege('authenticated','public.chat_match_queue','SELECT') then
   raise exception 'Required chat browser privileges were revoked';
 end if;
end
$least_privilege$;


set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":false}',false);
do $normal_account$
declare n1 text; n2 text;
begin
 n1:=public.get_or_create_chat_nickname();
 n2:=public.get_or_create_chat_nickname();
 if n1 is null or n1<>n2 then raise exception 'Normal account nickname is not stable'; end if;
 if n1 !~ '^[A-Z][a-z]{2,10}[A-Z][a-z]{2,10}[0-9]{2}$' then raise exception 'Invalid generated nickname'; end if;
end
$normal_account$;

insert into public.chat_messages(room_id,user_id,nickname,body)
values ('group','10000000-0000-4000-8000-000000000001','ImpersonatedName','normal account message');
do $server_nickname$
declare expected_name text; stored_name text;
begin
 expected_name:=public.get_or_create_chat_nickname();
 select nickname into stored_name from public.chat_messages
 where user_id='10000000-0000-4000-8000-000000000001' and body='normal account message';
 if stored_name<>expected_name or stored_name='ImpersonatedName' then
  raise exception 'Client-controlled nickname was not replaced by the server identity';
 end if;
end
$server_nickname$;

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000005","is_anonymous":true}',false);
do $legacy_identity$
declare assigned_name text;
begin
 assigned_name:=public.get_or_create_chat_nickname();
 if assigned_name !~ '^[A-Z][a-z]{2,10}[A-Z][a-z]{2,10}[0-9]{2}$'
    or pg_catalog.lower(assigned_name) ~ '(admin|moderator|support|staff|hapn|echo|official)'
    or assigned_name='QuietPanda77' then
  raise exception 'Legacy anonymous account did not receive a fresh server-owned nickname';
 end if;
 if not exists(
   select 1 from public.chat_messages
   where user_id='10000000-0000-4000-8000-000000000005'
     and nickname='QuietPanda77' and body='legacy message'
 ) then
  raise exception 'Legacy chat history was altered while migrating identity';
 end if;
end
$legacy_identity$;

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":false}',false);
select * from public.chat_match_start('ClientSpoof123');
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":false}',false);
select * from public.chat_match_start('AnotherSpoof123');
do $match_nicknames$
declare n1 text; n2 text;
begin
 select nickname into n1 from public.chat_match_queue where user_id='10000000-0000-4000-8000-000000000001';
 select nickname into n2 from public.chat_match_queue where user_id='10000000-0000-4000-8000-000000000002';
 if n1 is null or n2 is null or n1 like '%Spoof%' or n2 like '%Spoof%' then
  raise exception 'Matchmaking accepted a client-controlled nickname';
 end if;
 if not exists(select 1 from public.chat_private_conversations where user_a in ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002') and user_b in ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002')) then
  raise exception 'Normal Hapn accounts did not match';
 end if;
end
$match_nicknames$;

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000003","is_anonymous":false}',false);
select * from public.chat_match_start('SpoofThird');
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000004","is_anonymous":false}',false);
insert into public.chat_user_blocks(blocker_id,blocked_id,blocked_nickname)
values ('10000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000003','BlockedThree');
select * from public.chat_match_start('SpoofFourth');
do $blocked_pair$
begin
 if exists(
  select 1 from public.chat_match_queue a join public.chat_match_queue b
   on a.conversation_id=b.conversation_id
  where a.user_id='10000000-0000-4000-8000-000000000003'
    and b.user_id='10000000-0000-4000-8000-000000000004'
    and a.conversation_id is not null
 ) then raise exception 'Blocked accounts were matched'; end if;
end
$blocked_pair$;

-- A participant can report a message only while their private conversation is open.
reset role;
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":false}',false);
insert into public.chat_private_reports(reporter_id,message_id,reason)
values ('10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','harassment');
-- DB-01 participant isolation regression: only conversation participants may
-- read private conversations/messages; private reports remain reporter-owned.
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":false}',false);
do $participant_a$
begin
 if not exists (
   select 1 from public.chat_private_conversations
   where id='20000000-0000-4000-8000-000000000001'
 ) then
   raise exception 'Account A cannot read its own private conversation';
 end if;
 if not exists (
   select 1 from public.chat_private_messages
   where id='30000000-0000-4000-8000-000000000001'
 ) then
   raise exception 'Account A cannot read its own conversation message';
 end if;
 if (select count(*) from public.chat_private_reports
     where reporter_id='10000000-0000-4000-8000-000000000001') <> 1 then
   raise exception 'Account A cannot read its own private report';
 end if;
end
$participant_a$;

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":false}',false);
do $participant_b$
begin
 if not exists (
   select 1 from public.chat_private_conversations
   where id='20000000-0000-4000-8000-000000000001'
 ) then
   raise exception 'Account B cannot read its own private conversation';
 end if;
 if not exists (
   select 1 from public.chat_private_messages
   where id='30000000-0000-4000-8000-000000000001'
 ) then
   raise exception 'Account B cannot read its own conversation message';
 end if;
 if (select count(*) from public.chat_private_reports) <> 0 then
   raise exception 'Account B read a private report filed by Account A';
 end if;
end
$participant_b$;

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000003","is_anonymous":false}',false);
do $non_participant$
begin
 if exists (
   select 1 from public.chat_private_conversations
   where id='20000000-0000-4000-8000-000000000001'
 ) then
   raise exception 'Non-participant Account C read a private conversation';
 end if;
 if exists (
   select 1 from public.chat_private_messages
   where id='30000000-0000-4000-8000-000000000001'
 ) then
   raise exception 'Non-participant Account C read a private message';
 end if;
 if (select count(*) from public.chat_private_reports) <> 0 then
   raise exception 'Non-reporter Account C read a private report';
 end if;
end
$non_participant$;

reset role;
update public.chat_private_conversations
set ended_at=now()
where id='20000000-0000-4000-8000-000000000001';
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":false}',false);
do $closed_report$
declare denied boolean:=false;
begin
 begin
  insert into public.chat_private_reports(reporter_id,message_id,reason)
  values ('10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','spam');
 exception when others then denied:=true;
 end;
 if not denied then raise exception 'A report was accepted after the conversation ended'; end if;
end
$closed_report$;
reset role;


-- Anonymous Auth guest identity regression.
-- Supabase anonymous sign-ins use the authenticated SQL role with an
-- is_anonymous JWT claim; they are not the SQL anon role.
set role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000005","is_anonymous":true}',
  false
);

insert into public.chat_messages(room_id,user_id,nickname,body)
values (
  'group',
  '10000000-0000-4000-8000-000000000005',
  'SpoofedGuestName',
  'anonymous guest regression test'
);

do $guest_identity$
begin
  if not exists (
    select 1
    from public.chat_messages
    where user_id='10000000-0000-4000-8000-000000000005'
      and body='anonymous guest regression test'
      and nickname <> 'SpoofedGuestName'
  ) then
    raise exception 'Anonymous guest message was not saved with server-owned nickname';
  end if;
end
$guest_identity$;

do $guest_spoof$
declare
  denied boolean := false;
begin
  begin
    insert into public.chat_messages(room_id,user_id,nickname,body)
    values (
      'group',
      '10000000-0000-4000-8000-000000000001',
      'SpoofedGuestName',
      'must be rejected'
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'Anonymous guest spoofed another account ID';
  end if;
end
$guest_spoof$;

do $guest_read$
begin
  if not exists (
    select 1
    from public.chat_messages
    where user_id='10000000-0000-4000-8000-000000000005'
      and body='anonymous guest regression test'
  ) then
    raise exception 'Anonymous Auth guest could not read recent chat';
  end if;
end
$guest_read$;
reset role;

-- The SQL anon role is distinct from an Anonymous Auth user and must not
-- receive direct privileges on authenticated chat tables.
do $sql_anon_privileges$
begin
  if has_table_privilege('anon','public.chat_messages','SELECT')
     or has_table_privilege('anon','public.chat_messages','INSERT')
     or has_table_privilege('anon','public.chat_private_messages','SELECT')
     or has_table_privilege('anon','public.chat_private_messages','INSERT') then
    raise exception 'SQL anon role unexpectedly has direct chat-table privileges';
  end if;
end
$sql_anon_privileges$;

-- Isolated simulation of the college anonchat restrictive feature gate.
-- This deliberately uses a test-only lookup function, not production college tables.
create table public.test_chat_feature_access (
 user_id uuid primary key references auth.users(id),
 anonchat_enabled boolean not null
);
insert into public.test_chat_feature_access(user_id,anonchat_enabled) values
 ('10000000-0000-4000-8000-000000000001',true),
 ('10000000-0000-4000-8000-000000000002',true),
 ('10000000-0000-4000-8000-000000000003',false);
create or replace function public.test_is_my_anonchat_enabled()
returns boolean language sql stable security definer set search_path=''
as $function$
 select coalesce((
   select f.anonchat_enabled from public.test_chat_feature_access f
   where f.user_id=(select auth.uid())
 ),false)
$function$;
revoke all on function public.test_is_my_anonchat_enabled() from public,anon;
grant execute on function public.test_is_my_anonchat_enabled() to authenticated;
create policy test_feature_gate_private_conversations
on public.chat_private_conversations as restrictive for all to authenticated
using (public.test_is_my_anonchat_enabled())
with check (public.test_is_my_anonchat_enabled());
create policy test_feature_gate_private_messages
on public.chat_private_messages as restrictive for all to authenticated
using (public.test_is_my_anonchat_enabled())
with check (public.test_is_my_anonchat_enabled());
create policy test_feature_gate_private_reports
on public.chat_private_reports as restrictive for all to authenticated
using (public.test_is_my_anonchat_enabled())
with check (public.test_is_my_anonchat_enabled());

set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":false}',false);
do $feature_enabled$
begin
 if not exists(select 1 from public.chat_private_conversations
   where id='20000000-0000-4000-8000-000000000001') then
   raise exception 'Enabled college feature gate blocked Account A';
 end if;
end
$feature_enabled$;

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000003","is_anonymous":false}',false);
do $feature_disabled$
begin
 if exists(select 1 from public.chat_private_conversations
   where id='20000000-0000-4000-8000-000000000001') then
   raise exception 'Disabled college feature gate exposed a private conversation';
 end if;
 if exists(select 1 from public.chat_private_messages
   where id='30000000-0000-4000-8000-000000000001') then
   raise exception 'Disabled college feature gate exposed a private message';
 end if;
end
$feature_disabled$;
reset role;

select 'Unified chat Auth identity PostgreSQL runtime passed.' as result;
