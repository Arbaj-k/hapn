const fs = require('node:fs');
const assert = require('node:assert/strict');

const migrationPath = 'supabase/migrations/20261206193000_db04_event_submission_rate_limit.sql';
const migration = fs.readFileSync(migrationPath, 'utf8');
const runtime = fs.readFileSync('tests/event-submission-rate-limit-postgres-runtime.sql', 'utf8');
const concurrency = fs.readFileSync('tests/event-submission-rate-limit-concurrency.sh', 'utf8');

assert.match(migration, /create or replace function public\.limit_event_submission_rate\(\)/i);
assert.match(migration, /security definer[\s\S]*set search_path = ''/i);
assert.match(migration, /pg_advisory_xact_lock[\s\S]*hashtextextended/i,
  'Concurrent inserts for the same normalized email must serialize');
assert.match(migration, /lower\(pg_catalog\.btrim\(s\.submitter_email\)\)/i);
assert.match(migration, /created_at > v_now - interval '1 hour'/i);
assert.match(migration, /clock_timestamp\(\)/i,
  'The server timestamp must be captured after acquiring the advisory lock');
assert.match(migration, /new\.created_at := v_now/i,
  'Client-supplied timestamps must not control the quota window');
assert.match(migration, /v_recent_count >= 3/i);
assert.match(migration, /Too many submissions from this email/i);
assert.match(migration, /event_submissions_email_trimmed_created_idx/i);
assert.match(migration, /before insert on public\.event_submissions/i);
assert.match(migration, /revoke all on function public\.limit_event_submission_rate\(\)[\s\S]*from public, anon, authenticated/i);
assert.doesNotMatch(migration, /grant execute/i,
  'Trigger function must not become a directly callable public RPC');
assert.doesNotMatch(migration, /delete from public\.event_submissions|truncate public\.event_submissions/i,
  'Rate-limit hardening must not delete historical submissions');

assert.match(runtime, /20261206193000_db04_event_submission_rate_limit\.sql/);
assert.match(runtime, /event_submissions_email_trimmed_created_idx/);
assert.match(runtime, /backdated timestamp/i);
assert.match(concurrency, /for n in 1 2 3 4/);
assert.match(concurrency, /successes.*3/);
assert.match(concurrency, /limited.*1/);

console.log('DB-04 event submission rate-limit static checks passed.');
