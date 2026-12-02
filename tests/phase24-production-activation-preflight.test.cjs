'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..');
const read = file => fs.readFileSync(path.join(root, file), 'utf8');
const exists = file => fs.existsSync(path.join(root, file));

const planPath = 'docs/PHASE24_PRODUCTION_ACTIVATION_PACKAGE.md';
assert.ok(exists(planPath), 'Phase 24 activation package must exist');
const plan = read(planPath);

// The activation package is documentation/preflight only: it must never
// silently authorize production writes or migration-history repair.
for (const phrase of [
  'not authorization to execute',
  'Do not run `supabase db push`',
  'Do not create one or use production as a test environment',
  'Forty-two hosted rows',
  'remove_fest_activity_limit',
  'No production SQL, migration-ledger, Auth-user, storage, or Edge Function changes'
]) assert.ok(plan.includes(phrase), 'Missing safety contract: ' + phrase);

const orderedMigrations = [
  '20261130000200_phase3_admin_mfa_enforcement.sql',
  '20261130000300_phase3_inactive_admin_mfa_guard.sql',
  '20261130000400_phase3_admin_session_revocation.sql',
  '20261130000500_phase3_edge_live_session_guard.sql',
  '20261130190000_phase4_college_verification_student_profiles.sql',
  '20261130200000_phase4_finalize_student_verification.sql',
  '20261130210000_phase4_verification_request_cancellation_status.sql',
  '20261130220000_phase4_atomic_email_verification_rate_limit.sql',
  '20261201180000_phase4_public_student_profile_ids.sql',
  '20261201190000_phase19_profile_avatar_storage.sql'
];
let previous = -1;
for (const file of orderedMigrations) {
  assert.ok(exists('supabase/migrations/' + file), 'Missing canonical migration: ' + file);
  const position = plan.indexOf(file);
  assert.ok(position > previous, 'Activation package migration order is incorrect at ' + file);
  previous = position;
}

const phase3 = orderedMigrations.slice(0, 4).map(f => read('supabase/migrations/' + f));
assert.match(phase3[0], /require_admin_aal2_for_sensitive_writes/);
assert.match(phase3[1], /inactive administrator accounts cannot perform privileged writes/i);
assert.match(phase3[2], /require_live_admin_session_for_sensitive_writes/);
assert.match(phase3[3], /is_live_auth_session/);

const phase4 = orderedMigrations.slice(4, 9).map(f => read('supabase/migrations/' + f));
assert.match(phase4[0], /college_verification_requests/);
assert.match(phase4[0], /on conflict \(user_id\) do nothing/i);
assert.match(phase4[1], /finalize_student_college_verification/);
assert.match(phase4[2], /cancelled/i);
assert.match(phase4[3], /pg_advisory_xact_lock/);
assert.match(phase4[4], /public_id/);
const avatar = read('supabase/migrations/' + orderedMigrations[9]);
assert.match(avatar, /profile-avatars/);

const workflow = read('.github/workflows/multi-college-smoke.yml');
assert.match(workflow, /Run Phase 24 production activation package preflight checks\s+run: node tests\/phase24-production-activation-preflight\.test\.cjs/);
assert.match(workflow, /postgres:17/);

console.log('Phase 24 activation package preflight checks passed (static source/dependency validation only).');
