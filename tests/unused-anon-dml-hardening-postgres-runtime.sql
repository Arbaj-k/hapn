\set ON_ERROR_STOP on

do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $roles$;

create table public.chat_rooms(id int primary key, is_open boolean not null);
create table public.college_email_domains(id int primary key, is_active boolean not null);
create table public.colleges(id int primary key, is_active boolean not null);
create table public.fests(id int primary key, is_published boolean not null);
create table public.event_archive(id int primary key);
create table public.event_submissions(id int primary key, status text not null);

grant all on all tables in schema public to anon, authenticated, service_role;

alter table public.chat_rooms enable row level security;
alter table public.college_email_domains enable row level security;
alter table public.colleges enable row level security;
alter table public.fests enable row level security;
alter table public.event_archive enable row level security;
alter table public.event_submissions enable row level security;

create policy public_chat_rooms_read on public.chat_rooms for select to anon using (is_open);
create policy public_college_domains_read on public.college_email_domains for select to anon using (is_active);
create policy public_colleges_read on public.colleges for select to anon using (is_active);
create policy public_fests_read on public.fests for select to anon using (is_published);
create policy public_event_submissions_insert on public.event_submissions
  for insert to anon with check (status='pending');

\i supabase/migrations/20261201140000_revoke_unused_anon_dml.sql

do $check$
begin
  if has_table_privilege('anon','public.chat_rooms','INSERT')
     or has_table_privilege('anon','public.chat_rooms','UPDATE')
     or has_table_privilege('anon','public.chat_rooms','DELETE')
     or has_table_privilege('anon','public.college_email_domains','INSERT')
     or has_table_privilege('anon','public.colleges','DELETE')
     or has_table_privilege('anon','public.fests','UPDATE') then
    raise exception 'FAIL: anon retained DML grants without anon policies';
  end if;
  if has_table_privilege('anon','public.event_archive','SELECT')
     or has_table_privilege('anon','public.event_archive','INSERT')
     or has_table_privilege('anon','public.event_archive','UPDATE')
     or has_table_privilege('anon','public.event_archive','DELETE') then
    raise exception 'FAIL: anon retained event_archive privileges';
  end if;
  if has_table_privilege('anon','public.event_submissions','SELECT')
     or has_table_privilege('anon','public.event_submissions','UPDATE')
     or has_table_privilege('anon','public.event_submissions','DELETE') then
    raise exception 'FAIL: anon retained event_submissions privileges beyond INSERT';
  end if;
  if not has_table_privilege('anon','public.event_submissions','INSERT')
     or not has_table_privilege('anon','public.chat_rooms','SELECT')
     or not has_table_privilege('anon','public.college_email_domains','SELECT')
     or not has_table_privilege('anon','public.colleges','SELECT')
     or not has_table_privilege('anon','public.fests','SELECT') then
    raise exception 'FAIL: supported anonymous access was removed';
  end if;
  if not has_table_privilege('authenticated','public.chat_rooms','INSERT')
     or not has_table_privilege('service_role','public.event_archive','DELETE') then
    raise exception 'FAIL: non-anon privileges changed';
  end if;
  raise notice 'PASS: anon DML narrowed while public read and event INSERT paths remain';
end
$check$;

\echo 'Unused anon DML PostgreSQL runtime checks passed.'
