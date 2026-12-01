'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const read = file => fs.readFileSync(path.join(__dirname,'..',file),'utf8');

const migration = read('supabase/migrations/20261130190000_phase4_college_verification_student_profiles.sql');
const connect = read('connect/index.html');

// Explicitly guard the production schema mismatch that triggered this recovery.
assert.match(migration,/add column if not exists phone text/);
for (const column of [
  'roll_number','college_email','college_email_verified','verified_campus_badge',
  'campus_verified_at','verification_method','department','graduation_year',
  'bio','avatar_path','account_settings'
]) {
  assert.match(migration,new RegExp('add column if not exists ' + column + '\\b'));
}

assert.match(migration,/check \\(role in \\('super_admin','college_admin','student'\\)\\)/);
assert.match(migration,/add column if not exists college_email_verified boolean not null default false/);
assert.match(migration,/lower\\(coalesce\\(u\\.email,m\\.email\\)\\)[\\s\\S]*?lower\\(m\\.email\\), true, true/);
assert.match(migration,/on conflict \\(user_id\\) do nothing/);
assert.match(migration,/coalesce\\(u\\.is_anonymous,false\\) = false/);
assert.match(migration,/not exists \\(select 1 from public\\.profiles p where p\\.user_id = u\\.id\\)/);
assert.match(migration,/i\\.status = 'pending' and i\\.expires_at > now\\(\\)/);
assert.match(migration,/create or replace function public\\.handle_campus_member_signup/);
assert.match(migration,/after insert on auth\\.users/);
assert.match(migration,/after update of email_confirmed_at on auth\\.users/);
assert.match(migration,/A confirmed primary Hapn login email is not, by itself, college verification/);
assert.match(migration,/new\\.college_email_verified is distinct from old\\.college_email_verified/);
assert.match(migration,/delete from public\\.campus_members where user_id = old\\.user_id/);
assert.match(migration,/create policy "Students update own profile"/);
assert.match(connect,/if\\(profileError\\)[\\s\\S]*?We could not load your student profile right now/);
assert.match(connect,/if\\(!profile\\)[\\s\\S]*?student profile setup is still pending/);
assert.match(connect,/profile\\.role!=='student'\\|\\|!profile\\.is_active/);
console.log('Phase 4 student profile provisioning recovery checks passed.');
