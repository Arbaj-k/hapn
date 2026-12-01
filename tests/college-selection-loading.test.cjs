const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const selector = fs.readFileSync('js/college-selection.js', 'utf8');
assert.doesNotThrow(() => new vm.Script(selector), 'college selector must remain valid JavaScript');
for (const method of ['ready', 'get:', 'getName:', 'getColleges:', 'set:', 'change:', 'reload:']) {
  assert.ok(selector.includes(method), 'public selector API must retain ' + method);
}
assert.match(selector, /from\('colleges'\)\.select\('id,name'\)\.eq\('is_active',true\)/,
  'selector must only expose active colleges');
assert.match(selector, /Promise\.race\(\[request,timeout\]\)/,
  'college-list requests must have a bounded timeout');
assert.match(selector, /college-retry-load/,
  'failed requests must expose an explicit retry control');
assert.match(selector, /addEventListener\('online'/,
  'selector must retry when network connectivity returns');
assert.match(selector, /window\.sbPublic/,
  'public college discovery must use the anonymous public client');

for (const page of ['index.html', 'events/index.html']) {
  const html = fs.readFileSync(page, 'utf8');
  assert.match(html, /college-selection\.js\?v=20261201loadingfix1/,
    page + ' must load the latest selector asset');
  assert.match(html, /data-college-selector/,
    page + ' must contain the shared college selector');
}
for (const page of ['js/events.js', 'js/fest-carousel.js']) {
  const source = fs.readFileSync(page, 'utf8');
  assert.match(source, /HapnCollegeSelection/,
    page + ' must use the shared college selection API');
}
console.log('College selector regression checks passed.');
