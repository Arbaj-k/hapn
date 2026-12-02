\set ON_ERROR_STOP on

do $roles$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

drop table if exists public.hapn_inbox_idempotency cascade;
drop table if exists public.hapn_inbox cascade;
drop function if exists public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text);

create table public.hapn_inbox (id uuid primary key);

create function public.submit_hapn_inbox(
  p_user_id uuid,
  p_college_id uuid,
  p_first_name text,
  p_last_name text,
  p_email text,
  p_phone text,
  p_message text,
  p_source_type text,
  p_source_id uuid,
  p_source_label text
)
returns uuid
language plpgsql
as $stub$
declare
  v_id uuid := pg_catalog.gen_random_uuid();
begin
  -- Deliberately slow so the concurrent test overlaps inside the transaction.
  perform pg_catalog.pg_sleep(0.5);
  insert into public.hapn_inbox(id) values (v_id);
  return v_id;
end
$stub$;

\ir ../../supabase/migrations/20261202100000_hapn_inbox_idempotency.sql

do $assert$
declare
  v_first uuid;
  v_replay uuid;
  v_conflict_rejected boolean := false;
  v_count integer;
begin
  v_first := public.submit_hapn_inbox_idempotent(
    '123e4567-e89b-12d3-a456-426614174000', null, null,
    'Test', 'Student', 'test@example.com', null, 'Hello', 'message', null, null
  );
  v_replay := public.submit_hapn_inbox_idempotent(
    '123e4567-e89b-12d3-a456-426614174000', null, null,
    'Test', 'Student', 'test@example.com', null, 'Hello', 'message', null, null
  );
  if v_first is distinct from v_replay then
    raise exception 'Exact retry did not return the original submission ID';
  end if;

  begin
    perform public.submit_hapn_inbox_idempotent(
      '123e4567-e89b-12d3-a456-426614174000', null, null,
      'Test', 'Student', 'test@example.com', null, 'Hello changed', 'message', null, null
    );
  exception when others then
    if sqlerrm = 'This submission key was already used for different details.' then
      v_conflict_rejected := true;
    else
      raise;
    end if;
  end;
  if not v_conflict_rejected then
    raise exception 'Changed payload was not rejected';
  end if;

  select count(*) into v_count from public.hapn_inbox;
  if v_count <> 1 then
    raise exception 'Expected one inbox row after replay/conflict, found %', v_count;
  end if;
end
$assert$;
