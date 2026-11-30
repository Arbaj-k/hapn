'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const migration = fs.readFileSync(
  path.join(__dirname, '..', 'supabase/migrations/20261130170000_restore_chat_moderation_security.sql'),
  'utf8'
);

assert.match(migration, /create or replace function public\.is_chat_moderator\(\)/i);
assert.match(migration, /public\.is_real_campus_user\(\)/i);
assert.match(migration, /p\.role = 'super_admin'[\s\S]*?p\.is_active = true/i);
assert.doesNotMatch(migration, /from public\.admins|a\.role = 'admin'|public\.is_admin\(\)/i,
  'Legacy admins-table membership must not grant global chat moderation');
assert.match(migration, /revoke all on function public\.is_chat_moderator\(\) from public, anon/i);
assert.match(migration, /grant execute on function public\.is_chat_moderator\(\) to authenticated/i);
// Moderation is performed from the college-scoped Hapn Inbox snapshot.
// Raw chat histories and report tables must not be exposed to global moderators.
for (const policy of [
  '"Chat moderators review reports"',
  '"Chat moderators update reports"',
  '"Chat moderators read messages"',
  '"Chat moderators update messages"',
  '"Reporters and chat moderators read private reports"',
  '"Chat moderators update private reports"',
  '"Private participants and chat moderators read conversations"',
  '"Private participants and chat moderators read messages"'
]) assert.match(migration, new RegExp('drop policy if exists ' + policy.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i'),
  'legacy/global policy must be removed: ' + policy);
assert.match(migration, /create policy chat_private_participant_read[\\s\\S]*?using \\(\\(select auth\\.uid\\(\\)\\) = user_a or \\(select auth\\.uid\\(\\)\\) = user_b\\)/i,
  'private conversations must remain participant-only');
assert.match(migration, /create policy chat_private_messages_participant_read[\\s\\S]*?deleted_at is null[\\s\\S]*?auth\\.uid\\(\\)[\\s\\S]*?user_a[\\s\\S\\S]*?user_b/i,
  'private message history must remain participant-only');
assert.doesNotMatch(migration, /create policy[^;]+on public\\.(?:chat_messages|chat_reports|chat_private_conversations|chat_private_messages|chat_private_reports)[^;]+is_chat_moderator/i,
  'global moderator must not receive raw chat-history/report table access');
assert.match(migration, /create policy "Chat moderators read moderation audit"[\\s\\S]*?using \\(public\\.is_chat_moderator\\(\\)\\)/i);
console.log('Chat moderator role-scope checks passed.');
