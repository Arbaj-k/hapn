'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const read = file => fs.readFileSync(path.join(__dirname, '..', file), 'utf8');
const migration = read('supabase/migrations/20261130230000_phase5_anonymous_chat_block_controls.sql');
const chat = read('js/anonymous-chat-v3.js');
const chatHome = read('chat/index.html');
const chatRoom = read('chat/room/index.html');

assert.match(migration, /create table if not exists public\.chat_user_blocks/);
assert.match(migration, /primary key \(blocker_id, blocked_id\)/);
assert.match(migration, /alter table public\.chat_user_blocks enable row level security/);
assert.match(migration, /blocker_id = \(select auth\.uid\(\)\)/);
assert.match(migration, /auth\.jwt\(\) ->> 'is_anonymous'/);
assert.match(migration, /select coalesce\(u\.is_anonymous, false\)/);
assert.match(migration, /Only another anonymous chat participant can be blocked/);
assert.match(migration, /pg_advisory_xact_lock\(784221\)/);
assert.match(migration, /update public\.chat_private_conversations[\s\S]*?set ended_at/);
assert.match(migration, /delete from public\.chat_match_queue[\s\S]*?where conversation_id = any\(v_conversation_ids\)/);
assert.match(migration, /b\.blocker_id = v_uid and b\.blocked_id = q\.user_id/);
assert.match(migration, /b\.blocker_id = q\.user_id and b\.blocked_id = v_uid/);
assert.match(migration, /where q\.user_id = v_uid and q\.status = 'waiting'[\s\S]*?for update/);
assert.doesNotMatch(migration, /delete from public\.chat_match_queue where user_id = v_uid;/);
assert.match(migration, /grant execute on function public\.chat_match_start\(text\) to authenticated/);

assert.match(chat, /const blockedUsers=new Set\(\)/);
assert.match(chat, /async function loadBlockedUsers\(\)/);
assert.match(chat, /async function addBlockControl|function addBlockControl/);
assert.match(chat, /from\('chat_user_blocks'\)/);
assert.match(chat, /blockedUsers\.has\(m\.sender_id\)/);
assert.match(chat, /blockedUsers\.has\(m\.user_id\)/);
assert.match(chat, /future random matches are prevented/);
assert.match(chat, /Your student account and profile are not linked to this anonymous chat identity/);
assert.match(chat, /signInAnonymously\(\)/);
assert.match(chatHome, /id="manageBlocks"/);
assert.match(chatRoom, /id="manageBlocks"/);
console.log('Phase 5 anonymous chat block controls and privacy checks passed.');
