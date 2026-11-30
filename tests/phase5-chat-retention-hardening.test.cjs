'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const migration = fs.readFileSync(
  path.join(__dirname, '..', 'supabase/migrations/20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql'),
  'utf8'
);

assert.match(migration, /reporter_id drop not null/i);
for (const table of ['chat_reports', 'chat_private_reports']) {
  assert.match(migration, new RegExp('alter table public\\.' + table + '[\\s\\S]*?foreign key \\(reporter_id\\)[\\s\\S]*?on delete set null', 'i'));
  assert.match(migration, new RegExp('alter table public\\.' + table + '[\\s\\S]*?message_snapshot text[\\s\\S]*?message_created_at timestamptz', 'i'));
  assert.match(migration, new RegExp('alter table public\\.' + table + '[\\s\\S]*?foreign key \\(message_id\\)[\\s\\S]*?on delete set null', 'i'));
}
assert.ok(migration.includes('before delete on public.chat_messages'));
assert.ok(migration.includes('before delete on public.chat_private_messages'));
assert.ok(migration.includes('message_snapshot = pg_catalog.left(old.body, 3000)'));
assert.match(migration, /drop constraint if exists chat_moderation_audit_actor_id_fkey/i);
assert.match(migration, /add column if not exists actor_role text not null default 'unknown'/i);
assert.match(migration, /add column if not exists conversation_id uuid/i);
assert.ok(migration.includes('actor_role, event_type, message_id, conversation_id'));
assert.match(migration, /revoke update, delete, truncate[\\s\\S]*?chat_private_conversations[\\s\\S]*?from public, anon, authenticated/i);
assert.match(migration, /revoke insert, update, delete, truncate[\\s\\S]*?on table public\\.chat_match_queue[\\s\\S]*?from public, anon, authenticated/i);
assert.match(migration, /revoke truncate[\\s\\S]*?from service_role/i);
assert.match(migration, /chat_match_queue conversation references exist/i);
assert.match(migration, /foreign key \\(conversation_id\\)[\\s\\S]*?on delete cascade[\\s\\S]*?not valid/i);
assert.match(migration, /validate constraint chat_match_queue_conversation_id_fkey/i);
assert.ok(!migration.includes('delete from public.chat_match_queue'));
console.log('Phase 5 chat report retention and privilege hardening checks passed.');
