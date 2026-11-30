\set ON_ERROR_STOP on

-- Isolated PostgreSQL fixture for the public event-submission rate limiter.
do $roles$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $roles$;

create table public.event_submissions (
  id bigint generated always as identity primary key,
  submitter_email text not null,
  created_at timestamptz not null default now()
);

\i supabase/migrations/20261201100000_phase_event_submission_rate_limit.sql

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

insert into public.event_submissions(submitter_email) values ('other@example.edu');

insert into public.event_submissions(submitter_email, created_at)
values ('window@example.edu', now() - interval '61 minutes');
insert into public.event_submissions(submitter_email) values ('window@example.edu');
insert into public.event_submissions(submitter_email) values ('window@example.edu');
insert into public.event_submissions(submitter_email) values ('window@example.edu');

do $window$
begin
  begin
    insert into public.event_submissions(submitter_email) values ('window@example.edu');
    raise exception 'FAIL: rolling one-hour limit did not reject the fourth recent submission';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Too many submissions from this email.%' then raise; end if;
    raise notice 'PASS: rolling one-hour quota ignores old rows and rejects fourth recent row';
  end;
end
$window$;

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
end
$invalid$;

do $privileges$
begin
  if has_function_privilege('anon', 'public.limit_event_submission_rate()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.limit_event_submission_rate()', 'EXECUTE')
     or has_function_privilege('public', 'public.limit_event_submission_rate()', 'EXECUTE') then
    raise exception 'FAIL: browser roles can directly execute the trigger function';
  end if;
  if not exists (
    select 1 from pg_indexes
    where schemaname='public' and tablename='event_submissions'
      and indexname='event_submissions_email_created_idx'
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
  raise notice 'PASS: trigger, index and function grants';
end
$privileges$;

\echo 'Event submission rate-limit PostgreSQL runtime checks passed.'
