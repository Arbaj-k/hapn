'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');

const path = 'supabase/migrations/20261202160000_phase4_atomic_manual_verification_requests.sql';
const sql = fs.readFileSync(path, 'utf8');

assert.match(sql, /^\s*--[\s\S]*?begin\s*;/i);
assert.match(sql.trimEnd(), /commit;\s*$/i);
assert.match(sql, /pg_advisory_xact_lock\s*\(/i,
  'manual verification requests must serialize per user');
assert.match(sql, /hashtextextended\(auth\.uid\(\)::text,\s*0\)/i,
  'the advisory lock key must be derived from the authenticated user');
assert.match(sql, /from public\.profiles[\s\S]*?for update/i,
  'the selected college/profile row must remain stable through request creation');
assert.match(sql, /status='pending'/i);
assert.match(sql, /created_at > pg_catalog\.now\(\)-interval '24 hours'/i);
assert.match(sql, /having count\(\*\) >= 3/i,
  'the 24-hour request cap must count existing requests');
assert.match(sql, /grant execute on function public\.request_manual_college_verification\(text,text\)[\s\S]*?to authenticated/i);
console.log('Atomic manual college-verification request guard assertions passed.');
