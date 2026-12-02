'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');

const migration = fs.readFileSync('supabase/migrations/20261202170000_phase4_opaque_profile_avatar_paths.sql','utf8');
const core = fs.readFileSync('supabase/migrations/20261130213827_phase4_college_verification_student_profiles.sql','utf8');
const phase19 = fs.readFileSync('supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql','utf8');
const uploader = fs.readFileSync('js/student-profile.js','utf8');
const publicProfile = fs.readFileSync('js/public-student-profile.js','utf8');
const header = fs.readFileSync('js/student-header.js','utf8');
const board = fs.readFileSync('connect/board/index.html','utf8');

assert.match(migration,/^--[\s\S]*?begin;/);
assert.match(migration,/commit;\s*$/i);
assert.match(migration,/position\('\/' in name\) = 0/i,'new avatar objects must be stored at the bucket root');
assert.equal((migration.match(/owner_id = \(select auth\.uid\(\)\)::text/gi)||[]).length,5,'insert, update USING/WITH CHECK, and delete must enforce owner_id');
assert.match(migration,/create policy "Students upload own profile avatars"[\s\S]*?with check \([\s\S]*?owner_id = \(select auth\.uid\(\)\)::text[\s\S]*?position\('\/' in name\) = 0/i,'insert policy must bind owner and require a root-level object name');
assert.match(migration,/create policy "Students update own profile avatars"[\s\S]*?using \([\s\S]*?owner_id = \(select auth\.uid\(\)\)::text[\s\S]*?with check \([\s\S]*?owner_id = \(select auth\.uid\(\)\)::text[\s\S]*?position\('\/' in name\) = 0/i,'update must preserve ownership and root-level opaque names');
assert.match(migration,/create policy "Students delete own profile avatars"[\s\S]*?using \([\s\S]*?owner_id = \(select auth\.uid\(\)\)::text/i,'delete policy must be owner-scoped');
assert.match(phase19,/create policy "Public can view profile avatars"[\s\S]*?for select to anon,authenticated[\s\S]*?bucket_id='profile-avatars'/i,'public avatar reads must remain explicitly scoped to the avatar bucket');
assert.match(migration,/p\.role = 'student'[\s\S]*?p\.is_active = true/i,'only active students may write avatars');
assert.match(migration,/new\.public_id is distinct from old\.public_id/i,'the opaque public profile ID must remain protected from student edits');
assert.match(migration,/where p\.is_active = true and p\.role = 'student'/i,'public profile view must exclude inactive and non-student profiles');
assert.match(migration,/create or replace view public\.public_profiles[\s\S]*?case[\s\S]*?then p\.avatar_path[\s\S]*?else null/i,'legacy Auth-UUID paths must be hidden from public profiles');
assert.match(migration,/set public_avatar_path = case[\s\S]*?else null/i,'legacy Auth-UUID paths must be hidden from public board posts');
assert.match(migration,/create or replace function public\.sync_student_avatar_to_campus_posts[\s\S]*?else null/i,'future profile changes must preserve public-path filtering');
assert.match(migration,/create or replace function public\.sync_campus_post_public_profile_id[\s\S]*?else null/i,'new Campus Board posts must not copy legacy Auth UUID avatar paths');
assert.match(core,/profiles_avatar_path_owner/);
assert.match(phase19,/Students upload own profile avatars/);
assert.match(uploader,/const path=crypto\.randomUUID\(\)\+'\.'\+ext/);
assert.doesNotMatch(uploader,/const path=user\.id\s*\+/);
assert.match(publicProfile,/getPublicUrl\(profile\.avatar_url\)/);
assert.match(header,/getPublicUrl\(profile\.avatar_path\)/);
assert.match(board,/getPublicUrl\(r\.public_avatar_path\)/);

console.log('Opaque avatar path regression checks passed (new root paths, owner-scoped writes, and legacy public-path suppression).');
