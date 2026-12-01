'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');

const migration = fs.readFileSync(
  'supabase/migrations/20261202000200_enforce_anon_least_privilege_defaults.sql',
  'utf8'
);

assert.match(migration, /revoke all privileges on table[\s\S]*public\.events[\s\S]*public\.fests[\s\S]*from anon/i);
assert.match(migration, /grant select on table[\s\S]*public\.chat_rooms[\s\S]*public\.college_email_domains[\s\S]*public\.colleges[\s\S]*public\.events[\s\S]*public\.fests[\s\S]*to anon/i);
assert.match(migration, /grant insert on table public\.event_submissions to anon/i);
assert.doesNotMatch(migration, /grant (?:all|insert|update|delete) on table[\s\S]*public\.(?:event_archive|event_submissions)[\s\S]*to anon/i);
assert.match(migration, /alter default privileges for role postgres in schema public[\s\S]*revoke all on tables from anon/i);
assert.match(migration, /alter default privileges for role postgres in schema public[\s\S]*revoke all on sequences from anon/i);
assert.match(migration, /alter default privileges for role postgres in schema public[\s\S]*revoke execute on functions from public, anon, authenticated/i);
assert.doesNotMatch(migration, /alter default privileges for role supabase_admin/i);

console.log('Anonymous least-privilege migration checks passed.');
