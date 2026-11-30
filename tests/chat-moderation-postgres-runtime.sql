\set ON_ERROR_STOP on

-- Runtime regression fixture for the forward-only production chat moderation migration.
-- Run after tests/admin-mfa-postgres-runtime.sql in the same disposable PostgreSQL DB.
create table if not exists auth.users (id uuid primary key);
insert into auth.users(id) values
 ('11111111-1111-4111-8111-111111111111'),
 ('22222222-2222-4222-8222-222222222222'),
 ('33333333-3333-4333-8333-333333333333'),
 ('44444444-4444-4444-8444-444444444444'),
 ('66666666-6666-4666-8666-666666666666')
on conflict do nothing;
insert into public.profiles(user_id,role,is_active) values
 ('66666666-6666-4666-8666-666666666666','super_admin',false);

create or replace function public.is_real_campus_user()
returns boolean language sql stable set search_path = ''
as $$
 select (select auth.uid()) is not null
   and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false
$$;

create table public.chat_messages (
 id uuid primary key, body text not null, deleted_at timestamptz
);
create table public.chat_reports (
 id uuid primary key, reporter_id uuid not null, message_id uuid not null,
 reason text not null, details text, status text not null default 'open'
);
create table public.chat_private_conversations (
 id uuid primary key, user_a uuid not null, user_b uuid not null
);
create table public.chat_private_messages (
 id uuid primary key, conversation_id uuid not null,
 sender_id uuid not null, body text not null, deleted_at timestamptz
);
create table public.chat_private_reports (
 id uuid primary key, reporter_id uuid not null, message_id uuid not null,
 reason text not null, details text, status text not null default 'open'
);

alter table public.chat_messages enable row level security;
alter table public.chat_reports enable row level security;
alter table public.chat_private_conversations enable row level security;
alter table public.chat_private_messages enable row level security;
alter table public.chat_private_reports enable row level security;

grant usage on schema public, auth to authenticated;
grant select, insert, update, delete, truncate on public.chat_messages, public.chat_reports,
 public.chat_private_conversations, public.chat_private_messages,
 public.chat_private_reports to authenticated;

insert into public.chat_messages(id,body) values
 ('aaaaaaaa-0000-4000-8000-000000000001','public evidence');
insert into public.chat_reports(id,reporter_id,message_id,reason) values
 ('aaaaaaaa-0000-4000-8000-000000000002','44444444-4444-4444-8444-444444444444',
  'aaaaaaaa-0000-4000-8000-000000000001','spam');
insert into public.chat_private_conversations(id,user_a,user_b) values
 ('bbbbbbbb-0000-4000-8000-000000000001','44444444-4444-4444-8444-444444444444',
  '22222222-2222-4222-8222-222222222222');
insert into public.chat_private_messages(id,conversation_id,sender_id,body) values
 ('bbbbbbbb-0000-4000-8000-000000000002','bbbbbbbb-0000-4000-8000-000000000001',
  '44444444-4444-4444-8444-444444444444','private evidence');
insert into public.chat_private_reports(id,reporter_id,message_id,reason) values
 ('bbbbbbbb-0000-4000-8000-000000000003','44444444-4444-4444-8444-444444444444',
  'bbbbbbbb-0000-4000-8000-000000000002','harassment');

\i supabase/migrations/20261130170000_restore_chat_moderation_security.sql

-- Super Admin at AAL1 cannot review global chat evidence.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","is_anonymous":false}',false);
set role authenticated;
do $aal1_denied$
begin
 if (select count(*) from public.chat_reports) <> 0
   or (select count(*) from public.chat_messages) <> 0
   or (select count(*) from public.chat_private_reports) <> 0 then
   raise exception 'FAIL: AAL1 Super Admin received chat moderation access';
 end if;
end
$aal1_denied$;
reset role;

