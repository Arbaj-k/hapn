'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const migration = fs.readFileSync(path.join(root, 'supabase/migrations/20261130250000_phase7_college_staff_and_clubs.sql'), 'utf8');
const adminHtml = fs.readFileSync(path.join(root, 'admin/dashboard.html'), 'utf8');
const clubsHtml = fs.readFileSync(path.join(root, 'admin/clubs.html'), 'utf8');
const clubsJs = fs.readFileSync(path.join(root, 'js/admin-clubs.js'), 'utf8');
const plan = fs.readFileSync(path.join(root, 'docs/PHASE7_IMPLEMENTATION_PLAN.md'), 'utf8');

for (const table of ['college_staff','college_staff_invitations','clubs','club_memberships']) {
  assert.match(migration, new RegExp('create table if not exists public\\.' + table + '\\b'));
  assert.match(migration, new RegExp('alter table public\\.' + table + ' enable row level security'));
}
assert.match(migration, /permissions <@ array\['clubs_manage'\]::text\[\]/);
assert.match(migration, /current_college_staff_has_permission/);
assert.match(migration, /current_user_is_college_admin_for_college/);
assert.match(migration, /require_live_college_admin_aal2/);
assert.match(migration, /status = 'approved'/);
assert.match(migration, /user_id = \(select auth\.uid\(\)\)/);
assert.match(migration, /unique \(college_id, slug\)/);
assert.match(migration, /unique \(club_id, user_id\)/);
assert.match(migration, /admin_audit_log/);
assert.match(migration, /audit_phase7_club_membership_change/);
assert.match(migration, /club_memberships_phase7_audit/);
assert.match(migration, /guard_phase7_club_identity/);
assert.match(migration, /c\.college_id = public\.current_college_id\(\)/);
const runtime = fs.readFileSync(path.join(root, 'tests/phase7-college-staff-clubs-postgres-runtime.sql'), 'utf8');
assert.match(runtime, /cross-college club insert accepted/);
assert.match(runtime, /cross-college membership request accepted/);
assert.match(runtime, /anonymous approved-only discovery/);
assert.match(runtime, /membership update audit missing/);
assert.match(runtime, /student could self-approve or self-promote membership/);
assert.match(runtime, /ordinary student could manage a college club/);
assert.doesNotMatch(migration, /grant .* on public\.(college_staff|college_staff_invitations) to anon/);
assert.match(plan, /No production database writes\/migrations/);
console.log('Phase 7 staff and Clubs schema security smoke checks passed.');
