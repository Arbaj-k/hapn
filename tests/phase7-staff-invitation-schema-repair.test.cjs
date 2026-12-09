const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const migrationPath = path.join(__dirname, '..', 'supabase', 'migrations', '20261209090000_repair_phase7_staff_invitation_schema.sql');
const sql = fs.readFileSync(migrationPath, 'utf8');

for (const table of ['college_staff', 'college_staff_invitations']) {
  assert.match(sql, new RegExp('create table if not exists public\\.' + table + '\\b'));
  assert.match(sql, new RegExp('alter table public\\.' + table + ' enable row level security'));
}
for (const rpc of [
  'issue_college_staff_invitation',
  'revoke_college_staff_invitation',
  'set_college_staff_status',
  'list_college_staff_management',
  'accept_college_staff_invitation',
  'current_college_staff_has_permission',
  'current_college_staff_has_permission_for_college',
  'current_college_staff_clubs_context',
]) {
  assert.match(sql, new RegExp('create or replace function public\\.' + rpc + '\\b'));
  assert.match(sql, new RegExp('grant execute on function public\\.' + rpc));
  assert.match(sql, new RegExp('revoke all on function public\\.' + rpc));
}
assert.match(sql, /public\.require_live_college_admin_aal2\(\)/);
assert.match(sql, /college_staff_one_active_college_per_user_idx/);
assert.match(sql, /auth\.sessions/);
assert.match(sql, /auth\.jwt\(\)->>'aal'\s*=\s*'aal2'/);\nassert.match(sql, /auth\.sessions/);
assert.match(sql, /token_hash text not null unique/);
assert.match(sql, /where status='pending'/);
assert.doesNotMatch(sql, /drop table|truncate |delete from public\./i);
assert.doesNotMatch(sql, /alter table public\.(clubs|club_memberships)/i);
console.log('Phase 7 staff invitation schema repair static checks passed.');
