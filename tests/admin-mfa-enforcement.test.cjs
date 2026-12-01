const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');

const mfaPage = read('js/admin-mfa.js');
assert.match(mfaPage, /auth\.mfa\.enroll\(\{\s*factorType:\s*'totp'/);
assert.match(mfaPage, /friendly name\.\*already exists\|factor\.\*already exists\|duplicate/i, 'concurrent friendly-name conflicts must be recognized');
assert.match(mfaPage, /data:\s*refreshedFactors[\s\S]{0,120}auth\.mfa\.listFactors\(\)/, 'a friendly-name conflict must re-check existing factors');
assert.match(mfaPage, /An authenticator was already registered\. Verify with your existing app\./, 'verified factor race must recover to challenge mode');
assert.match(mfaPage, /auth\.mfa\.challenge\(\{\s*factorId\s*\}/);
assert.match(mfaPage, /auth\.mfa\.verify\(\{\s*factorId,\s*challengeId,\s*code\s*\}/);
assert.match(mfaPage, /currentLevel\s*===\s*'aal2'/);
assert.match(mfaPage, /startsWith\('\/admin\/'\)/);
assert.match(mfaPage, /verifiedFactors\s*=\s*\(factors\.totp\s*\|\|\s*\[\]\)\.filter/);
assert.match(mfaPage, /auth\.mfa\.challenge\(\{\s*factorId\s*\}\)/);
assert.match(mfaPage, /mfa-factor-select/);
assert.match(read('admin/mfa.html'), /id="mfa-factor-select"/);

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

const inactiveGuard = read('supabase/migrations/20261130000300_phase3_inactive_admin_mfa_guard.sql');
assert.match(inactiveGuard, /v_profile_found\s*:=\s*found/i);
assert.match(inactiveGuard, /if\s+v_profile_found\s+then[\s\S]*?v_actor_role in \('super_admin', 'college_admin'\)[\s\S]*?v_actor_active is not true/i);
assert.match(inactiveGuard, /Inactive administrator accounts cannot perform privileged writes/);
assert.match(inactiveGuard, /else[\s\S]*?from public\.admins as a[\s\S]*?end if;/);
assert.match(inactiveGuard, /v_admin_actor[\s\S]*?auth\.jwt\(\) ->> 'aal'/);
assert.match(read('tests/admin-mfa-postgres-runtime.sql'), /inactive admin with legacy row rejected even at AAL2/);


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


// Event-push escalation guard: College Admins may trigger only events assigned
// to their own college; Super Admin and legacy global-admin behavior is retained.
const eventPush = read('supabase/functions/send-event-push/index.ts');
assert.match(eventPush, /select\("id,title,category,short_description,description,is_published,college_id"\)/);
assert.match(eventPush, /if \(isCollegeAdmin && event\.college_id !== profile\.college_id\)/);
assert.match(eventPush, /You can only trigger notifications for events belonging to your assigned college/);
assert.match(eventPush, /if \(audience === "all" && isCollegeAdmin\)/);
assert.match(eventPush, /Only Super Admins and legacy global admins can notify all users/);

console.log('Admin MFA enrollment, legacy fallback, dashboard gates, Edge Function AAL2 and database-trigger checks passed.');
