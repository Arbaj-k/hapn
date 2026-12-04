const fs = require('node:fs');
const assert = require('node:assert/strict');

const html = fs.readFileSync('profile/index.html', 'utf8');
const js = fs.readFileSync('js/student-profile.js', 'utf8');
const css = fs.readFileSync('css/student-account.css', 'utf8');

assert.match(html, /id="profile-completion-progress"[^>]*max="100"/, 'Profile completion progress must be available to assistive technology');
assert.match(html, /id="profile-completion-value"/, 'Completion percentage must be visible');
assert.match(html, /id="profile-completion-message"[^>]*aria-live="polite"/, 'Completion guidance must announce updates');
assert.match(js, /function updateProfileCompletion\(\)/, 'Profile completion must be calculated by the profile controller');
assert.match(js, /\['full-name','department','bio'\]\.forEach\(id=>\$\(id\)\.addEventListener\('input',updateProfileCompletion\)\)/, 'Text fields must update completion while typing');
assert.match(js, /college-select'\)\.addEventListener\('change',\(\)=>\{updateProfileCompletion\(\);changeCollege\(\);\}\)/, 'College changes must update completion');
for (const key of ['profile?.avatar_path', 'profile?.college_id']) {
  assert.ok(js.includes(key), 'Completion must account for ' + key);
}
assert.match(js, /profile\.avatar_path=path;[\s\S]{0,140}updateProfileCompletion\(\)/, 'Completion must refresh after successful avatar upload');
assert.match(js, /Campus verification is managed separately/, 'Completion must not imply that profile completeness grants campus verification');
assert.match(css, /\.profile-completion progress/, 'Progress indicator must have compact styling');
console.log('Phase 9 profile completeness checks passed.');
