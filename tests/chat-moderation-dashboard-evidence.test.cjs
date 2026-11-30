'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..');
for (const file of ['admin/chat-moderation/index.html', 'admin/chat-moderation.html']) {
  const html = fs.readFileSync(path.join(root, file), 'utf8');
  assert.match(html, /name="robots" content="noindex,nofollow"/i);
  assert.match(html, /http-equiv="refresh" content="0;url=\/admin\/inbox\.html"/i);
  assert.match(html, /location\.replace\('\/admin\/inbox\.html'\)/);
  assert.match(html, /href="\/admin\/inbox\.html"/);
}

const inboxHtml = fs.readFileSync(path.join(root, 'admin/inbox.html'), 'utf8');
const inboxJs = fs.readFileSync(path.join(root, 'admin/inbox.js'), 'utf8');

// Chat reports are intentionally moderated through the shared, college-scoped inbox.
assert.match(inboxHtml, /option value="chat_report"/);
assert.match(inboxHtml, /option value="private_chat_report"/);
assert.match(inboxJs, /from\('hapn_inbox'\)/);
assert.match(inboxJs, /if\(profile\.role==='college_admin'\)q=q\.eq\('college_id',profile\.college_id\)/);
assert.match(inboxJs, /getAuthenticatorAssuranceLevel\(\)/);
assert.match(inboxJs, /currentLevel!=='aal2'/);
assert.match(inboxJs, /const isChat=r\.source_type==='chat_report'\|\|r\.source_type==='private_chat_report'/);
assert.match(inboxJs, /Only the message explicitly reported by a user is shown here\. The rest of the private conversation is not accessible to moderators\./);
assert.match(inboxJs, /r\.message\)/);
assert.doesNotMatch(inboxJs, /from\('chat_messages'\)|from\('private_chat_messages'\)/);

console.log('Central inbox chat moderation routing, privacy and MFA checks passed.');
