'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const html = fs.readFileSync(path.join(root, 'profile/index.html'), 'utf8');
const js = fs.readFileSync(path.join(root, 'js/profile-activities.js'), 'utf8');
const css = fs.readFileSync(path.join(root, 'css/profile-activities.css'), 'utf8');

assert.match(html, /id="profile-registrations"/);
assert.match(html, /id="profile-campus-posts"/);
assert.match(html, /id="profile-registrations-list"/);
assert.match(html, /id="profile-campus-posts-list"/);
assert.match(html, /\/js\/profile-activities\.js/);
assert.match(html, /\/css\/profile-activities\.css/);

assert.match(js, /rpc\('my_event_registrations'\)/);
assert.match(js, /from\('campus_posts'\)/);
assert.match(js, /\.eq\('user_id', user\.id\)/);
assert.match(js, /\.update\(\{ body \}\)/);
assert.match(js, /\.delete\(\)/);
assert.match(js, /\.select\('id'\)/);
assert.match(js, /window\.confirm\(/);
assert.match(js, /Registrations are temporarily unavailable/);
assert.match(js, /Your Campus Board posts could not be loaded/);
assert.match(css, /@media\(max-width:640px\)/);

console.log('Profile activity integration contract checks passed.');
