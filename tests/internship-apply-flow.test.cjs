'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const read = (name) => fs.readFileSync(path.join(root, name), 'utf8');

test('Internship is a supported event category across public and admin forms', () => {
  assert.match(read('submit-event/index.html'), /name="category" value="Internship"/);
  assert.match(read('admin/add-event.html'), /name="event-category" value="Internship"/);
  assert.match(read('js/common.js'), /'Career', 'Internship', 'Other'/);
});

test('Internship submission requires an application URL and labels it correctly', () => {
  const html = read('submit-event/index.html');
  const script = read('js/submit-event.js');
  assert.match(html, /id="application-link-label"/);
  assert.match(script, /Application Deadline/);
  assert.match(script, /Application Link/);
  assert.match(script, /Please add the application link for this internship/);
});

test('Internship events use Apply Now on cards and detail pages', () => {
  const events = read('js/events.js');
  assert.match(events, /const button = isInternship\(ev\)/);
  assert.match(events, /const cta = isInternship\(ev\)/);
  assert.match(events, />Apply Now<\/a>/);
  assert.match(events, /Apply by/);
});

test('Admin prevents internal registration for internships and requires application link', () => {
  const admin = read('js/admin.js');
  assert.match(admin, /internalOption\.disabled = internship/);
  assert.match(admin, /Add an application link for this internship before publishing/);
});
