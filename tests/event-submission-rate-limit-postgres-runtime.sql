\\set ON_ERROR_STOP on

-- Isolated PostgreSQL fixture for the DB-04 forward migration.
do $roles$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $roles$;

create table public.event_submissions (
  id bigint generated always as identity primary key,
  submitter_email text not null,
  created_at timestamptz not null default now()
);

\\i supabase/migrations/20261206193000_db04_event_submission_rate_limit.sql

-- Three normalized variants share one quota bucket.
insert into public.event_submissions(submitter_email) values ('Student@example.edu');
insert into public.event_submissions(submitter_email) values (' student@EXAMPLE.edu ');
insert into public.event_submissions(submitter_email) values ('STUDENT@example.edu');

do $limit$
begin
  begin
    insert into public.event_submissions(submitter_email) values (' student@Example.edu ');
    raise exception 'FAIL: fourth same-email submission was accepted';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Too many submissions from this email.%' then raise; end if;
    raise notice 'PASS: fourth same-email submission rejected';
  end;
end
$limit$;

-- Different normalized email addresses have independent quotas.
insert into public.event_submissions(submitter_email) values ('other@example.edu');

-- A caller-supplied backdated timestamp is overwritten with server time.
insert into public.event_submissions(submitter_email, created_at)
values ('backdate@example.edu', now() - interval '2 days');

do $backdate$
declare
  v_created_at timestamptz;
begin
  select created_at into v_created_at
  from public.event_submissions
  where submitter_email = 'backdate@example.edu';
  if v_created_at < clock_timestamp() - interval '10 seconds' then
    raise exception 'FAIL: backdated timestamp was retained';
  end if;
  raise notice 'PASS: client backdated timestamp replaced by server time';
end
$backdate$;

-- Old rows outside the rolling window do not consume the current quota.
insert into public.event_submissions(submitter_email) values ('window@example.edu');
insert into public.event_submissions(submitter_email) values ('window@example.edu');
insert into public.event_submissions(submitter_email) values ('window@example.edu');
update public.event_submissions
set created_at = clock_timestamp() - interval '61 minutes'
where submitter_email = 'window@example.edu';
insert into public.event_submissions(submitter_email) values ('window@example.edu');

-- Reject malformed and overlong addresses at the trigger boundary.
do $invalid$
begin
  begin
    insert into public.event_submissions(submitter_email) values ('   ');
    raise exception 'FAIL: empty email was accepted';
  exception when sqlstate '22023' then
    raise notice 'PASS: empty email rejected';
  end;
  begin
    insert into public.event_submissions(submitter_email) values (repeat('a', 255));
    raise exception 'FAIL: oversized email was accepted';
  exception when sqlstate '22023' then
    raise notice 'PASS: oversized email rejected';
  end;
  begin
    insert into public.event_submissions(submitter_email) values ('not-an-email');
    raise exception 'FAIL: malformed email was accepted';
  exception when sqlstate '22023' then
    raise notice 'PASS: malformed email rejected';
  end;
end
$invalid$;

do $privileges$
declare
  v_search_path text[];
begin
  if has_function_privilege('anon', 'public.limit_event_submission_rate()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.limit_event_submission_rate()', 'EXECUTE') then
    raise exception 'FAIL: browser roles can directly execute the trigger function';
  end if;
  if not exists (
    select 1 from pg_indexes
    where schemaname='public' and tablename='event_submissions'
      and indexname='event_submissions_email_trimmed_created_idx'
  ) then
    raise exception 'FAIL: normalized email/time index is missing';
  end if;
  if not exists (
    select 1 from pg_trigger
    where tgrelid='public.event_submissions'::regclass
      and tgname='event_submission_rate_limit' and not tgisinternal
  ) then
    raise exception 'FAIL: event submission rate-limit trigger is missing';
  end if;
  select proconfig into v_search_path
  from pg_proc
  where oid='public.limit_event_submission_rate()'::regprocedure;
  if v_search_path is null or not ('search_path=""' = any(v_search_path)) then
    raise exception 'FAIL: trigger function does not have an empty search_path';
  end if;
  raise notice 'PASS: trigger, index, function grants and empty search_path';
end
$privileges$;

\\echo 'DB-04 event submission rate-limit PostgreSQL runtime checks passed.'
