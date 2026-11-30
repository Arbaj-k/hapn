const fs = require('node:fs');
const assert = require('node:assert/strict');

const migration = fs.readFileSync(
  'supabase/migrations/20261201110000_phase3_event_submission_review_mfa_guard.sql',
  'utf8'
);

assert.match(migration, /to_regprocedure\('public\.require_admin_aal2_for_sensitive_writes\(\)'\)/i);
assert.match(migration, /to_regprocedure\('public\.require_live_admin_session_for_sensitive_writes\(\)'\)/i);
assert.match(migration, /before update or delete on public\.event_submissions/i);
assert.match(migration, /aaa_require_live_admin_session_event_submissions/i);
assert.match(migration, /require_admin_aal2_event_submissions/i);
assert.doesNotMatch(migration, /before insert on public\.event_submissions/i,
  'Public event submission INSERTs must remain unaffected');
assert.match(migration, /begin;[\s\S]*commit;/i);

console.log('Event submission admin MFA guard static checks passed.');
