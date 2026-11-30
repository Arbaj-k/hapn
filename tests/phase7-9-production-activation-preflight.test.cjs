'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
const runbook = read('docs/PHASE7-9_PRODUCTION_ACTIVATION.md');
const sql = read('supabase/preflight/phase7-9-production-readiness.sql');

for (const migration of [
  '20261130250000_phase7_college_staff_and_clubs.sql',
  '20261130260000_phase7_staff_invitation_management.sql',
  '20261130270000_phase7_verified_student_club_join_requests.sql',
  '20261130280000_phase7_club_membership_rejections.sql',
  '20261130290000_phase8_event_registration.sql',
  '20261130300000_phase9_qr_attendance.sql'
]) assert.ok(runbook.includes(migration), 'Activation runbook must list ' + migration);

assert.match(runbook, /clubs_manage/);
assert.match(runbook, /RESEND_API_KEY/);
assert.match(runbook, /RESEND_FROM_EMAIL/);
assert.match(runbook, /do not.*selectively push|do not cherry-pick/i);
assert.match(runbook, /does not create a separate `club_join_requests` table/i);
assert.match(runbook, /zero verified factors|zero verified MFA/i);

const statements = sql
  .replace(/--[^\n]*/g, '')
  .split(';')
  .map((statement) => statement.trim())
  .filter(Boolean);
assert.ok(statements.length >= 10, 'Preflight must retain its full set of read-only checks');
for (const [index, statement] of statements.entries()) {
  assert.match(statement, /^select\b/i, 'Preflight statement ' + (index + 1) + ' must be SELECT-only');
  assert.doesNotMatch(statement, /\b(?:insert|update|delete|merge|truncate|alter|create|drop|grant|revoke|call|do|copy)\b/i,
    'Preflight statement ' + (index + 1) + ' must not mutate production');
}
assert.match(sql, /supabase_migrations\.schema_migrations/);
assert.match(sql, /auth\.mfa_factors/);
assert.match(sql, /phase9_pgcrypto/);
console.log('Phase 7–9 production activation preflight checks passed.');
