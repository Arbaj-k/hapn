const fs = require('node:fs');
const assert = require('node:assert/strict');

const migration = fs.readFileSync(
  'supabase/migrations/20261201140000_revoke_unused_anon_dml.sql',
  'utf8'
);

for (const table of ['chat_rooms','college_email_domains','colleges','fests']) {
  assert.match(migration, new RegExp('public\\.' + table + '\\b'));
}
assert.match(migration, /revoke insert, update, delete on table[\s\S]*?from anon/i);
assert.match(migration, /revoke select, insert, update, delete on table\s+public\.event_archive\s+from anon/i);
assert.match(migration, /revoke select, update, delete on table\s+public\.event_submissions\s+from anon/i);
assert.doesNotMatch(migration, /revoke\s+insert[^;]*public\.event_submissions/i,
  'Public event submission INSERT must remain available');
assert.doesNotMatch(migration, /from[^;]*authenticated|from[^;]*service_role/i,
  'Authenticated and backend roles must remain unchanged');
assert.match(migration, /begin;[\s\S]*commit;/i);

console.log('Unused anon DML privilege static checks passed.');
