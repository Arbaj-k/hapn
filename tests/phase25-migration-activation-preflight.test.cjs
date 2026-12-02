'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');

const phase3 = [
  'supabase/migrations/20261130000200_phase3_admin_mfa_enforcement.sql',
  'supabase/migrations/20261130000300_phase3_inactive_admin_mfa_guard.sql',
  'supabase/migrations/20261130000400_phase3_admin_session_revocation.sql',
  'supabase/migrations/20261130000500_phase3_edge_live_session_guard.sql'
];
const phase4 = [
  'supabase/migrations/20261130190000_phase4_college_verification_student_profiles.sql',
  'supabase/migrations/20261130200000_phase4_finalize_student_verification.sql',
  'supabase/migrations/20261130210000_phase4_verification_request_cancellation_status.sql',
  'supabase/migrations/20261130220000_phase4_atomic_email_verification_rate_limit.sql',
  'supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql'
];
const phase19 = 'supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql';
const packagePath = 'docs/PHASE24_PRODUCTION_ACTIVATION_PACKAGE.md';
const expectedOrder = [...phase3, ...phase4, phase19];

for (const file of expectedOrder) {
  assert.ok(fs.existsSync(file), 'Required migration source is missing: ' + file);
  const source = fs.readFileSync(file, 'utf8');
  assert.ok(source.trim().length > 0, 'Migration source is empty: ' + file);
}
assert.deepEqual(expectedOrder, [...expectedOrder].sort(), 'Canonical Phase 3 → 4 → 19 order must be timestamp order');

// Phase 3 chain contracts: correction depends on the first function; session guard
// precedes the service-role RPC used by protected Edge Functions.
const mfa = fs.readFileSync(phase3[0], 'utf8');
const inactiveGuard = fs.readFileSync(phase3[1], 'utf8');
const liveGuard = fs.readFileSync(phase3[2], 'utf8');
const edgeRpc = fs.readFileSync(phase3[3], 'utf8');
assert.match(mfa, /create or replace function public\.require_admin_aal2_for_sensitive_writes/i);
assert.match(inactiveGuard, /create or replace function public\.require_admin_aal2_for_sensitive_writes/i);
assert.match(inactiveGuard, /v_profile_found := found/i);
assert.match(liveGuard, /create or replace function public\.require_live_admin_session_for_sensitive_writes/i);
assert.match(liveGuard, /auth\.sessions/i);
assert.match(liveGuard, /revoke_deactivated_college_admin_sessions/i);
assert.match(edgeRpc, /create or replace function public\.is_live_auth_session\(p_user_id uuid, p_session_id uuid\)/i);
assert.match(edgeRpc, /revoke all on function public\.is_live_auth_session\(uuid, uuid\) from public, anon, authenticated/i);
assert.match(edgeRpc, /grant execute on function public\.is_live_auth_session\(uuid, uuid\) to service_role/i);

// Phase 4 and Phase 19 must remain downstream of Phase 3 and ordered themselves.
const core = fs.readFileSync(phase4[0], 'utf8');
assert.match(core, /on conflict\s*\(user_id\)\s*do nothing/i);
assert.match(core, /coalesce\(u\.is_anonymous,false\)\s*=\s*false/i);
const avatar = fs.readFileSync(phase19, 'utf8');
assert.match(avatar, /profile-avatars/i);
assert.match(avatar, /storage\.foldername\(name\).*auth\.uid/i);
assert.match(avatar, /for insert[\s\S]*?to authenticated/i);
assert.match(avatar, /for update[\s\S]*?using[\s\S]*?with check/i);
assert.match(avatar, /for delete[\s\S]*?to authenticated/i);

// The activation package is a review-only safety gate, not an execution script.
assert.ok(fs.existsSync(packagePath), 'Phase 24 activation package is missing');
const pkg = fs.readFileSync(packagePath, 'utf8');
for (const file of expectedOrder) {\n  const basename = file.split('/').pop();\n  assert.ok(pkg.includes(basename), 'Activation package omits ' + basename);\n}
assert.match(pkg, /not authorization to execute/i);
assert.match(pkg, /Do not run `supabase db push`/i);
assert.match(pkg, /migration repair/i);
assert.match(pkg, /explicit approval/i);
assert.match(pkg, /Forty-two hosted rows/i);
assert.match(pkg, /98 anonymous/i);
assert.match(pkg, /No production SQL[\s\S]*?changes were performed/i);

console.log('Phase 25 preflight passed: 4 Phase 3 + 5 Phase 4 + Phase 19 source files, dependency contracts, avatar ownership guards, and review-only activation package.');
