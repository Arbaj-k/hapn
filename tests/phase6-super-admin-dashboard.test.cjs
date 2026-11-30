'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const html = fs.readFileSync(path.join(root, 'admin/super-admin.html'), 'utf8');
const js = fs.readFileSync(path.join(root, 'js/super-admin.js'), 'utf8');
const api = fs.readFileSync(path.join(root, 'supabase/functions/super-admin-api/index.ts'), 'utf8');
const migration = fs.readFileSync(path.join(root, 'supabase/migrations/20261130240000_phase6_super_admin_controls.sql'), 'utf8');

assert.match(html, /name="robots" content="noindex,nofollow"/i);
for (const view of ['audit', 'security', 'system']) {
  assert.match(html, new RegExp('id="view-' + view + '"'));
  assert.match(html, new RegExp('data-view="' + view + '"'));
}
assert.match(html, /Failed-login and suspicious-login metrics are not shown until a verified Auth log source is connected/);
assert.match(html, /id="reassign-dialog"/);
assert.match(html, /id="reassign-college"/);
assert.doesNotMatch(js, /prompt\('Enter the exact new college name/);
assert.match(js, /reassign-form/);
assert.match(js, /assurance\.currentLevel!=='aal2'/);
assert.match(js, /async function loadAudit\(\)/);
assert.match(js, /from\('admin_audit_log'\)/);
assert.match(js, /select\('id,actor_user_id,action,target_table,target_id,before_data,after_data,created_at'\)/);
assert.match(js, /async function loadSecurity\(\)/);
assert.match(js, /async function loadSystemHealth\(\)/);
assert.match(html, /id="maintenance-form"/);
assert.match(js, /get_platform_maintenance_mode/);
assert.match(js, /set_platform_maintenance_mode/);
assert.match(migration, /require_live_super_admin_aal2/);
assert.match(migration, /capture_phase6_admin_audit/);
assert.match(migration, /admin_audit_log/);
assert.match(js, /callApi\(\{action:'health_check'\}\)/);
assert.match(api, /is_live_auth_session/);
assert.match(api, /claimsData\?\.claims\?\.aal !== "aal2"/);
assert.match(api, /body\.action === "health_check"/);
assert.match(api, /from\("colleges"\)\.select\("id", \{ head: true, count: "exact" \}\)/);
console.log('Phase 6 dashboard audit, MFA gating, truthful telemetry and protected health-check checks passed.');
