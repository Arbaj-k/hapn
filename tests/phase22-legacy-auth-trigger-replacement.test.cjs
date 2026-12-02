'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs');

const migration=fs.readFileSync('supabase/migrations/20261130213827_phase4_college_verification_student_profiles.sql','utf8');
const auth=fs.readFileSync('js/student-auth.js','utf8');
const signup=fs.readFileSync('signup/index.html','utf8');
const legacyFnStart=migration.indexOf('create or replace function public.handle_campus_member_signup()');
const legacyFnEnd=migration.indexOf('$function$;',legacyFnStart);
assert.ok(legacyFnStart>=0&&legacyFnEnd>legacyFnStart,'Phase 4 signup trigger function exists');
const replacement=migration.slice(legacyFnStart,legacyFnEnd);

assert.match(replacement,/coalesce\(new\.is_anonymous,false\) or new\.email is null/);
assert.match(replacement,/insert into public\.profiles \(user_id,email,full_name,role,is_active\)/);
assert.match(replacement,/on conflict \(user_id\) do nothing/);
assert.match(replacement,/A confirmed primary Hapn login email is not, by itself, college verification/);
assert.doesNotMatch(replacement,/college_email_domains/,'Signup trigger must not gate ordinary Hapn account creation on college email domain');
assert.doesNotMatch(replacement,/insert into public\.campus_members/,'Unverified signup must not create Campus Board membership');
assert.match(migration,/drop trigger if exists on_auth_user_created_campus_member on auth\.users/);
assert.match(migration,/create trigger on_auth_user_created_campus_member\s+after insert on auth\.users/);
assert.match(migration,/create trigger on_auth_user_email_confirmed_campus_member\s+after update of email_confirmed_at on auth\.users/);
assert.match(migration,/and not exists \(\s*select 1 from public\.admin_invitations i/);
assert.match(auth,/sb\.auth\.signUp\(\{email,password,options:\{data:\{full_name:name\}/);
assert.match(auth,/emailRedirectTo:location\.origin\+'\/auth\/callback\//);
assert.match(signup,/<label for="email">Personal email<\/label>/);
console.log('Phase 22 legacy Auth trigger replacement assertions passed.');
