\set ON_ERROR_STOP on

do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $roles$;

alter default privileges for role postgres in schema public
  grant all on tables to anon, authenticated, service_role;

create table public.existing_browser_table(id bigint primary key);
grant all on table public.existing_browser_table to anon, authenticated, service_role;

\i supabase/migrations/20261201130000_revoke_browser_reference_trigger.sql

do $existing$
begin
  if has_table_privilege('anon','public.existing_browser_table','REFERENCES')
     or has_table_privilege('authenticated','public.existing_browser_table','REFERENCES')
     or has_table_privilege('anon','public.existing_browser_table','TRIGGER')
     or has_table_privilege('authenticated','public.existing_browser_table','TRIGGER') then
    raise exception 'FAIL: browser role retained REFERENCES or TRIGGER';
  end if;
  if not has_table_privilege('anon','public.existing_browser_table','SELECT')
     or not has_table_privilege('authenticated','public.existing_browser_table','INSERT')
     or not has_table_privilege('authenticated','public.existing_browser_table','UPDATE')
     or not has_table_privilege('authenticated','public.existing_browser_table','DELETE') then
    raise exception 'FAIL: normal CRUD grants changed';
  end if;
  if not has_table_privilege('service_role','public.existing_browser_table','REFERENCES')
     or not has_table_privilege('service_role','public.existing_browser_table','TRIGGER') then
    raise exception 'FAIL: service_role privileges changed';
  end if;
  raise notice 'PASS: current table DDL privileges removed, CRUD and service_role preserved';
end
$existing$;

create table public.future_browser_table(id bigint primary key);
do $future$
begin
  if has_table_privilege('anon','public.future_browser_table','REFERENCES')
     or has_table_privilege('authenticated','public.future_browser_table','REFERENCES')
     or has_table_privilege('anon','public.future_browser_table','TRIGGER')
     or has_table_privilege('authenticated','public.future_browser_table','TRIGGER') then
    raise exception 'FAIL: future public table inherited browser DDL privileges';
  end if;
  if not has_table_privilege('service_role','public.future_browser_table','REFERENCES')
     or not has_table_privilege('service_role','public.future_browser_table','TRIGGER') then
    raise exception 'FAIL: future service_role defaults changed';
  end if;
  raise notice 'PASS: future public tables do not inherit browser DDL privileges';
end
$future$;

\echo 'Browser REFERENCES/TRIGGER PostgreSQL runtime checks passed.'
