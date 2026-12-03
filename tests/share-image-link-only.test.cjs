'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const common = fs.readFileSync('js/common.js', 'utf8');
const board = fs.readFileSync('connect/board/index.html', 'utf8');

const eventShare = common.slice(
  common.indexOf("const button = event.target.closest('.share-button')"),
  common.indexOf('/* If a poster image fails to load')
);
assert.ok(eventShare.includes("const imageUrl = imageValue ? new URL(imageValue, location.href).href : ''"));
assert.ok(eventShare.includes('const file = new File([blob],'));
assert.ok(eventShare.includes('const shareData = { files: [file], title: title, text: text, url: url }'));
assert.ok(eventShare.includes('navigator.canShare(shareData)'));
assert.ok(eventShare.includes('await navigator.share(shareData)'));
assert.ok(eventShare.includes('await fetch(imageUrl'));
assert.ok(eventShare.includes('navigator.share({ title: title, text: text, url: url })'), 'Non-event shares must retain link sharing');

const boardShare = board.slice(board.indexOf('async function shareCampusPost'), board.indexOf('\nfunction Post(', board.indexOf('async function shareCampusPost')));
assert.ok(boardShare.includes("imageUrl ? 'Image link: ' + imageUrl : ''"));
assert.ok(boardShare.includes('navigator.share({ title, text, url })'));
assert.ok(!boardShare.includes('new File('));
assert.ok(!boardShare.includes('await fetch('));
console.log('Link-only image sharing regression checks passed.');
