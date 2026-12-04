'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const html = fs.readFileSync(path.join(root, 'profile/index.html'), 'utf8');
const js = fs.readFileSync(path.join(root, 'js/profile-activities.js'), 'utf8');
const css = fs.readFileSync(path.join(root, 'css/profile-activities.css'), 'utf8');

assert.equal((html.match(/id="profile-registrations"/g) || []).length, 1, 'Profile registration section ID must be unique');
assert.equal((html.match(/id="profile-activity-panel"/g) || []).length, 0, 'Legacy duplicate activity section must be removed');
assert.match(html, /id="profile-campus-posts"/);
assert.match(html, /id="profile-registrations-list"/);
assert.match(html, /id="profile-campus-posts-list"/);
assert.match(html, /\/js\/profile-activities\.js/);
assert.match(html, /\/css\/profile-activities\.css/);

assert.match(js, /rpc\('my_event_registrations'\)/);
assert.match(js, /from\('campus_posts'\)/);
assert.match(js, /\.select\('id,post_type,body,created_at,status,image_url'\)/, 'Profile activity must select only fields rendered by the profile UI');
assert.doesNotMatch(js, /\.select\('\*'\)/, 'Profile activity must not fetch unneeded campus post columns');
assert.match(js, /\.eq\('user_id', user\.id\)/);
assert.match(js, /\.update\(\{ body \}\)/);
assert.match(js, /\.delete\(\)/);
assert.match(js, /\.select\('id'\)/);
assert.match(js, /window\.confirm\(/);
assert.match(js, /Registrations are temporarily unavailable/);
assert.match(js, /Your Campus Board posts could not be loaded/);
assert.match(css, /@media\(max-width:640px\)/);

assert.match(js, /textContent = String\(text\)/, 'User content must be rendered as text, not HTML');
assert.match(js, /url\.protocol === 'https:' \|\| url\.protocol === 'http:'/,
  'Post image URLs must be restricted to HTTP(S)');
assert.match(js, /image\.loading = 'lazy'/, 'Post images must lazy-load');
assert.doesNotMatch(js, /innerHTML\s*=/, 'Profile activity must not inject user-generated HTML');
assert.match(js, /\.limit\(30\)/, 'Profile activity query must have a bounded result count');
assert.match(js, /\.order\('created_at', \{ ascending: false \}\)/,
  'Campus Board posts must be ordered newest first');

console.log('Profile activity integration contract checks passed.');
