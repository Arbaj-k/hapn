'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const read = file => fs.readFileSync(file, 'utf8');

const migration = read('supabase/migrations/20261207160000_anon_chat_guest_college_isolation.sql');
const chat = read('js/anonymous-chat-v3.js');
const home = read('chat/index.html');
const room = read('chat/room/index.html');
const legacy = read('chat.html');

assert.match(chat, /signInAnonymously\(\)/);
assert.match(chat, /get_active_anon_chat_colleges/);
assert.match(chat, /get_my_anon_chat_guest_session/);
assert.match(chat, /initialize_anon_chat_guest/);
assert.match(chat, /vgu/i);
assert.match(chat, /12 hours/);
assert.doesNotMatch(chat, /location\.replace\('\/login\/\?next='/);
assert.match(migration, /create table if not exists public\.anon_chat_guest_sessions/);
assert.match(migration, /expires_at timestamptz not null default .*12 hours/);
assert.match(migration, /auth\.jwt\(\).*is_anonymous/s);
assert.match(migration, /is_college_feature_enabled\('anonchat', p_college_id\)/);
assert.match(migration, /already bound to another college/);
assert.match(migration, /create or replace function public\.current_feature_college_id\(\)/);
assert.match(migration, /when coalesce\(\(\(select auth\.jwt\(\)/);
for (const table of ['chat_messages','chat_private_conversations','chat_private_messages','chat_match_queue','chat_community_posts','chat_community_comments']) {
  assert.match(migration, new RegExp('alter table public\\.' + table + ' add column if not exists college_id'));
  assert.match(migration, new RegExp("'" + table + "'"));
}
assert.match(migration, /chat_identity_college_id\(new\.user_a\) is distinct from new\.college_id/);
assert.match(migration, /chat_identity_college_id\(new\.user_b\) is distinct from new\.college_id/);
assert.match(migration, /q\.college_id=v_college/);
assert.match(migration, /public\.is_chat_moderator\(\)/);
assert.match(migration, /interval '12 hours'/);
assert.match(migration, /delete from public\.chat_match_queue where user_id=\(select auth\.uid\(\)\)/);
assert.match(migration, /do not cascade-delete chat evidence or Auth identities/i);
assert.ok(legacy.includes("location.replace('/chat/"), 'legacy chat route remains account-gated');
for (const page of [home, room]) {
  assert.match(page, /anonymous-chat-v3\.js\?v=30-guest-college-isolation/);
}
console.log('Anonymous Chat guest college isolation static checks passed.');
