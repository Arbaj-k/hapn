'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs');

const base='supabase/migrations/';
const files=[
  '20261130190000_phase4_college_verification_student_profiles.sql',
  '20261130200000_phase4_finalize_student_verification.sql',
  '20261130210000_phase4_verification_request_cancellation_status.sql',
  '20261130220000_phase4_atomic_email_verification_rate_limit.sql',
  '20261201180000_phase4_public_student_profile_ids.sql'
];
const sql=files.map(file=>fs.readFileSync(base+file,'utf8'));
for(let i=0;i<sql.length;i++){
  assert.match(sql[i],/(?:^|\\n)\\s*begin;\\s*(?:\\n|$)/i,files[i]+' must start a transaction');
  assert.match(sql[i].trimEnd(),/commit;\s*$/i,files[i]+' must commit transaction');
}
const core=sql[0];
const signupStart=core.indexOf('create or replace function public.handle_campus_member_signup()');
const signupEnd=core.indexOf('$function$;',signupStart);
assert.ok(signupStart>=0&&signupEnd>signupStart,'Auth signup trigger function exists');
const signup=core.slice(signupStart,signupEnd);
assert.match(signup,/coalesce\(new\.is_anonymous,false\) or new\.email is null/);
assert.match(signup,/insert into public\.profiles \(user_id,email,full_name,role,is_active\)/);
assert.match(signup,/on conflict \(user_id\) do nothing/);
assert.doesNotMatch(signup,/college_email_domains/,'primary Auth email must not gate account creation');
assert.doesNotMatch(signup,/insert into public\.campus_members/,'signup alone must not create verified campus membership');
assert.match(core,/drop trigger if exists on_auth_user_created_campus_member on auth\.users/);
assert.match(core,/create trigger on_auth_user_created_campus_member\s+after insert on auth\.users/);
assert.match(core,/create trigger on_auth_user_email_confirmed_campus_member\s+after update of email_confirmed_at on auth\.users/);
assert.match(core,/i\.status = 'pending' and i\.expires_at > pg_catalog\.now\(\)/);

const memberBackfill=core.slice(core.indexOf('insert into public.profiles (\\n  user_id,email,full_name,role,college_id,is_active,'),core.indexOf('-- Backfill all existing non-anonymous Auth identities'));
assert.match(memberBackfill,/join auth\.users u on u\.id=m\.user_id/);
assert.match(memberBackfill,/lower\(coalesce\(u\.email,m\.email\)\)/);
assert.match(memberBackfill,/lower\(m\.email\), true, true/);
assert.match(memberBackfill,/on conflict \(user_id\) do nothing/);
assert.match(core,/and coalesce\(u\.is_anonymous,false\) = false/);
assert.match(core,/and not exists \(select 1 from public\.profiles p where p\.user_id = u\.id\)/);
assert.match(core,/and not exists \(\s*select 1 from public\.admin_invitations/);
assert.match(core,/on conflict \(user_id\) do nothing/);
assert.match(core,/Normal Hapn accounts may use any confirmed email/);
assert.match(core,/College verification is a separate step/);
assert.doesNotMatch(core,/create or replace view public\.public_profiles/,'public profile view waits for opaque IDs');

assert.match(sql[1],/create or replace function public\.finalize_student_college_verification/);
assert.match(sql[1],/college_verification_tokens/);
assert.match(sql[2],/status in \('pending','approved','rejected','cancelled'\)/);
assert.match(sql[2],/status = 'cancelled'/);
assert.match(sql[3],/pg_advisory_xact_lock/);
assert.match(sql[3],/create or replace function public\.complete_college_email_verification\(p_token_hash text,p_user_id uuid\)/);
assert.match(sql[4],/add column if not exists public_id uuid not null default gen_random_uuid\(\)/);
assert.match(sql[4],/create or replace view public\.public_profiles/);
assert.match(sql[4],/p\.public_id as id/);
assert.doesNotMatch(sql[4],/p\.user_id as id/);
assert.match(sql[4],/revoke all on public\.public_profiles from public/);

console.log('Phase 23 Phase 4 migration-chain assertions passed.');
