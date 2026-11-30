const assert = require('node:assert/strict');
const fs = require('node:fs');
const pages = ['index.html', 'events/index.html', 'events.html'];
for (const page of pages) {
  const html = fs.readFileSync(page, 'utf8');
  assert.match(html, /(?:^|\\/)js\\/events\\.js\\?v=20261201eventscompat1/, page + ' must load the schema-compatible events script');
}
console.log('All public event entry points load the current schema-compatible events script.');
