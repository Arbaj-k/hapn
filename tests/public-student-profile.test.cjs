'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const migration = fs.readFileSync('supabase/migrations/20261130213827_phase4_college_verification_student_profiles.sql','utf8');
const publicIdsMigration = fs.readFileSync('supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql','utf8');
const board = fs.readFileSync('connect/board/index.html','utf8');
const profilePage = fs.readFileSync('student/index.html','utf8');
const profileScript = fs.readFileSync('js/public-student-profile.js','utf8');
const header = fs.readFileSync('js/student-header.js','utf8');

assert.doesNotMatch(migration, /create or replace view public\\.public_profiles/, 'Core profile migration must not expose raw Auth UUIDs before the opaque public-ID migration');
const view = publicIdsMigration.slice(publicIdsMigration.indexOf('create or replace view public.public_profiles'),publicIdsMigration.indexOf('revoke all on public.public_profiles'));
for (const field of ['p.email','p.phone','p.roll_number','p.college_email','p.user_id']) {
  assert.ok(!view.includes(field), 'Public view leaks private/internal field '+field);
}
assert.match(view,/p\.public_id as id/);
assert.match(publicIdsMigration,/foreign key \(public_profile_id\) references public\.profiles\(public_id\)/);
assert.match(publicIdsMigration,/create trigger campus_posts_sync_public_profile_id/);
assert.match(publicIdsMigration,/create trigger profiles_sync_campus_post_public_identity/);
assert.match(publicIdsMigration,/returns table \([\s\S]*public_profile_id uuid,[\s\S]*public_avatar_path text/);
assert.match(board,/publicProfileId:r\.public_profile_id/);
assert.match(board,/\/student\/\?id=/);
assert.match(board,/profile-name-link/);
assert.match(board,/getPublicUrl\(r\.public_avatar_path\)/);
assert.match(profilePage,/data-name|id="name"/);
assert.match(profilePage,/public-student-profile\.js/);
assert.match(profileScript,/from\('public_profiles'\)/);
assert.match(profileScript,/select\('id,full_name,avatar_url,college_id,department,bio,verified_campus_badge'\)/);
assert.doesNotMatch(profileScript,/from\('profiles'\)|college_email|roll_number|phone|email/);
assert.match(profileScript,/getPublicUrl\(profile\.avatar_url\)/);
assert.match(header,/avatar_path/);
assert.match(header,/profile-avatars/);
assert.match(header,/public_id/);
assert.match(header,/View public profile/);
console.log('Public student profile privacy and Campus Board linking checks passed.');
