const fs = require('node:fs');
const assert = require('node:assert/strict');

const read = (path) => fs.readFileSync(path, 'utf8');
const truncate = read('supabase/migrations/20261201120000_revoke_browser_truncate_public.sql');
const anonDml = read('supabase/migrations/20261201140000_revoke_unused_anon_dml.sql');
const anonDefaults = read('supabase/migrations/20261202000200_enforce_anon_least_privilege_defaults.sql');
const runtime = read('tests/phase38-public-event-submission-acl-postgres-runtime.sql');
const workflow = read('.github/workflows/multi-college-smoke.yml');

assert.match(truncate, /revoke\s+truncate\s+on\s+all\s+tables\s+in\s+schema\s+public[\s\S]*?from\s+public,\s*anon,\s*authenticated/i);
assert.match(anonDml, /revoke\s+select,\s*update,\s*delete\s+on\s+table\s+public\.event_submissions\s+from\s+anon/i);
assert.doesNotMatch(anonDml, /revoke\s+insert[^;]*public\.event_submissions/i);
assert.match(anonDefaults, /revoke\s+all\s+privileges\s+on\s+table[\s\S]*?public\.event_submissions[\s\S]*?from\s+anon/i);
assert.match(anonDefaults, /grant\s+insert\s+on\s+table\s+public\.event_submissions\s+to\s+anon/i);
assert.match(runtime, /status='pending'/i);
assert.match(runtime, /reviewed_at\s+is\s+null/i);
assert.match(runtime, /c\.is_active/i);
assert.match(runtime, /has_table_privilege\('anon','public\.event_submissions','TRUNCATE'\)/i);
assert.match(runtime, /has_table_privilege\('authenticated','public\.event_submissions','TRUNCATE'\)/i);
assert.match(runtime, /has_table_privilege\('service_role','public\.event_submissions','INSERT'\)/i);
assert.match(workflow, /phase38-public-event-submission-acl-postgres-runtime\.sql/);

console.log('Phase 38 public event-submission ACL static checks passed.');