-- Active Super Admin with AAL2 and a live Auth session can read the
-- moderation audit, but raw chat history and report rows remain hidden.
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","is_anonymous":false}',false);
set role authenticated;
do $super_admin_privacy$
begin
 if (select count(*) from public.chat_reports) <> 0
   or (select count(*) from public.chat_messages) <> 0
   or (select count(*) from public.chat_private_reports) <> 0
   or (select count(*) from public.chat_private_messages) <> 0
   or (select count(*) from public.chat_private_conversations) <> 0 then
   raise exception 'FAIL: Super Admin can read raw chat history or report rows outside Hapn Inbox';
 end if;
 if (select count(*) from public.chat_moderation_audit) <> 0 then
   raise exception 'FAIL: audit log should initially be empty';
 end if;
end
$super_admin_privacy$;
reset role;

-- Simulate the trusted inbox status-sync trigger running with the admin JWT
-- context; report and message audit triggers must record actor and changes.
update public.chat_reports set status='reviewed'
 where id='aaaaaaaa-0000-4000-8000-000000000002';
update public.chat_messages set deleted_at=now()
 where id='aaaaaaaa-0000-4000-8000-000000000001';

do $audit_assert$
begin
 if (select count(*) from public.chat_moderation_audit
     where actor_id='11111111-1111-4111-8111-111111111111') <> 2 then
   raise exception 'FAIL: moderation actions were not audited';
 end if;
 if has_table_privilege('authenticated','public.chat_moderation_audit','UPDATE')
   or has_table_privilege('authenticated','public.chat_moderation_audit','DELETE') then
   raise exception 'FAIL: authenticated role can mutate audit records';
 end if;
end
$audit_assert$;

-- AAL2 without a live Auth session must not retain moderator access.
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","is_anonymous":false}',false);
set role authenticated;
do $stale_session_denied$
begin
 if (select count(*) from public.chat_reports) <> 0
   or (select count(*) from public.chat_messages) <> 0
   or (select count(*) from public.chat_private_reports) <> 0 then
   raise exception 'FAIL: stale Super Admin session retained chat moderation access';
 end if;
end
$stale_session_denied$;
reset role;

-- College Admins and legacy admins must not receive global chat moderation.
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","is_anonymous":false}',false);
set role authenticated;
do $college_admin_denied$
begin
 if (select count(*) from public.chat_reports) <> 0
   or (select count(*) from public.chat_messages) <> 0
   or (select count(*) from public.chat_private_reports) <> 0 then
   raise exception 'FAIL: College Admin received global chat moderation access';
 end if;
end
$college_admin_denied$;
reset role;

select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal2","is_anonymous":false}',false);
set role authenticated;
do $legacy_admin_denied$
begin
 if (select count(*) from public.chat_reports) <> 0
   or (select count(*) from public.chat_messages) <> 0
   or (select count(*) from public.chat_private_reports) <> 0 then
   raise exception 'FAIL: legacy admins row granted global chat moderation';
 end if;
end
$legacy_admin_denied$;
reset role;

-- An inactive Super Admin is denied global moderation.
select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',false);
select set_config('request.jwt.claims','{"sub":"66666666-6666-4666-8666-666666666666","aal":"aal2","is_anonymous":false}',false);
set role authenticated;
do $inactive_super_admin_denied$
begin
 if (select count(*) from public.chat_reports) <> 0
   or (select count(*) from public.chat_messages) <> 0 then
   raise exception 'FAIL: inactive Super Admin received global chat moderation';
 end if;
end
$inactive_super_admin_denied$;
reset role;

-- A conversation participant can still read their own private conversation/evidence.
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1","is_anonymous":false}',false);
set role authenticated;
do $participant_access$
begin
 if (select count(*) from public.chat_private_conversations) <> 1
   or (select count(*) from public.chat_private_messages) <> 1
   or (select count(*) from public.chat_private_reports) <> 1 then
   raise exception 'FAIL: participant private-chat visibility changed unexpectedly';
 end if;
end
$participant_access$;
reset role;

select set_config('request.jwt.claim.sub','',false);
select set_config('request.jwt.claims','{}',false);
