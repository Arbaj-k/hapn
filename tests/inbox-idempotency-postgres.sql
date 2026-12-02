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
  -- Simulate the underlying RPC rate-limit rejection before any inbox insert.
  if p_email = 'limited@example.com' then
    raise exception 'Too many messages from this email. Please try again later.';
  end if;
  -- Deliberately slow so the concurrent test overlaps inside the transaction.
  perform pg_catalog.pg_sleep(0.5);
  insert into public.hapn_inbox(id) values (v_id);
  return v_id;
end
$stub$;

\ir ../supabase/migrations/20261202100000_hapn_inbox_idempotency.sql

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


do $security_assert$
declare
  v_rejected boolean := false;
  v_before integer;
  v_after integer;
  v_mapping_count integer;
  v_id uuid;
  v_rollback_key uuid := '423e4567-e89b-12d3-a456-426614174000';
  v_cleanup_key uuid := '523e4567-e89b-12d3-a456-426614174000';
  v_fn text := 'public.submit_hapn_inbox_idempotent(uuid,uuid,uuid,text,text,text,text,text,text,uuid,text)';
begin
  if not (select relrowsecurity from pg_catalog.pg_class where oid = 'public.hapn_inbox_idempotency'::regclass) then
    raise exception 'Idempotency table must have RLS enabled';
  end if;
  if has_table_privilege('anon', 'public.hapn_inbox_idempotency', 'SELECT')
     or has_table_privilege('authenticated', 'public.hapn_inbox_idempotency', 'SELECT')
     or has_table_privilege('anon', 'public.hapn_inbox_idempotency', 'INSERT')
     or has_table_privilege('authenticated', 'public.hapn_inbox_idempotency', 'INSERT') then
    raise exception 'Browser roles must not have direct idempotency table access';
  end if;
  if has_function_privilege('anon', v_fn, 'EXECUTE')
     or has_function_privilege('authenticated', v_fn, 'EXECUTE') then
    raise exception 'Browser roles must not execute the idempotency wrapper';
  end if;
  if not has_function_privilege('service_role', v_fn, 'EXECUTE') then
    raise exception 'service_role must execute the idempotency wrapper';
  end if;

  select count(*) into v_before from public.hapn_inbox;
  begin
    perform public.submit_hapn_inbox_idempotent(
      '323e4567-e89b-12d3-a456-426614174000', null, null,
      'Rate', 'Limited', 'limited@example.com', null, 'Please help', 'message', null, null
    );
  exception when others then
    if sqlerrm = 'Too many messages from this email. Please try again later.' then
      v_rejected := true;
    else
      raise;
    end if;
  end;
  if not v_rejected then
    raise exception 'Underlying rate-limit error was not propagated';
  end if;

  select count(*) into v_after from public.hapn_inbox;
  select count(*) into v_mapping_count from public.hapn_inbox_idempotency
   where idempotency_key = '323e4567-e89b-12d3-a456-426614174000';
  if v_after <> v_before or v_mapping_count <> 0 then
    raise exception 'Rate-limited attempt must not persist an inbox row or idempotency mapping';
  end if;

  -- An outer transaction rollback must undo both the inbox row and its key mapping.
  begin
    begin
      perform public.submit_hapn_inbox_idempotent(
        v_rollback_key, null, null, 'Rollback', 'Student', 'rollback@example.com',
        null, 'Rollback this request', 'message', null, null
      );
      raise exception 'simulate caller rollback';
    exception when others then
      if sqlerrm <> 'simulate caller rollback' then
        raise;
      end if;
    end;
  end;
  if exists (select 1 from public.hapn_inbox_idempotency where idempotency_key = v_rollback_key) then
    raise exception 'Caller rollback left an idempotency mapping behind';
  end if;
  if (select count(*) from public.hapn_inbox) <> v_before then
    raise exception 'Caller rollback left an inbox row behind';
  end if;

  -- Existing inbox retention governs mapping retention; deleting an inbox row cascades.
  v_id := public.submit_hapn_inbox_idempotent(
    v_cleanup_key, null, null, 'Cleanup', 'Student', 'cleanup@example.com',
    null, 'Cleanup test row', 'message', null, null
  );
  delete from public.hapn_inbox where id = v_id;
  if exists (select 1 from public.hapn_inbox_idempotency where idempotency_key = v_cleanup_key) then
    raise exception 'Deleting the inbox row must cascade its idempotency mapping';
  end if;
end
$security_assert$;
