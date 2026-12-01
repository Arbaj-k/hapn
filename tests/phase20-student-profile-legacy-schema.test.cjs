'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');

const source = fs.readFileSync('js/student-profile.js','utf8');
const connect = fs.readFileSync('connect/index.html','utf8');

assert.match(source,/select\('user_id,email,full_name,role,is_active,college_id'\)/);
assert.match(source,/PROFILE_PROVISIONING_PENDING/);
assert.match(source,/optional\.error\.code==='42703'/);
assert.match(source,/legacyProfileSchema\?\{full_name:fullName\}/);
assert.match(source,/Other profile fields will unlock after the Hapn profile database update/);
assert.match(source,/Photo uploads are temporarily unavailable until the Hapn profile database update is activated/);
assert.match(source,/if\(legacyProfileSchema\)\{notice\(/);
assert.match(source,/college-select','college-email','manual-email','send-verification','manual-submit/);
assert.match(connect,/student profile setup is still pending/);
console.log('Phase 20 legacy schema compatibility regression checks passed.');
