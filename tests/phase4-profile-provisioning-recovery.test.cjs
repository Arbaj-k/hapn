'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const read = file => fs.readFileSync(path.join(__dirname,'..',file),'utf8');

const migration = read('supabase/migrations/20261130213827_phase4_college_verification_student_profiles.sql');
const connect = read('connect/index.html');

// Explicitly guard the production schema mismatch that triggered this recovery.
for (const fragment of [
  'add column if not exists phone text',
  'add column if not exists roll_number text',
  'add column if not exists college_email text',
  'add column if not exists college_email_verified boolean not null default false',
  'add column if not exists verified_campus_badge boolean not null default false',
  'add column if not exists campus_verified_at timestamptz',
  'add column if not exists verification_method text',
  'add column if not exists department text',
  'add column if not exists graduation_year integer',
  'add column if not exists bio text',
  'add column if not exists avatar_path text',
  "add column if not exists account_settings jsonb not null default '{}'::jsonb",
  "check (role in ('super_admin','college_admin','student'))",
  'on conflict (user_id) do nothing',
  'coalesce(u.is_anonymous,false) = false',
  'create or replace function public.handle_campus_member_signup()',
  'after insert on auth.users',
  'after update of email_confirmed_at on auth.users',
  'create policy "Students update own profile"',
  'delete from public.campus_members where user_id = old.user_id'
]) assert.ok(migration.includes(fragment), 'Missing Phase 4 migration contract: ' + fragment);

assert.ok(migration.includes('not exists (select 1 from public.profiles p where p.user_id = u.id)'));
assert.ok(migration.includes("i.status = 'pending' and i.expires_at > now()"));
assert.ok(migration.includes('A confirmed primary Hapn login email is not, by itself, college verification'));
assert.ok(connect.includes('We could not load your student profile right now'));
assert.ok(connect.includes("location.replace('/profile/?next='+encodeURIComponent(nextPath))"), 'Missing or incomplete student profiles must be routed to profile setup');
assert.ok(connect.includes("profile.role!=='student'||!profile.is_active"));
console.log('Phase 4 student profile provisioning recovery checks passed.');
