-- DB-04: server-side event submission rate limiting.
-- One normalized email may submit at most 3 rows per rolling hour.
-- Advisory transaction lock prevents concurrent INSERTs racing the COUNT check.
-- Existing rows, RLS policies, grants and submission workflow are preserved.

do $preflight$
begin
  if to_regclass('public.event_submissions') is null then
    raise exception 'DB-04 preflight failed: public.event_submissions is missing';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='event_submissions'
      and column_name='submitter_email' and data_type='text'
  ) then
    raise exception 'DB-04 preflight failed: event_submissions.submitter_email text column is missing';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='event_submissions'
      and column_name='created_at' and data_type='timestamp with time zone'
  ) then
    raise exception 'DB-04 preflight failed: event_submissions.created_at timestamptz column is missing';
  end if;
end
$preflight$;

create or replace function public.limit_event_submission_rate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_email text;
  v_recent_count bigint;
begin
  v_email := pg_catalog.lower(pg_catalog.btrim(coalesce(new.submitter_email, '')));

  if v_email = '' or pg_catalog.char_length(v_email) > 254 then
    raise exception using
      errcode = '22023',
      message = 'Please enter a valid email address.';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_email, 2026120110)
  );

  select pg_catalog.count(*)
    into v_recent_count
  from public.event_submissions s
  where pg_catalog.lower(pg_catalog.btrim(s.submitter_email)) = v_email
    and s.created_at > pg_catalog.now() - interval '1 hour';

  if v_recent_count >= 3 then
    raise exception using
      errcode = 'P0001',
      message = 'Too many submissions from this email. Please try again later.';
  end if;

  return new;
end;
$function$;

revoke all on function public.limit_event_submission_rate() from public, anon, authenticated;

create index if not exists event_submissions_email_created_idx
  on public.event_submissions (
    (pg_catalog.lower(pg_catalog.btrim(submitter_email))),
    created_at desc
  );

drop trigger if exists event_submission_rate_limit on public.event_submissions;
create trigger event_submission_rate_limit
before insert on public.event_submissions
for each row execute function public.limit_event_submission_rate();
