'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');

const pwa = fs.readFileSync('js/pwa.js', 'utf8');
const worker = fs.readFileSync('sw.js', 'utf8');
const legacyChat = fs.readFileSync('chat.html', 'utf8');
const canonicalChat = fs.readFileSync('chat/index.html', 'utf8');
const roomChat = fs.readFileSync('chat/room/index.html', 'utf8');
const chatClient = fs.readFileSync('js/anonymous-chat-v3.js', 'utf8');

assert.match(pwa, /waitingWorker\.addEventListener\('statechange'/);
assert.match(pwa, /waitingWorker\.state === 'activated'/);
assert.match(pwa, /waitingWorker\.state === 'redundant'/);
assert.match(pwa, /textContent = 'Retry update'/);
assert.match(pwa, /controllerchange/);
assert.match(worker, /HAPN_SKIP_WAITING/);

assert.match(legacyChat, /location\.replace\('\/chat\//);
assert.doesNotMatch(legacyChat, /anonymous-chat-v3\.js/);
for (const page of [canonicalChat, roomChat]) {
  assert.match(page, /\/js\/supabase\.js/);
  assert.match(page, /anonymous-chat-v3\.js\?v=29-college-feature-gate/);
  assert.ok(page.indexOf('/js/supabase.js') < page.indexOf('anonymous-chat-v3.js'));
}
assert.doesNotMatch(chatClient, /legacyChatClient|is_anonymous/);
assert.match(chatClient, /Anonymous Auth sessions have no trusted college membership mapping/);
assert.ok(chatClient.includes("location.replace('/login/?next='"));

console.log('Chat route, college-linked auth and PWA update lifecycle checks passed.');
