'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const read = file => fs.readFileSync(path.join(__dirname, '..', file), 'utf8');
const migration = read('supabase/migrations/20261201170000_phase5_restore_matchmaking_rate_limits.sql');
const blockMigration = read('supabase/migrations/20261130230000_phase5_anonymous_chat_block_controls.sql');

assert.match(migration, /create or replace function public\.chat_match_start\(p_nickname text\)/i);
assert.match(migration, /pg_advisory_xact_lock\(784221\)/i);
assert.match(migration, /chat_match_rate_limits/i);
assert.match(migration, /last_join_at > pg_catalog\.now\(\) - interval '15 seconds'/i);
assert.match(migration, /attempts >= 8/i);
assert.match(migration, /window_started_at > pg_catalog\.now\(\) - interval '10 minutes'/i);
assert.match(migration, /allow_immediate_next/i);
assert.match(migration, /allow_immediate_next = false/i);
assert.match(migration, /if not found then[\s\S]*?insert into public\.chat_match_rate_limits/i,
  'rate limits apply only when the user has no existing queue row');
assert.match(migration, /where q\.status = 'waiting'[\s\S]*?not exists \([\s\S]*?from public\.chat_user_blocks/i,
  'both-direction block exclusions remain in matchmaking');
assert.match(migration, /b\.blocker_id = v_uid and b\.blocked_id = q\.user_id/i);
assert.match(migration, /b\.blocker_id = q\.user_id and b\.blocked_id = v_uid/i);
assert.match(migration, /for update skip locked/i);
assert.match(migration, /revoke all on function public\.chat_match_start\(text\) from public, anon/i);
assert.match(migration, /grant execute on function public\.chat_match_start\(text\) to authenticated/i);
assert.doesNotMatch(migration, /create or replace function public\.chat_match_leave/i,
  'leave implementation remains untouched and continues to set allow_immediate_next');
assert.match(blockMigration, /pg_advisory_xact_lock\(784221\)/i,
  'block inserts use the same advisory lock as matchmaking');
console.log('Phase 5 matchmaking cooldown, attempt cap, polling, leave allowance, and block-race guards passed.');
