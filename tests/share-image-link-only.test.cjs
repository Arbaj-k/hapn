'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const common = fs.readFileSync('js/common.js', 'utf8');
const board = fs.readFileSync('connect/board/index.html', 'utf8');

const eventShare = common.slice(
  common.indexOf('/* Share event details and the original poster URL'),
  common.indexOf('/* If a poster image fails to load')
);
assert.ok(eventShare.includes("imageUrl ? 'Poster image: ' + imageUrl : ''"));
assert.ok(eventShare.includes('navigator.share({ title: title, text: text, url: url })'));
assert.ok(eventShare.includes('navigator.clipboard.writeText(text)'));
assert.ok(!eventShare.includes('new File('), 'Event sharing must not construct image files');
assert.ok(!eventShare.includes('navigator.canShare'), 'Event sharing must not attach files');
assert.ok(!eventShare.includes('await fetch('), 'Event sharing must not download poster files');

const boardShare = board.slice(board.indexOf('async function shareCampusPost'), board.indexOf('\nfunction Post(', board.indexOf('async function shareCampusPost')));
assert.ok(boardShare.includes("imageUrl ? 'Image link: ' + imageUrl : ''"));
assert.ok(boardShare.includes('navigator.share({ title, text, url })'));
assert.ok(!boardShare.includes('new File('));
assert.ok(!boardShare.includes('await fetch('));
console.log('Link-only image sharing regression checks passed.');
