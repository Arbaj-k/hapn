const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');

const mfaPage = read('js/admin-mfa.js');
assert.match(mfaPage, /auth\.mfa\.enroll\(\{\s*factorType:\s*'totp'/);
assert.match(mfaPage, /auth\.mfa\.challenge\(\{\s*factorId\s*\}/);
assert.match(mfaPage, /auth\.mfa\.verify\(\{\s*factorId,\s*challengeId,\s*code\s*\}/);
assert.match(mfaPage, /currentLevel\s*===\s*'aal2'/);
assert.match(mfaPage, /startsWith\('\/admin\/'\)/);

for (const file of [
  'admin/inbox.js',
  'admin/notifications.js',
  'js/super-admin.js',
  'js/super-admin-login.js',
  'js/auth.js',
]) {
  const source = read(file);
  assert.match(source, /getAuthenticatorAssuranceLevel\(\)/, file + ' must check MFA assurance');
  assert.match(source, /currentLevel\s*!==\s*'aal2'/, file + ' must block non-AAL2 sessions');
}

for (const file of [
  'supabase/functions/super-admin-api/index.ts',
  'supabase/functions/send-event-push/index.ts',
  'supabase/functions/fcm-notifications/index.ts',
]) {
  const source = read(file);
  assert.match(source, /getClaims\(/, file + ' must validate signed JWT claims');
  assert.match(source, /claims\?\.aal\s*!==\s*['"]aal2['"]/, file + ' must require AAL2');
}

const migration = read('supabase/migrations/20261130000200_phase3_admin_mfa_enforcement.sql');
for (const [table, trigger] of [['colleges', 'colleges'], ['events', 'events'], ['admin_invitations', 'invitations'], ['college_email_domains', 'domains'], ['hapn_inbox', 'inbox'], ['profiles', 'profiles']]) {
  assert.match(migration, new RegExp('create trigger require_admin_aal2_' + trigger + '\\b[\\s\\S]{0,120} on public\\.' + table), table + ' must have an AAL2 trigger');
}
assert.match(migration, /coalesce\(\(select auth\.jwt\(\) ->> 'aal'\), ''\) <> 'aal2'/);
assert.match(migration, /set search_path = ''/);

// This endpoint is intentionally student-facing: it sends a push only for the
// caller's own post and verifies approved college membership and ownership.
const campusPush = read('supabase/functions/send-campus-post-push/index.ts');
assert.match(campusPush, /post\.user_id!==au\.user\.id/);
assert.match(campusPush, /post\.college_id!==member\.college_id/);


// The MFA entry point must retain legacy College Admin support only when the
// profiles table is genuinely absent; other query errors must fail closed.
assert.match(mfaPage, /profilesTableMissing\s*=\s*profileError\s*&&/);
assert.match(mfaPage, /profileError\.code\s*===\s*'42P01'/);
assert.match(mfaPage, /profileError\.code\s*===\s*'PGRST205'/);
assert.match(mfaPage, /if\s*\(profileError\s*&&\s*!profilesTableMissing\)\s*throw profileError/);
assert.match(mfaPage, /if\s*\(profilesTableMissing\s*\|\|\s*\(!profileError\s*&&\s*!profile\)\)/);

console.log('Admin MFA enrollment, legacy fallback, dashboard gates, Edge Function AAL2 and database-trigger checks passed.');
