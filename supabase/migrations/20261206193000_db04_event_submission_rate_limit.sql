-- DB-04: enforce a server-side event submission limit.
-- Forward-only replacement for the unrecorded 20261201100000 source migration.
-- Scope: public INSERT path only; no policy, ACL, row, or migration-ledger edits.
-- Intended limit: at most 3 submissions per normalized email in a rolling hour.

begin;

create or replace function public.limit_event_submission_rate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_email text;
  v_recent_count bigint;
  v_now timestamptz;
begin
  -- Canonicalize the identity. This prevents mixed-case or whitespace
  -- variants from receiving separate rate-limit buckets.
  v_email := pg_catalog.lower(pg_catalog.btrim(coalesce(new.submitter_email, '')));

  if v_email = ''
     or pg_catalog.char_length(v_email) > 254
     or v_email !~ '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' then
    raise exception using
      errcode = '22023',
      message = 'Please enter a valid email address.';
  end if;

  new.submitter_email := v_email;

  -- Serialize inserts for this normalized email so concurrent requests
  -- cannot all pass the count check before any of them commits.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_email, 2026120619)
  );

  -- Take the timestamp after acquiring the lock. A request that waited for
  -- another transaction must not enter the window with a stale timestamp.
  v_now := pg_catalog.clock_timestamp();
  new.created_at := v_now;

  select pg_catalog.count(*)
    into v_recent_count
  from public.event_submissions s
  where pg_catalog.lower(pg_catalog.btrim(s.submitter_email)) = v_email
    and s.created_at > v_now - interval '1 hour';

  if v_recent_count >= 3 then
    raise exception using
      errcode = 'P0001',
      message = 'Too many submissions from this email. Please try again later.';
  end if;

  return new;
end;
$function$;

revoke all on function public.limit_event_submission_rate()
  from public, anon, authenticated;

create index if not exists event_submissions_email_trimmed_created_idx
  on public.event_submissions (
    (pg_catalog.lower(pg_catalog.btrim(submitter_email))),
    created_at desc
  );

drop trigger if exists event_submission_rate_limit
  on public.event_submissions;

create trigger event_submission_rate_limit
before insert on public.event_submissions
for each row
execute function public.limit_event_submission_rate();

commit;
