'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const read = file => fs.readFileSync(file, 'utf8');

const migration = read('supabase/migrations/20261202000100_unify_chat_auth_identity.sql');
const privateRateLimit = read('supabase/migrations/20261203000100_chat_private_message_rate_limit.sql');
const featureGate = read('supabase/migrations/20261205010000_college_feature_access_enforcement.sql');
const chat = read('js/anonymous-chat-v3.js');
const legacy = read('chat.html');
const home = read('chat/index.html');
const room = read('chat/room/index.html');
const board = read('connect/board/index.html');
const superAdmin = read('js/super-admin.js');

assert.match(migration, /create table if not exists public\.chat_user_identities/);
assert.match(migration, /references auth\.users\(id\) on delete cascade/);
assert.match(migration, /public\.get_or_create_chat_nickname\(\)/);
assert.match(migration, /A-Z\]\[a-z\]\{2,10\}\[A-Z\]\[a-z\]\{2,10\}\[0-9\]\{2\}/);
assert.match(migration, /admin\|moderator\|support\|staff\|hapn\|echo\|official/);
assert.match(migration, /new\.nickname := public\.get_or_create_chat_nickname\(\)/);
assert.match(migration, /hapn_assign_chat_message_identity/);
assert.match(migration, /hapn_assign_private_chat_message_identity/);
assert.match(migration, /Authenticated chat users insert own messages/);
assert.match(migration, /Authenticated chat users report messages/);
assert.match(migration, /chat_private_messages_participant_insert/);
assert.match(migration, /reporter_id is distinct from \(select auth\.uid\(\)\)/);
assert.match(migration, /not exists \([\s\S]*?public\.chat_user_blocks b/);
assert.match(migration, /public\.chat_match_start\(p_nickname text\)/);
assert.match(migration, /v_nickname := public\.get_or_create_chat_nickname\(\)/);
assert.match(migration, /create or replace function public\.chat_match_leave\(\)/);
assert.match(migration, /revoke insert, update, delete, truncate on public\.chat_match_queue/);
assert.match(migration, /revoke update, delete, truncate on public\.chat_messages/);
assert.match(migration, /revoke update, delete, truncate on public\.chat_private_messages/);
assert.match(migration, /revoke update, delete, truncate on public\.chat_reports/);
assert.match(migration, /revoke update, delete, truncate on public\.chat_private_reports/);
assert.match(privateRateLimit, /create or replace function public\.enforce_private_chat_message_rate_limit\(\)/);
assert.match(privateRateLimit, /new\.sender_id is distinct from \(select auth\.uid\(\)\)/);
assert.match(privateRateLimit, /pg_advisory_xact_lock/);
assert.match(privateRateLimit, /interval '2 seconds'/);
assert.match(privateRateLimit, /interval '1 minute'/);
assert.match(privateRateLimit, /v_recent_count >= 20/);
assert.match(privateRateLimit, /create trigger chat_private_message_rate_limit/);
assert.match(privateRateLimit, /revoke all on function public\.enforce_private_chat_message_rate_limit\(\)/);

assert.doesNotMatch(migration, /auth\.jwt\(\)[\s\S]{0,100}is_anonymous/);
assert.doesNotMatch(migration, /delete from auth\.users|^\s*truncate\s+|^\s*drop table\s+/im);

assert.match(chat, /let supabase=window\.sb\|\|null/);
assert.match(chat, /const primary=await window\.sb\.auth\.getSession\(\)/);
assert.match(chat, /supabase\.rpc\('is_my_college_feature_enabled',\{p_feature_key:'anonchat'\}\)/);
assert.match(chat, /Anonymous Chat is currently disabled for your college/);
assert.match(chat, /supabase\.rpc\('get_or_create_chat_nickname'\)/);
assert.match(featureGate, /as restrictive for all to authenticated/);
assert.match(featureGate, /is_my_college_feature_enabled\('anonchat'\)/);
assert.match(featureGate, /is_my_college_feature_enabled\('hapnx'\)/);
assert.match(featureGate, /is_my_college_feature_enabled\('explore'\)/);
assert.match(board, /MARKET_MODE \? 'hapnx' : 'explore'/);
assert.match(board, /is_my_college_feature_enabled/);
assert.match(board, /is_college_feature_enabled/);
assert.match(board, /This Hapn feature has been disabled for your college/);
assert.match(superAdmin, /\['anonchat','Anonymous Chat'\]/);
assert.match(superAdmin, /\['hapnx','HapnX Marketplace'\]/);
assert.match(superAdmin, /\['explore','Hapn Connect \/ Share N Care'\]/);
assert.match(superAdmin, /global\?global\.enabled:true/);
assert.match(chat, /signInAnonymously\(\)/, 'Anonymous Chat must support temporary guest Auth sessions');
assert.match(chat, /get_active_anon_chat_colleges/);
assert.match(chat, /initialize_anon_chat_guest/);
assert.doesNotMatch(chat, /location\.replace\('\/login\/\?next='/, 'Anonchat guests must not be redirected to Gmail login');
assert.match(legacy, /location\.replace\('\/chat\//, 'legacy chat URL must redirect to the canonical authenticated route');
assert.doesNotMatch(legacy, /anonymous-chat-v3\.js/, 'legacy page must not load a separate chat runtime');
assert.match(chat, /drawMessage\(\{id:'echo-'/, 'AI Echo responses must not be inserted as a user-authored message');
assert.match(chat, /Your chat nickname is assigned by Hapn/);

for (const page of [home, room]) {
  assert.match(page, /\/js\/supabase\.js/);
  assert.match(page, /anonymous-chat-v3\.js\?v=30-guest-college-isolation/);
  assert.ok(page.indexOf('/js/supabase.js') < page.indexOf('anonymous-chat-v3.js'),
    'shared Supabase Auth client must load before chat code');
}
console.log('Unified chat Auth identity static checks passed.');
