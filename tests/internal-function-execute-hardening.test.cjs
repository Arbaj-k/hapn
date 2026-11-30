const fs = require('node:fs');
const assert = require('node:assert/strict');

const migration = fs.readFileSync(
  'supabase/migrations/20261201150000_harden_internal_function_execute.sql',
  'utf8'
);

assert.match(migration, /alter function public\\.hapn_cleanup_expired_chat\\(\\)\\s+set search_path = ''/i);
assert.match(migration, /revoke execute on function public\\.hapn_cleanup_expired_chat\\(\\)\\s+from public, anon, authenticated/i);
assert.match(migration, /revoke execute on function public\\.set_updated_at\\(\\)\\s+from public, anon, authenticated/i);
assert.match(migration, /alter default privileges for role postgres\\s+revoke execute on functions from public/i);
assert.match(migration, /alter default privileges for role postgres in schema public[\\s\\S]*?revoke execute on functions from anon, authenticated/i);
assert.doesNotMatch(migration, /revoke execute on function public\\.(get_public_campus_board_colleges|get_public_campus_board_posts|get_sharencare_home_preview|submit_hapn_inbox)/i,
  'Intentional public discovery and inbox RPCs must remain callable');
assert.match(migration, /begin;[\\s\\S]*commit;/i);

console.log('Internal function EXECUTE hardening static checks passed.');
