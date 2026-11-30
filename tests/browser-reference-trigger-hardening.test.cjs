const fs = require('node:fs');
const assert = require('node:assert/strict');

const migration = fs.readFileSync(
  'supabase/migrations/20261201130000_revoke_browser_reference_trigger.sql',
  'utf8'
);

assert.match(migration, /revoke\s+references,\s*trigger\s+on\s+all\s+tables\s+in\s+schema\s+public/i);
assert.match(migration, /from\s+public,\s*anon,\s*authenticated/i);
assert.match(migration, /alter default privileges for role postgres in schema public[\s\S]*?revoke references, trigger on tables/i);
assert.match(migration, /begin;[\s\S]*commit;/i);
assert.doesNotMatch(migration, /revoke\s+(?:all|select|insert|update|delete|truncate)\b/i,
  'The migration must only remove REFERENCES and TRIGGER');
assert.doesNotMatch(migration, /from[^;]*service_role/i,
  'Backend service_role grants must remain unchanged');

console.log('Browser REFERENCES/TRIGGER privilege static checks passed.');
