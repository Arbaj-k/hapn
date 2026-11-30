\set ON_ERROR_STOP on

do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $roles$;

-- Reproduce the broad Supabase default table grants observed in production.
alter default privileges for role postgres in schema public
  grant all on tables to anon, authenticated, service_role;

create table public.existing_browser_table(id bigint primary key);
create table public.existing_rls_table(id bigint primary key);
alter table public.existing_rls_table enable row level security;
grant all on table public.existing_browser_table, public.existing_rls_table
  to anon, authenticated, service_role;

\i supabase/migrations/20261201120000_revoke_browser_truncate_public.sql

-- Current tables lose only TRUNCATE; normal RLS-governed CRUD grants remain.
do $existing$
begin
  if has_table_privilege('anon','public.existing_browser_table','TRUNCATE')
     or has_table_privilege('authenticated','public.existing_browser_table','TRUNCATE')
     or has_table_privilege('anon','public.existing_rls_table','TRUNCATE')
     or has_table_privilege('authenticated','public.existing_rls_table','TRUNCATE') then
    raise exception 'FAIL: browser role retained TRUNCATE on an existing table';
  end if;
  if not has_table_privilege('anon','public.existing_browser_table','SELECT')
     or not has_table_privilege('authenticated','public.existing_browser_table','INSERT')
     or not has_table_privilege('authenticated','public.existing_browser_table','UPDATE')
     or not has_table_privilege('authenticated','public.existing_browser_table','DELETE') then
    raise exception 'FAIL: ordinary CRUD privileges were unexpectedly changed';
  end if;
  if not has_table_privilege('service_role','public.existing_browser_table','TRUNCATE') then
    raise exception 'FAIL: service_role privileges were unexpectedly changed';
  end if;
  raise notice 'PASS: current tables lose only browser TRUNCATE';
end
$existing$;

-- New postgres-owned public tables must not inherit TRUNCATE for browser roles.
create table public.future_browser_table(id bigint primary key);
do $future$
begin
  if has_table_privilege('anon','public.future_browser_table','TRUNCATE')
     or has_table_privilege('authenticated','public.future_browser_table','TRUNCATE') then
    raise exception 'FAIL: future public table inherited browser TRUNCATE';
  end if;
  if not has_table_privilege('service_role','public.future_browser_table','TRUNCATE') then
    raise exception 'FAIL: future service_role default grant was unexpectedly changed';
  end if;
  raise notice 'PASS: future tables do not inherit browser TRUNCATE';
end
$future$;

\echo 'Browser TRUNCATE privilege PostgreSQL runtime checks passed.'
