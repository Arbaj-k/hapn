'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs');

const auth=fs.readFileSync('js/student-auth.js','utf8');
const profile=fs.readFileSync('js/student-profile.js','utf8');
const connect=fs.readFileSync('connect/index.html','utf8');
const board=fs.readFileSync('connect/board/index.html','utf8');
const migration=fs.readFileSync('supabase/migrations/20261130190000_phase4_college_verification_student_profiles.sql','utf8');

assert.match(auth,/sb\.auth\.signUp\(\{email,password,options:\{data:\{full_name:name\}/);
assert.match(auth,/Your Hapn account is created\. Check your email and confirm it/);
assert.match(profile,/PROFILE_PROVISIONING_PENDING/);
assert.match(profile,/legacyProfileSchema\s*\?\s*\{\s*full_name:fullName\s*\}/);
assert.match(profile,/Photo uploads are temporarily unavailable until the Hapn profile database update is activated/);
assert.match(connect,/profile\.role!=='student'\|\|!profile\.is_active/);
assert.match(connect,/!profile\.college_email_verified\|\|!profile\.college_id/);
assert.match(connect,/ensure_campus_member/);
assert.match(board,/DB\.rpc\('ensure_campus_member'\)/);
assert.match(migration,/Normal Hapn accounts may use any confirmed email/);
assert.match(migration,/if \(coalesce\(new\.is_anonymous,false\) or new\.email is null\) then/);
assert.match(migration,/insert into public\.profiles \(user_id,email,full_name,role,is_active\)/);
assert.match(migration,/on conflict \(user_id\) do nothing/);
assert.match(migration,/College verification is a separate step/);
console.log('Phase 21 auth-to-campus integration source assertions passed.');
