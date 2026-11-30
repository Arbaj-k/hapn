const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const migrationPath = path.join(__dirname, '..', 'supabase', 'migrations', '20261201000100_campus_post_identity_forward_hardening.sql');
const sql = fs.readFileSync(migrationPath, 'utf8');

assert.match(sql, /create or replace function public\.prevent_campus_post_identity_change\(\)/i);
assert.match(sql, /set search_path = ''/i);
assert.match(sql, /new\.user_id is distinct from old\.user_id/i);
assert.match(sql, /new\.college_id is distinct from old\.college_id/i);
assert.match(sql, /raise exception 'Campus post author cannot be changed' using errcode = '42501'/i);
assert.match(sql, /raise exception 'Campus post college cannot be changed' using errcode = '42501'/i);
assert.match(sql, /drop trigger if exists campus_posts_identity_immutable on public\.campus_posts/i);
assert.match(sql, /before update of user_id, college_id on public\.campus_posts/i);
assert.doesNotMatch(sql, /\b(delete from|truncate|drop table|alter table .* drop column)\b/i);

console.log('Campus post identity forward-hardening checks passed.');
