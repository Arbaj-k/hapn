-- Serialize public event submissions by normalized email and cap repeats.
-- This is a database-side control: browser honeypot/timing checks are not trusted.
-- Existing rows and submission policies are preserved.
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

  -- The transaction lock closes the concurrent-insert race in a plain COUNT check.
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
