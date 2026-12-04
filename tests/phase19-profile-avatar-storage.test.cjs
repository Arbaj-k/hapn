'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');

const migration = fs.readFileSync('supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql','utf8');
const hardened = fs.readFileSync('supabase/migrations/20261204223000_phase7_profile_avatar_storage_policy_hardening.sql','utf8');
const profile = fs.readFileSync('js/student-profile.js','utf8');

assert.match(migration,/insert into storage\.buckets/i);
assert.match(migration,/'profile-avatars'[\s\S]*true[\s\S]*2097152/i);
assert.match(migration,/array\['image\/jpeg','image\/png','image\/webp'\]/i);
assert.match(migration,/for insert\s+to authenticated[\s\S]*auth\.uid\(\)/i);
assert.match(migration,/for update\s+to authenticated[\s\S]*owner_id = \(select auth\.uid\(\)\)::text[\s\S]*with check/i);
assert.match(migration,/for delete\s+to authenticated[\s\S]*owner_id = \(select auth\.uid\(\)\)::text/i);
assert.equal((migration.match(/p\.role = 'student'/g)||[]).length,4,'All avatar write policy clauses must require student role');
assert.equal((migration.match(/p\.is_active = true/g)||[]).length,4,'All avatar write policy clauses must require active profiles');
assert.match(migration,/storage\.filename\(name\) ~\* '\^\[0-9a-f\]/i);

assert.match(hardened,/for insert to authenticated[\s\S]*storage\.foldername\(name\)[\s\S]*storage\.filename\(name\)/i);
assert.match(hardened,/for update to authenticated[\s\S]*owner_id = \(select auth\.uid\(\)\)::text[\s\S]*with check/i);
assert.match(hardened,/for delete to authenticated[\s\S]*owner_id = \(select auth\.uid\(\)\)::text/i);
assert.equal((hardened.match(/p\.role = 'student'/g)||[]).length,4,'Upload, update USING, update WITH CHECK, and delete must require student role');
assert.equal((hardened.match(/p\.is_active is true/g)||[]).length,4,'Upload, update USING, update WITH CHECK, and delete must require active profiles');
assert.match(profile,/from\('profile-avatars'\)\.upload\(path,file/);
assert.match(profile,/file\.size>2\*1024\*1024/);
assert.match(profile,/image\/jpeg','image\/png','image\/webp/);
assert.match(profile,/crypto\.randomUUID\(\)/);
assert.match(profile,/upsert:false/);
assert.match(profile,/from\('profile-avatars'\)\.remove\(\[previous\]\)/);
assert.match(profile,/getPublicUrl\(path\)/);
console.log('Phase 19 avatar Storage migration and upload contract checks passed.');

assert.match(profile,/input\.disabled=true/,'Avatar input must be disabled while an upload is in progress');
assert.match(profile,/profile\.avatar_path=path/,'Successful avatar writes must update local profile state');
assert.match(profile,/\$\('avatar-preview'\)\.src=avatarUrl\(path\)/,'Successful avatar writes must update the visible preview');
assert.match(profile,/if\(uploadedPath\)[\s\S]*remove\(\[uploadedPath\]\)/,'Failed profile-path updates must clean up the uploaded object');
assert.doesNotMatch(profile,/await refreshProfile\(\);notice\('Profile photo updated\.'/,'A successful upload must not depend on a second profile read');
assert.match(profile,/window\.crypto\?\.randomUUID/,'Avatar paths must use secure UUID generation');
