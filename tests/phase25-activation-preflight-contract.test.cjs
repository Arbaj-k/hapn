'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');

const read = file => fs.readFileSync(file, 'utf8');
const migrationPaths = [
  'supabase/migrations/20261130000200_phase3_admin_mfa_enforcement.sql',
  'supabase/migrations/20261130000300_phase3_inactive_admin_mfa_guard.sql',
  'supabase/migrations/20261130000400_phase3_admin_session_revocation.sql',
  'supabase/migrations/20261130000500_phase3_edge_live_session_guard.sql',
  'supabase/migrations/20261130190000_phase4_college_verification_student_profiles.sql',
  'supabase/migrations/20261130200000_phase4_finalize_student_verification.sql',
  'supabase/migrations/20261130210000_phase4_verification_request_cancellation_status.sql',
  'supabase/migrations/20261130220000_phase4_atomic_email_verification_rate_limit.sql',
  'supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql',
  'supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql'
];

const sql = migrationPaths.map(read);
assert.equal(sql.length, 10);
assert.ok(migrationPaths.every((p, i) => sql[i].length > 100), 'Every activation migration must exist and be non-empty');

// Keep the dependency chain explicit: Phase 3 -> Phase 4 -> public IDs -> avatar storage.
assert.deepEqual(migrationPaths.map(p => p.match(/\/(\d{14})_/)[1]), [
  '20261130000200','20261130000300','20261130000400','20261130000500',
  '20261130190000','20261130200000','20261130210000','20261130220000',
  '20261201180000','20261201190000'
]);

assert.match(sql[0], /create or replace function public\.require_admin_aal2_for_sensitive_writes\(\)/i);
assert.match(sql[0], /create trigger require_admin_aal2_profiles/i);
assert.match(sql[1], /v_profile_found := found/i);
assert.match(sql[1], /Inactive administrator accounts cannot perform privileged writes/i);
assert.match(sql[2], /create or replace function public\.require_live_admin_session_for_sensitive_writes\(\)/i);
assert.match(sql[2], /delete from auth\.sessions/i);
assert.match(sql[2], /create trigger revoke_college_admin_sessions_on_deactivation/i);
assert.match(sql[3], /create or replace function public\.is_live_auth_session\(p_user_id uuid, p_session_id uuid\)/i);
assert.match(sql[3], /grant execute on function public\.is_live_auth_session\(uuid, uuid\) to service_role/i);
assert.match(sql[3], /revoke all on function public\.is_live_auth_session\(uuid, uuid\) from public, anon, authenticated/i);

assert.match(sql[4], /on conflict \(user_id\) do nothing/i);
assert.match(sql[4], /coalesce\(u\.is_anonymous,false\) = false/i);
assert.match(sql[4], /create table if not exists public\.college_verification_requests/i);
assert.match(sql[5], /college_verification/i);
assert.match(sql[6], /cancel/i);
assert.match(sql[7], /advisory|for update/i);
assert.match(sql[8], /public_id/i);
assert.match(sql[9], /owner_id = \(select auth\.uid\(\)\)::text/i);
assert.match(sql[9], /profile-avatars/i);

// The operator-facing preflight is intentionally SELECT-only and must never mutate production.
const preflight = read('supabase/preflight/phase2-4-production-readiness.sql');
const uncommented = preflight.replace(/--[^\\n]*/g, '');
const normalizedPreflight = uncommented.trim();
assert.match(normalizedPreflight, /^select\\b/i, 'Production preflight must start with a SELECT');
assert.ok((normalizedPreflight.match(/\\bselect\\b/gi) || []).length >= 10,
  'Expected the production inventory queries to remain in the preflight');
assert.doesNotMatch(normalizedPreflight, /\\b(insert|update|delete|alter|drop|truncate|grant|revoke|create|do)\\b/i,
  'Production preflight must not contain mutation/DDL statements');
assert.match(preflight, /hosted_migration_history/i);
assert.match(preflight, /auth\.mfa_factors/i);
assert.match(preflight, /auth_email_collisions/i);
assert.match(preflight, /profile-avatars/i);

// No test in this package is allowed to push, repair, or edit the hosted migration ledger.
const packageDoc = read('docs/PHASE24_PRODUCTION_ACTIVATION_PACKAGE.md');
assert.match(packageDoc, /Do not run `supabase db push`/);
assert.match(packageDoc, /does not authorize production changes/i);
console.log('Phase 25 activation dependency and read-only preflight contract checks passed.');
