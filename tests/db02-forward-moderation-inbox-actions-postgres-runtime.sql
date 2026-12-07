\set ON_ERROR_STOP on

-- DB-02 forward migration test. All identities and records are synthetic.
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon; end if;
end
$roles$;

create schema auth;
create table auth.users(id uuid primary key);
create table auth.sessions(id uuid primary key, user_id uuid not null references auth.users(id), aal text not null default 'aal1', not_after timestamptz);
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb
$$;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(auth.jwt()->>'sub','')::uuid
$$;
grant usage on schema auth to authenticated;
grant execute on function auth.jwt(),auth.uid() to authenticated;

create table public.profiles(user_id uuid primary key references auth.users(id), role text not null, is_active boolean not null);
create or replace function public.is_real_campus_user()
returns boolean language sql stable set search_path=''
as $$ select (select auth.uid()) is not null and coalesce(((select auth.jwt())->>'is_anonymous')::boolean,false)=false $$;

create table public.chat_messages(id uuid primary key, user_id uuid not null, body text not null, deleted_at timestamptz);
create table public.chat_private_messages(id uuid primary key, conversation_id uuid not null, sender_id uuid not null, body text not null, deleted_at timestamptz);
create table public.chat_reports(id uuid primary key, reporter_id uuid not null, message_id uuid not null, status text not null default 'open');
create table public.chat_private_reports(id uuid primary key, reporter_id uuid not null, message_id uuid not null, status text not null default 'open');
create table public.hapn_inbox(id uuid primary key, college_id uuid, source_type text not null, source_id uuid not null);
create or replace function public.is_super_admin()
returns boolean language sql stable set search_path=''
as $$ select exists(select 1 from public.profiles p where p.user_id=(select auth.uid()) and p.role='super_admin' and p.is_active) $$;
create or replace function public.is_college_admin()
returns boolean language sql stable set search_path=''
as $$ select false $$;
create or replace function public.current_college_id()
returns uuid language sql stable set search_path=''
as $$ select null::uuid $$;
alter table public.chat_messages enable row level security;
alter table public.chat_private_messages enable row level security;
alter table public.chat_reports enable row level security;
alter table public.chat_private_reports enable row level security;
alter table public.hapn_inbox enable row level security;

-- Browser role gets read-only access to evidence tables; no direct mutation grants.
grant select on public.chat_messages,public.chat_private_messages,public.chat_reports,public.chat_private_reports to authenticated;
grant select,update on public.hapn_inbox to authenticated;
create policy "Hapn admins read routed inbox" on public.hapn_inbox
 for select to authenticated using (public.is_super_admin());
create policy "Hapn admins update routed inbox" on public.hapn_inbox
 for update to authenticated using (public.is_super_admin()) with check (public.is_super_admin());

insert into auth.users values
 ('10000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002'),
 ('10000000-0000-4000-8000-000000000003');
insert into auth.sessions(id,user_id,aal) values
 ('11000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','aal2'),
 ('11000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003','aal2');
insert into public.profiles values
 ('10000000-0000-4000-8000-000000000001','student',true),
 ('10000000-0000-4000-8000-000000000002','super_admin',true),
 ('10000000-0000-4000-8000-000000000003','super_admin',false);
insert into public.chat_messages values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','public message',null),
 ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','unreported public message',null);
insert into public.chat_private_messages values
 ('30000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','private message',null),
 ('30000000-0000-4000-8000-000000000002','40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','unreported private message',null);
insert into public.chat_reports values
 ('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','open');
insert into public.chat_private_reports values
 ('60000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','open');
insert into public.hapn_inbox(id,source_type,source_id) values
 ('70000000-0000-4000-8000-000000000001','chat_report','50000000-0000-4000-8000-000000000001'),
 ('70000000-0000-4000-8000-000000000002','private_chat_report','60000000-0000-4000-8000-000000000001');

\ir ../supabase/migrations/20261207120000_secure_chat_moderation_inbox_actions.sql

-- Production already has Super Admin-only inbox access; model that boundary here.
create policy inbox_super_admin_select on public.hapn_inbox
 for select to authenticated using (public.is_chat_moderator());

do $privileges$
begin
 if has_table_privilege('authenticated','public.chat_messages','UPDATE')
    or has_table_privilege('authenticated','public.chat_private_messages','UPDATE')
    or has_table_privilege('authenticated','public.chat_reports','UPDATE')
    or has_table_privilege('authenticated','public.chat_private_reports','UPDATE') then
   raise exception 'Browser role unexpectedly has direct moderation UPDATE grants';
 end if;
 if has_table_privilege('authenticated','public.chat_moderation_audit','INSERT')
    or has_table_privilege('authenticated','public.chat_moderation_audit','UPDATE')
    or has_table_privilege('authenticated','public.chat_moderation_audit','DELETE') then
   raise exception 'Browser role can mutate moderation audit table';
 end if;
end
$privileges$;

