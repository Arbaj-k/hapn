\set ON_ERROR_STOP on

do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $roles$;

alter default privileges for role postgres in schema public
  grant execute on functions to anon, authenticated, service_role;

create table public.cleanup_fixture(id int primary key);
insert into public.cleanup_fixture values (1);

create function public.internal_cleanup_fixture()
returns void language sql
as $$ delete from public.cleanup_fixture where id=1 $$;

create function public.trigger_helper_fixture()
returns trigger language plpgsql
as $$ begin new.updated_at := now(); return new; end $$;

create table public.trigger_fixture(id int primary key, updated_at timestamptz);
create trigger trigger_fixture_updated before update on public.trigger_fixture
for each row execute function public.trigger_helper_fixture();

create function public.explicit_public_rpc_fixture()
returns text language sql as $$ select 'ok'::text $$;
grant execute on function public.explicit_public_rpc_fixture() to anon, authenticated;

\i supabase/migrations/20261201150000_harden_internal_function_execute.sql

do $grants$
begin
  if has_function_privilege('anon','public.internal_cleanup_fixture()','EXECUTE')
     or has_function_privilege('authenticated','public.internal_cleanup_fixture()','EXECUTE')
     or has_function_privilege('anon','public.trigger_helper_fixture()','EXECUTE')
     or has_function_privilege('authenticated','public.trigger_helper_fixture()','EXECUTE') then
    raise exception 'FAIL: browser roles retained internal function EXECUTE';
  end if;
  if not has_function_privilege('anon','public.explicit_public_rpc_fixture()','EXECUTE')
     or not has_function_privilege('authenticated','public.explicit_public_rpc_fixture()','EXECUTE') then
    raise exception 'FAIL: explicit public RPC grant was removed';
  end if;
  if not has_function_privilege('service_role','public.internal_cleanup_fixture()','EXECUTE') then
    raise exception 'FAIL: service_role default function grant was changed';
  end if;
  raise notice 'PASS: internal helper grants removed; explicit RPC and service_role grants preserved';
end
$grants$;

-- Trigger functions remain usable by table triggers even without direct EXECUTE.
insert into public.trigger_fixture(id,updated_at) values (1,now());
update public.trigger_fixture set id=2 where id=1;
do $trigger$
begin
  if not exists(select 1 from public.trigger_fixture where id=2 and updated_at is not null) then
    raise exception 'FAIL: trigger helper no longer fires after direct EXECUTE revoke';
  end if;
  raise notice 'PASS: trigger helper continues to execute through its trigger';
end
$trigger$;

create function public.future_internal_helper()
returns int language sql as $$ select 42 $$;
do $future$
begin
  if has_function_privilege('anon','public.future_internal_helper()','EXECUTE')
     or has_function_privilege('authenticated','public.future_internal_helper()','EXECUTE') then
    raise exception 'FAIL: future postgres-owned function inherited browser EXECUTE';
  end if;
  if not has_function_privilege('service_role','public.future_internal_helper()','EXECUTE') then
    raise exception 'FAIL: future service_role EXECUTE default was changed';
  end if;
  raise notice 'PASS: future functions require explicit browser grants';
end
$future$;

\echo 'Internal function EXECUTE PostgreSQL runtime checks passed.'
