const fs = require('node:fs');
const assert = require('node:assert/strict');

const html = fs.readFileSync('chat/index.html', 'utf8');
const headerMatch = html.match(/<header class="header">[\s\S]*?<\/header>/);
assert.ok(headerMatch, 'Anonchat must retain the established shared header');

const header = headerMatch[0];
assert.ok(header.includes('class="brand" href="/"'), 'Hapn logo must link to the homepage');
assert.ok(header.includes('<img src="/assets/images/logo.svg"'), 'Header must show the Hapn logo');
assert.ok(header.includes('aria-label="Preview navigation"'), 'Header navigation must be accessible');
for (const href of ['/', '/events/', '/fests/', '/chat/', '/send-message/']) {
  assert.ok(header.includes('href="' + href + '"'), 'Missing expected header link: ' + href);
}
const navText = header.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
for (const unwanted of ['Explore', 'Anonchat', 'HapnX']) {
  assert.ok(!navText.includes(unwanted), 'Unexpected legacy nav label: ' + unwanted);
}

assert.ok(html.includes('class="hero-brand-home" href="/"'), 'Hero Hapn icon must remain a homepage link');
assert.ok(html.includes('anonymous-chat-v3.js'), 'Current anonymous chat runtime must remain connected');
for (const control of ['campus', 'group', 'help', 'manageBlocks', 'safetyInfo']) {
  assert.ok(html.includes(control), 'Existing chat feature/control missing: ' + control);
}

console.log('Anonchat header and legacy UI regression checks passed.');
