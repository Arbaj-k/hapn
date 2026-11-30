const fs = require('node:fs');
const assert = require('node:assert/strict');

const migration = fs.readFileSync(
  'supabase/migrations/20261201120000_revoke_browser_truncate_public.sql',
  'utf8'
);

assert.match(migration, /revoke\s+truncate\s+on\s+all\s+tables\s+in\s+schema\s+public/i);
assert.match(migration, /from\s+public,\s*anon,\s*authenticated/i);
assert.match(migration, /alter default privileges for role postgres in schema public[\s\S]*?revoke truncate on tables/i);
assert.match(migration, /begin;[\s\S]*commit;/i);
assert.doesNotMatch(migration, /revoke\s+(?:all|select|insert|update|delete)\b/i,
  'The migration must remove only TRUNCATE, preserving normal RLS-governed CRUD');
assert.doesNotMatch(migration, /from[^;]*service_role/i,
  'Backend service_role grants must remain unchanged');

console.log('Browser TRUNCATE privilege hardening static checks passed.');
