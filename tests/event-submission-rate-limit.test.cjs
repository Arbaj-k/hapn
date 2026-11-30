const fs = require('node:fs');
const assert = require('node:assert/strict');

const migration = fs.readFileSync(
  'supabase/migrations/20261201100000_phase_event_submission_rate_limit.sql',
  'utf8'
);

assert.match(migration, /create or replace function public\.limit_event_submission_rate\(\)/i);
assert.match(migration, /security definer[\s\S]*set search_path = ''/i);
assert.match(migration, /pg_advisory_xact_lock[\s\S]*hashtextextended/i,
  'Concurrent inserts for the same normalized email must serialize');
assert.match(migration, /lower\(pg_catalog\.btrim\(s\.submitter_email\)\)/i);
assert.match(migration, /created_at > pg_catalog\.now\(\) - interval '1 hour'/i);
assert.match(migration, /v_recent_count >= 3/i);
assert.match(migration, /Too many submissions from this email/i);
assert.match(migration, /event_submissions_email_created_idx/i);
assert.match(migration, /before insert on public\.event_submissions/i);
assert.match(migration, /revoke all on function public\.limit_event_submission_rate\(\) from public, anon, authenticated/i);
assert.doesNotMatch(migration, /grant execute/i,
  'Trigger function must not become a directly callable public RPC');
assert.doesNotMatch(migration, /delete from public\.event_submissions|truncate public\.event_submissions/i,
  'Rate-limit hardening must not delete historical submissions');

console.log('Event submission rate-limit static checks passed.');