-- Student cannot list the central inbox or invoke the hide action.
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":false,"aal":"aal2"}',false);
do $student_denied$
begin
 if exists(select 1 from public.hapn_inbox) then raise exception 'Student read central moderation inbox'; end if;
 begin
   perform public.hide_reported_chat_message('70000000-0000-4000-8000-000000000001');
   raise exception 'Student hid a reported message';
 exception when others then
   if sqlerrm = 'Student hid a reported message' then raise; end if;
 end;
end
$student_denied$;
reset role;

-- Active Super Admin without AAL2 or a valid session is denied.
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":false,"aal":"aal1","session_id":"11000000-0000-4000-8000-000000000002"}',false);
do $aal_denied$
begin
 if public.is_chat_moderator() then raise exception 'AAL1 Super Admin incorrectly authorized'; end if;
 if exists(select 1 from public.hapn_inbox) then raise exception 'AAL1 Super Admin read moderation Inbox'; end if;
 begin
   perform public.hide_reported_chat_message('70000000-0000-4000-8000-000000000001');
   raise exception 'AAL1 Super Admin hid a message';
 exception when others then
   if sqlerrm = 'AAL1 Super Admin hid a message' then raise; end if;
 end;
end
$aal_denied$;
reset role;

-- Inactive Super Admin must not see the moderation Inbox.
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000003","is_anonymous":false,"aal":"aal2","session_id":"11000000-0000-4000-8000-000000000003"}',false);
do $inactive_admin_denied$
begin
 if public.is_chat_moderator() then raise exception 'Inactive Super Admin incorrectly authorized'; end if;
 if exists(select 1 from public.hapn_inbox) then raise exception 'Inactive Super Admin read moderation Inbox'; end if;
end
$inactive_admin_denied$;
reset role;

-- Active Super Admin with AAL2 and matching live session can review inbox and
-- hide only the exact message associated with each routed report.
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":false,"aal":"aal2","session_id":"11000000-0000-4000-8000-000000000002"}',false);
do $super_admin_allowed$
begin
 if not public.is_chat_moderator() then raise exception 'Valid Super Admin session rejected'; end if;
 if (select count(*) from public.hapn_inbox) <> 2 then raise exception 'Super Admin cannot review routed chat reports'; end if;
 if not public.hide_reported_chat_message('70000000-0000-4000-8000-000000000001') then raise exception 'Public report action failed'; end if;
 if not public.hide_reported_chat_message('70000000-0000-4000-8000-000000000002') then raise exception 'Private report action failed'; end if;
end
$super_admin_allowed$;
reset role;

-- Simulate the trusted server-side report-status workflow; browser roles do not receive raw report UPDATE grants.
update public.chat_reports set status='resolved' where id='50000000-0000-4000-8000-000000000001';
update public.chat_private_reports set status='resolved' where id='60000000-0000-4000-8000-000000000001';

do $final_assertions$
begin
 if (select deleted_at from public.chat_messages where id='20000000-0000-4000-8000-000000000001') is null then
   raise exception 'Reported public message was not hidden';
 end if;
 if (select deleted_at from public.chat_messages where id='20000000-0000-4000-8000-000000000002') is not null then
   raise exception 'Unreported public message was hidden';
 end if;
 if (select deleted_at from public.chat_private_messages where id='30000000-0000-4000-8000-000000000001') is null then
   raise exception 'Reported private message was not hidden';
 end if;
 if (select deleted_at from public.chat_private_messages where id='30000000-0000-4000-8000-000000000002') is not null then
   raise exception 'Unreported private message was hidden';
 end if;
 if (select count(*) from public.chat_moderation_audit where actor_id='10000000-0000-4000-8000-000000000002') <> 4 then
   raise exception 'Expected two report-status and two message-hide audit events';
 end if;
 if (select count(*) from public.chat_moderation_audit where actor_id='10000000-0000-4000-8000-000000000002' and event_type in ('public_report_status_changed','private_report_status_changed')) <> 2 then
   raise exception 'Report-status trigger events were not recorded';
 end if;
 if (select count(*) from public.chat_moderation_audit where actor_id='10000000-0000-4000-8000-000000000002' and event_type in ('public_message_hidden','private_message_hidden')) <> 2 then
   raise exception 'Message-hide trigger events were not recorded';
 end if;
 begin
   update public.chat_moderation_audit set actor_role='tampered';
   raise exception 'Audit log UPDATE was allowed';
 exception when others then
   if sqlerrm = 'Audit log UPDATE was allowed' then raise; end if;
 end;
 begin
   delete from public.chat_moderation_audit;
   raise exception 'Audit log DELETE was allowed';
 exception when others then
   if sqlerrm = 'Audit log DELETE was allowed' then raise; end if;
 end;
 begin
   truncate public.chat_moderation_audit;
   raise exception 'Audit log TRUNCATE was allowed';
 exception when others then
   if sqlerrm = 'Audit log TRUNCATE was allowed' then raise; end if;
 end;
end
$final_assertions$;
