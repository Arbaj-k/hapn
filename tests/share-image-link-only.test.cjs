'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const common = fs.readFileSync('js/common.js', 'utf8');
const board = fs.readFileSync('connect/board/index.html', 'utf8');
const events = fs.readFileSync('js/events.js', 'utf8');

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

const boardShare = board.slice(board.indexOf('async function shareCampusPost'), board.indexOf('\\nfunction Post(', board.indexOf('async function shareCampusPost')));
assert.ok(boardShare.includes("imageUrl ? 'Image link: ' + imageUrl : ''"));
assert.ok(boardShare.includes('navigator.share({ title, text, url })'));
assert.ok(!boardShare.includes('new File('));
assert.ok(!boardShare.includes('await fetch('));

assert.ok(events.includes('const eventHtml = picks.map((ev,index) => {'));
assert.ok(events.includes('return cardHtml(ev,index).replace'));
assert.ok(events.includes('class="featured-card event-card'));
assert.ok(!events.includes('featured-card event-card reveal'), 'Spotlight event slides must not retain the one-time reveal class');
assert.ok(events.includes('.range(offset, offset + pageSize - 1)'), 'Homepage events must load in pages so large event lists are not truncated');
assert.ok(events.includes('const slideItems=[shareA,...eventHtml]'), 'Every eligible event must get its own consecutive Spotlight slide');
assert.ok(events.includes('const count=allCards.length;'), 'Carousel count must match rendered cards');
assert.ok(events.includes('if(!card)return;'), 'Carousel navigation must tolerate a missing target card');
assert.ok(!events.includes('if((index+1)%3===0)'), 'Share N Care cards must not interrupt the event sequence');
console.log('Poster sharing and Campus Spotlight event rendering regression checks passed.');
