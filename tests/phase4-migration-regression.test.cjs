'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');

const files = {
  core: 'supabase/migrations/20261130190000_phase4_college_verification_student_profiles.sql',
  finalize: 'supabase/migrations/20261130200000_phase4_finalize_student_verification.sql',
  cancel: 'supabase/migrations/20261130210000_phase4_verification_request_cancellation_status.sql',
  atomic: 'supabase/migrations/20261130220000_phase4_atomic_email_verification_rate_limit.sql',
  publicIds: 'supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql'
};
const sql = Object.fromEntries(Object.entries(files).map(([key, file]) => [key, fs.readFileSync(file, 'utf8')]));
const ordered = Object.keys(files).map(key => files[key]);

// Migration order and transactional safety.
assert.deepEqual(ordered, [...ordered].sort(), 'Phase 4 migrations must remain in timestamp order');
for (const [key, source] of Object.entries(sql)) {
  const executableStart = source.replace(/^\\s*--.*$/gm, '').trimStart();
  assert.match(executableStart, /^begin\\s*;/i, key + ' must start a transaction after its header');
  assert.match(source.trimEnd(), /commit;\s*$/i, key + ' must commit its transaction');
  assert.doesNotMatch(source, /\b(drop\s+table|truncate\s+table|delete\s+from\s+auth\.users)\b/i,
    key + ' must not destructively remove account data or tables');
}

// Idempotent student profile provisioning and admin preservation.
assert.match(sql.core, /add column if not exists phone text/i);
assert.match(sql.core, /insert into public\.profiles[\s\S]*?on conflict\s*\(user_id\)\s*do nothing/i);
assert.match(sql.core, /from public\.campus_members m\s+join auth\.users u on u\.id=m\.user_id/i);
assert.match(sql.core, /lower\(i\.email\)\s*=\s*lower\(u\.email\)[\s\S]*?i\.status\s*=\s*'pending'[\s\S]*?i\.expires_at\s*>\s*now\(\)/i);

// Primary login email is not forced to be a college-domain email.
const signup = sql.core.match(/create or replace function public\.handle_campus_member_signup\(\)[\s\S]*?\$function\$;/i);
assert.ok(signup, 'Auth signup handler must exist');
assert.match(signup[0], /insert into public\.profiles/i);
assert.match(signup[0], /on conflict\s*\(user_id\)\s*do nothing/i);
assert.doesNotMatch(signup[0], /college_email_domains|split_part\s*\(\s*new\.email/i,
  'ordinary Hapn signup must not require an approved college email domain');
assert.match(sql.core, /create trigger on_auth_user_email_confirmed_campus_member[\s\S]*?after update of email_confirmed_at/i);

// Student self-service must be row-scoped and protected-field guarded.
assert.match(sql.core, /create policy "Students update own profile"[\s\S]*?user_id\s*=\s*\(select auth\.uid\(\)\)[\s\S]*?with check\s*\(user_id\s*=\s*\(select auth\.uid\(\)\)/i);
for (const field of ['role','is_active','email','college_email','college_email_verified','verified_campus_badge','campus_verified_at','verification_method','roll_number']) {
  assert.match(sql.core, new RegExp('new\\.' + field + '\\s+is distinct from old\\.' + field, 'i'),
    'student updates must protect ' + field);
}
assert.match(sql.core, /new\.college_id is distinct from old\.college_id[\s\S]*?new\.college_email_verified := false/i);
assert.match(sql.core, /revoke insert, update, delete on public\.campus_members from public, anon, authenticated/i);

// Manual review and verification gates.
assert.match(sql.core, /create or replace function public\.request_manual_college_verification/i);
assert.match(sql.core, /email_confirmed_at is not null/i);
assert.match(sql.core, /create or replace function public\.is_live_aal2_admin/i);
assert.match(sql.core, /auth\.jwt\(\)[\s\S]*?aal[\s\S]*?aal2/i);
assert.match(sql.core, /create or replace function public\.review_college_verification_request/i);
assert.match(sql.core, /college_verification_requests enable row level security/i);
assert.match(sql.core, /revoke all on public\.college_verification_requests from public, anon, authenticated/i);
assert.match(sql.core, /college_verification_tokens enable row level security/i);
assert.match(sql.core, /grant all on public\.college_verification_tokens to service_role/i);
assert.match(sql.core, /grant execute on function public\.complete_college_email_verification\(text,uuid\) to service_role/i);

// Completion closes competing paths; college switching is cancellation, not rejection.
assert.match(sql.finalize, /set consumed_at\s*=\s*coalesce\(consumed_at/i);
assert.match(sql.finalize, /where user_id = new\.user_id\s+and status = 'pending'/i);
assert.match(sql.cancel, /status in \('pending','approved','rejected','cancelled'\)/i);
assert.match(sql.cancel, /status='cancelled'[\s\S]*?student changed their selected college/i);
assert.match(sql.cancel, /status = 'cancelled'[\s\S]*?completed college verification/i);

// Atomic token issuance, narrow redirect allowlist and one-time expiry.
assert.match(sql.atomic, /pg_advisory_xact_lock/i);
assert.match(sql.atomic, /p_token_hash !~ '\^\[0-9a-f\]\{64\}\$'/i);
assert.ok(sql.atomic.includes("p_return_path not in ('/profile/','/connect/board/')"), 'token return paths must use the fixed allowlist');
assert.match(sql.atomic, /p_expires_at > pg_catalog\.now\(\) \+ interval '31 minutes'/i);
assert.match(sql.atomic, /consumed_at is null and expires_at>pg_catalog\.now\(\)/i);
assert.match(sql.atomic, /revoke all on function public\.issue_college_verification_token[\s\S]*?grant execute on function public\.issue_college_verification_token[\s\S]*?to service_role/i);

// Public profile IDs are opaque; the guest view has an explicit allowlist.
assert.match(sql.publicIds, /add column if not exists public_id uuid not null default gen_random_uuid\(\)/i);
const publicView = sql.publicIds.slice(sql.publicIds.indexOf('create or replace view public.public_profiles'), sql.publicIds.indexOf('revoke all on public.public_profiles'));
assert.match(publicView, /p\.public_id as id/i);
for (const privateField of ['p.user_id','p.email','p.phone','p.roll_number','p.college_email']) {
  assert.ok(!publicView.includes(privateField), 'public profile view must not expose ' + privateField);
}
assert.match(sql.publicIds, /grant select on public\.public_profiles to anon, authenticated/i);
assert.match(sql.publicIds, /foreign key \(public_profile_id\) references public\.profiles\(public_id\)/i);
assert.match(sql.publicIds, /revoke all on function public\.get_public_campus_board_posts\(uuid\) from public, authenticated/i);
assert.match(sql.publicIds, /grant execute on function public\.get_public_campus_board_posts\(uuid\) to anon/i);

console.log('Phase 4 migration regression checks passed (five ordered migrations; signup/backfill/admin/RLS/verification/token/public-ID guards).');
