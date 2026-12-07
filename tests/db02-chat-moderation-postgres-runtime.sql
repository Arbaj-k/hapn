\set ON_ERROR_STOP on

-- DB-02 isolated PostgreSQL regression test. Synthetic users only.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
end
$roles$;

create schema auth;
create table auth.users(id uuid primary key);
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb
$$;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(auth.jwt()->>'sub','')::uuid
$$;
grant usage on schema auth to authenticated;
grant execute on function auth.jwt(),auth.uid() to authenticated;

create table public.profiles(
  user_id uuid primary key references auth.users(id),
  role text not null,
  is_active boolean not null default true
);
create or replace function public.is_real_campus_user()
returns boolean language sql stable set search_path=''
as $$
  select (select auth.uid()) is not null
    and coalesce(((select auth.jwt())->>'is_anonymous')::boolean,false)=false
$$;

create table public.chat_messages(
  id uuid primary key,
  user_id uuid not null references auth.users(id),
  body text not null,
  deleted_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.chat_private_conversations(
  id uuid primary key,
  user_a uuid not null references auth.users(id),
  user_b uuid not null references auth.users(id)
);
create table public.chat_private_messages(
  id uuid primary key,
  conversation_id uuid not null references public.chat_private_conversations(id),
  sender_id uuid not null references auth.users(id),
  body text not null,
  deleted_at timestamptz
);
create table public.chat_reports(
  id uuid primary key,
  reporter_id uuid not null references auth.users(id),
  message_id uuid not null references public.chat_messages(id),
  status text not null default 'open'
);
create table public.chat_private_reports(
  id uuid primary key,
  reporter_id uuid not null references auth.users(id),
  message_id uuid not null references public.chat_private_messages(id),
  status text not null default 'open'
);

alter table public.chat_messages enable row level security;
alter table public.chat_private_conversations enable row level security;
alter table public.chat_private_messages enable row level security;
alter table public.chat_reports enable row level security;
alter table public.chat_private_reports enable row level security;

create policy "public messages readable" on public.chat_messages
 for select to authenticated using (created_at > now()-interval '24 hours');
create policy "participants read conversations" on public.chat_private_conversations
 for select to authenticated using ((select auth.uid()) in (user_a,user_b));
create policy "participants read private messages" on public.chat_private_messages
 for select to authenticated using (exists(
   select 1 from public.chat_private_conversations c
   where c.id=conversation_id and (select auth.uid()) in (c.user_a,c.user_b)
 ));
create policy "reporters read own public reports" on public.chat_reports
 for select to authenticated using (reporter_id=(select auth.uid()));
create policy "reporters read own private reports" on public.chat_private_reports
 for select to authenticated using (reporter_id=(select auth.uid()));

grant select,update on public.chat_messages,public.chat_private_messages,
 public.chat_private_conversations,public.chat_reports,public.chat_private_reports to authenticated;

insert into auth.users(id) values
 ('10000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002'),
 ('10000000-0000-4000-8000-000000000003');
insert into public.profiles(user_id,role,is_active) values
 ('10000000-0000-4000-8000-000000000001','student',true),
 ('10000000-0000-4000-8000-000000000002','super_admin',true),
 ('10000000-0000-4000-8000-000000000003','super_admin',false);
insert into public.chat_messages(id,user_id,body) values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','synthetic public message');
insert into public.chat_private_conversations(id,user_a,user_b) values
 ('30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002');
insert into public.chat_private_messages(id,conversation_id,sender_id,body) values
 ('40000000-0000-4000-8000-000000000001',
  '30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001','synthetic private message');
insert into public.chat_reports(id,reporter_id,message_id,status) values
 ('50000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001','open');
insert into public.chat_private_reports(id,reporter_id,message_id,status) values
 ('60000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '40000000-0000-4000-8000-000000000001','open');

\ir ../supabase/migrations/20261119001000_chat_moderator_role_scope.sql
\ir ../supabase/migrations/20261119001100_chat_moderation_audit_log.sql

do $migration_objects$
begin
 if to_regprocedure('public.is_chat_moderator()') is null then
   raise exception 'Moderator helper was not created';
 end if;
 if to_regclass('public.chat_moderation_audit') is null then
   raise exception 'Moderation audit table was not created';
 end if;
 if not exists(select 1 from information_schema.triggers
   where trigger_schema='public' and trigger_name='hapn_audit_public_chat_report_status') then
   raise exception 'Public report audit trigger missing';
 end if;
end
$migration_objects$;

-- Ordinary student can read their own report, but cannot moderate messages/reports.
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":false}',false);
do $student_denied$
begin
 if public.is_chat_moderator() then raise exception 'Student incorrectly classified as moderator'; end if;
 update public.chat_messages set deleted_at=now()
  where id='20000000-0000-4000-8000-000000000001';
 if (select deleted_at from public.chat_messages
     where id='20000000-0000-4000-8000-000000000001') is not null then
   raise exception 'Student was able to hide a public message';
 end if;
 update public.chat_reports set status='resolved'
  where id='50000000-0000-4000-8000-000000000001';
 if (select status from public.chat_reports
     where id='50000000-0000-4000-8000-000000000001') <> 'open' then
   raise exception 'Student was able to update a report';
 end if;
end
$student_denied$;
reset role;

-- Active platform Super Admin can review and moderate; actions are audited.
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":false}',false);
do $moderator_allowed$
begin
 if not public.is_chat_moderator() then raise exception 'Active Super Admin not recognized as moderator'; end if;
 if not exists(select 1 from public.chat_reports
   where id='50000000-0000-4000-8000-000000000001') then
   raise exception 'Moderator cannot review public report';
 end if;
 if not exists(select 1 from public.chat_private_reports
   where id='60000000-0000-4000-8000-000000000001') then
   raise exception 'Moderator cannot review private report';
 end if;
 if not exists(select 1 from public.chat_private_messages
   where id='40000000-0000-4000-8000-000000000001') then
   raise exception 'Moderator cannot inspect private message evidence';
 end if;
 update public.chat_reports set status='resolved'
  where id='50000000-0000-4000-8000-000000000001';
 update public.chat_private_reports set status='resolved'
  where id='60000000-0000-4000-8000-000000000001';
 update public.chat_messages set deleted_at=now()
  where id='20000000-0000-4000-8000-000000000001';
 update public.chat_private_messages set deleted_at=now()
  where id='40000000-0000-4000-8000-000000000001';
end
$moderator_allowed$;
reset role;

do $audit_assertions$
begin
 if (select count(*) from public.chat_moderation_audit
     where actor_id='10000000-0000-4000-8000-000000000002') <> 4 then
   raise exception 'Expected four moderation audit events (two report status changes, two hides)';
 end if;
 if has_table_privilege('authenticated','public.chat_moderation_audit','INSERT')
    or has_table_privilege('authenticated','public.chat_moderation_audit','UPDATE')
    or has_table_privilege('authenticated','public.chat_moderation_audit','DELETE') then
   raise exception 'Browser role can mutate moderation audit table';
 end if;
end
$audit_assertions$;

-- Inactive Super Admin must not be granted moderator privileges.
set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000003","is_anonymous":false}',false);
do $inactive_admin$
begin
 if public.is_chat_moderator() then raise exception 'Inactive Super Admin incorrectly classified as moderator'; end if;
end
$inactive_admin$;
reset role;
