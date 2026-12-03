'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const read = path => fs.readFileSync(path, 'utf8');

const routing = read('supabase/migrations/20261126000900_centralize_chat_reports_and_protect_private_chats.sql');
const identity = read('supabase/migrations/20261202000100_unify_chat_auth_identity.sql');
const guardAttach = read('supabase/migrations/20261203000400_attach_private_chat_report_guard.sql');
const rateLimit = read('supabase/migrations/20261203000100_chat_private_message_rate_limit.sql');
const duplicateIndex = read('supabase/migrations/20261203000200_prevent_duplicate_private_chat_reports.sql');
const inboxReply = read('supabase/migrations/20261203000300_hapn_inbox_reply_metadata_guard.sql');
const moderation = read('supabase/migrations/20261130170000_restore_chat_moderation_security.sql');

// Both report types must be routed into the central inbox after insertion.
assert.match(routing, /create trigger route_group_chat_report_to_hapn_inbox\s+after insert on public\.chat_reports/i);
assert.match(routing, /create trigger route_private_chat_report_to_hapn_inbox\s+after insert on public\.chat_private_reports/i);
assert.match(routing, /create or replace function public\.route_chat_report_to_hapn_inbox\(\)[\s\S]*?security definer[\s\S]*?set search_path=''/i);
assert.match(routing, /from public\.chat_messages m where m\.id=new\.message_id/i);
assert.match(routing, /from public\.chat_private_messages m where m\.id=new\.message_id/i);
assert.match(routing, /Private chat · reported message only/);
assert.match(routing, /revoke all on function public\.route_chat_report_to_hapn_inbox\(\) from public,anon,authenticated/i);

// Private report authorization must be server-checked and attached before insert.
assert.match(identity, /create or replace function public\.hapn_guard_private_chat_report_insert\(\)[\s\S]*?security definer[\s\S]*?set search_path = ''/i);
assert.match(identity, /for update of c/i, 'private report guard must lock the conversation row');
assert.match(identity, /new\.reporter_id is distinct from \(select auth\.uid\(\)\)/i);
assert.match(identity, /revoke all on function public\.hapn_guard_private_chat_report_insert\(\)[\s\S]*?from public, anon, authenticated/i);
assert.match(guardAttach, /create trigger hapn_guard_private_chat_report_insert\s+before insert on public\.chat_private_reports[\s\S]*?execute function public\.hapn_guard_private_chat_report_insert\(\)/i);

// Reporters may read only their own reports; browser roles cannot mutate report rows.
assert.match(identity, /create policy "Authenticated chat users read own reports"[\s\S]*?using \(\(select auth\.uid\(\)\) = reporter_id\)/i);
assert.match(moderation, /create policy chat_private_reports_own_read[\s\S]*?using \(reporter_id = \(select auth\.uid\(\)\)\)/i);
assert.match(identity, /revoke update, delete, truncate on public\.chat_reports[\s\S]*?from public, anon, authenticated/i);
assert.match(identity, /revoke update, delete, truncate on public\.chat_private_reports[\s\S]*?from public, anon, authenticated/i);

// Duplicate private-message reports and private-message abuse controls.
assert.match(duplicateIndex, /create unique index if not exists chat_private_reports_reporter_message_key[\s\S]*?\(reporter_id, message_id\)/i);
assert.match(rateLimit, /create trigger chat_private_message_rate_limit/i);
assert.match(rateLimit, /interval '2 seconds'/i);
assert.match(rateLimit, /interval '1 minute'/i);
assert.match(rateLimit, /v_recent_count >= 20/i);

// Inbox status is synchronized to the source report, with deliberate status mapping.
assert.match(routing, /create or replace function public\.sync_hapn_inbox_chat_report_status\(\)[\s\S]*?security definer[\s\S]*?set search_path=''/i);
assert.match(routing, /new\.status='new' then 'pending'[\s\S]*?new\.status='resolved' then 'dismissed'[\s\S]*?else 'reviewed'/i);
assert.match(routing, /create trigger hapn_inbox_sync_chat_report_status\s+after update of status on public\.hapn_inbox/i);
assert.match(routing, /revoke all on function public\.sync_hapn_inbox_chat_report_status\(\) from public,anon,authenticated/i);

// Moderators cannot forge reply attribution or timestamps from the browser.
assert.match(inboxReply, /create or replace function public\.enforce_hapn_inbox_reply_metadata\(\)[\s\S]*?set search_path = ''/i);
assert.match(inboxReply, /new\.replied_by := coalesce\(auth\.uid\(\), old\.replied_by\)/i);
assert.match(inboxReply, /new\.replied_at := now\(\)/i);
assert.match(inboxReply, /new\.updated_at := now\(\)/i);
assert.match(inboxReply, /create trigger hapn_inbox_reply_metadata_guard\s+before update on public\.hapn_inbox/i);

console.log('Chat report routing, privacy, lifecycle and abuse regression checks passed.');
