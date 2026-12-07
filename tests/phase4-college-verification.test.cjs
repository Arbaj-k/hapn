'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const read = (file) => fs.readFileSync(path.join(__dirname, '..', file), 'utf8');

const migration = read('supabase/migrations/20261130213827_phase4_college_verification_student_profiles.sql');
const publicIdsMigration = read('supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql');
assert.match(publicIdsMigration, /public_id uuid not null default gen_random_uuid/);
assert.match(publicIdsMigration, /new\.public_id is distinct from old\.public_id/);
assert.match(publicIdsMigration, /p\.public_id as id/);
const verificationFinalization = read('supabase/migrations/20261130213828_phase4_finalize_student_verification.sql');
const verificationCancellation = read('supabase/migrations/20261130213829_phase4_verification_request_cancellation_status.sql');
const atomicIssuance = read('supabase/migrations/20261130220000_phase4_atomic_email_verification_rate_limit.sql');
const verification = read('supabase/functions/college-verification/index.ts');
const auth = read('js/student-auth.js');
const profile = read('js/student-profile.js');
const header = read('js/student-header.js');
const confirm = read('js/verify-college-email.js');
const connect = read('connect/index.html');
const profilePage = read('profile/index.html');
const eventsPage = read('events/index.html');
const campusBoardPage = read('connect/board/index.html');
const notificationsPage = read('connect/notifications/index.html');
const adminPage = read('admin/college-verifications.html');
const adminJs = read('js/admin-college-verifications.js');
const postgresRuntime = read('tests/phase4-college-verification-postgres-runtime.sql');
const common = read('js/common.js');

assert.match(migration, /check \(role in \('super_admin','college_admin','student'\)\)/);
for (const column of ['phone','roll_number','college_email','college_email_verified','verified_campus_badge','campus_verified_at','verification_method','department','graduation_year','bio','avatar_path','account_settings']) {
  assert.match(migration, new RegExp('add column if not exists ' + column));
}
assert.match(migration, /create table if not exists public\.college_verification_requests/);
assert.match(migration, /create table if not exists public\.college_verification_tokens/);
assert.match(migration, /create or replace function public\.complete_college_email_verification\(p_token_hash text,p_user_id uuid\)/);
assert.match(migration, /token_hash=p_token_hash[\s\S]*?and user_id=p_user_id/);
assert.match(migration, /A confirmed primary Hapn login email is not, by itself, college verification/);
assert.match(migration, /lower\(coalesce\(u\.email,m\.email\)\)[\s\S]*?lower\(m\.email\), true, true/);
assert.match(migration, /if profile_verified is not true or verified_email is null or profile_college is null/);
assert.match(migration, /token_hash text primary key/);
assert.match(migration, /grant execute on function public\.complete_college_email_verification\(text,uuid\) to service_role/);
assert.match(migration, /create or replace function public\.request_manual_college_verification/);
assert.match(migration, /create or replace function public\.review_college_verification_request/);
assert.match(migration, /public\.current_college_id\(\) is distinct from v_request\.college_id/);
assert.match(migration, /create or replace function public\.get_college_verification_queue/);
assert.match(migration, /create or replace function public\.get_my_college_verification_request/);
for (const fn of ['review_college_verification_request','get_my_college_verification_request','get_college_verification_queue','complete_college_email_verification']) {
  const count = (migration.match(new RegExp('create or replace function public\\.' + fn, 'g')) || []).length;
  assert.equal(count, 1, fn + ' must be defined once');
}
assert.ok(!/grant\s+(?:select|all).*college_verification_requests.*authenticated/i.test(migration), 'Verification queue must not be directly readable through Data API');
assert.match(migration, /create policy "Students update own profile"/);
assert.match(migration, /revoke insert, update, delete on public\.campus_members from public, anon, authenticated/);
assert.match(migration, /create or replace function public\.update_campus_member_profile/);
assert.match(migration, /guard_student_profile_update/);
assert.match(migration, /new\.college_email_verified is distinct from old\.college_email_verified/);
assert.match(migration, /profiles_reset_verification_on_college_change/);
assert.match(migration, /profiles_expire_college_verification_tokens/);
assert.match(verificationFinalization, /create or replace function public\.finalize_student_college_verification/);
assert.match(verificationFinalization, /set consumed_at = coalesce\(consumed_at, pg_catalog\.now\(\)\)/);
assert.match(verificationFinalization, /student completed college verification/);
assert.match(verificationFinalization, /status = 'pending'/);
assert.match(verificationCancellation, /'rejected','cancelled'/);
assert.match(verificationCancellation, /status='cancelled'/);
assert.match(migration, /create trigger profiles_close_stale_verification_requests/);
assert.match(verificationCancellation, /status = 'cancelled'/);
assert.match(migration, /delete from public\.campus_members where user_id = old\.user_id/);
assert.doesNotMatch(migration, /create or replace view public\\.public_profiles/, 'Core profile migration must not publish raw Auth UUIDs before opaque public IDs exist');
assert.match(publicIdsMigration, /add column if not exists public_id uuid not null default gen_random_uuid\(\)/);
assert.match(publicIdsMigration, /new\.public_id is distinct from old\.public_id/);
assert.match(publicIdsMigration, /p\.public_id as id/);
assert.doesNotMatch(publicIdsMigration, /p\.user_id as id/);
const publicView = publicIdsMigration.slice(publicIdsMigration.indexOf('create or replace view public.public_profiles'), publicIdsMigration.indexOf('revoke all on public.public_profiles'));
for (const privateField of ['p.email','p.phone','p.roll_number','p.college_email','p.campus_verified_at']) {
  assert.ok(!publicView.includes(privateField), 'Private field leaked through public profile view: ' + privateField);
}
assert.match(migration, /insert into storage\.buckets[\s\S]*'profile-avatars'/);
assert.match(migration, /Students upload own profile avatars/);
assert.match(migration, /storage\.foldername\(name\)\)\[1\]=\(select auth\.uid\(\)\)::text/);

assert.match(verification, /auth\.getUser\(bearer\)/);
assert.match(verification, /college_email_domains/);
assert.match(verification, /crypto\.getRandomValues/);
assert.match(verification, /SHA-256/);
assert.match(verification, /college_verification_tokens/);
assert.match(verification, /complete_college_email_verification/);
assert.match(verification, /issue_college_verification_token/);
assert.match(verification, /issued !== true/);
assert.match(verification, /serializes issuance per student/);
assert.match(verification, /college_email_verified/);
assert.match(atomicIssuance, /pg_advisory_xact_lock/);
assert.ok(atomicIssuance.includes("p_token_hash !~ '^[0-9a-f]{64}$'"), 'Verification token hashes must be exactly 64 lowercase hex characters');
assert.match(atomicIssuance, /for update of p/);
assert.match(atomicIssuance, /p\.college_id=v_token\.college_id/);
assert.match(atomicIssuance, /Your selected college changed/);
assert.match(verification, /api\.resend\.com\/emails/);
assert.match(verification, /RESEND_API_KEY/);
assert.match(verification, /ALLOWED_ORIGINS/);
assert.ok(!verification.includes('SUPABASE_SERVICE_ROLE_KEY"\n') || verification.includes('Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")'));
assert.ok(!auth.includes('SUPABASE_SERVICE_ROLE_KEY'));
assert.ok(!profile.includes('SUPABASE_SERVICE_ROLE_KEY'));

for (const flow of ['signUp','signInWithPassword','signInWithOAuth','resetPasswordForEmail','updateUser','exchangeCodeForSession']) {
  assert.ok(auth.includes(flow), 'Missing unified auth flow: ' + flow);
}
assert.match(auth, /safeNext/);
assert.match(profile, /request_manual_college_verification/);
assert.match(profile, /college-verification/);
assert.match(profile, /profile-avatars/);
assert.match(profile, /college_id/);
assert.match(profile, /HapnCollegeSelection\.set\(next\|\|''\)/, 'Clearing the selected college must clear the shared college preference');
assert.match(profile, /localStorage\.removeItem\('hapn_selected_college_id'\)/, 'Fallback college preference must be cleared when no college is selected');
assert.match(header, /student-header-popover/);
assert.match(header, /__hapnStudentHeaderStarted/);
assert.match(profile, /finally\{setBusy\('manual-submit',false\);await loadManualStatus\(\);\}/);
assert.equal((profile.match(/Manual verification request submitted\. Your assigned College Admin will review it\./g)||[]).length,1,'Manual verification success message must render once');
assert.match(header, /sb\.auth\.signOut/);
assert.match(confirm, /action:'confirm'/);
assert.match(confirm, /return_path/);
assert.match(connect, /hapn-account-signup/);
assert.match(connect, /hapn-account-login/);
assert.match(connect, /complete your student profile/i);
assert.match(connect, /verify your college email/i);
assert.doesNotMatch(connect, /from\(['\"]profiles['\"]\)/, 'The public connect page must route through the unified account flow instead of querying student profiles directly.');
assert.ok(!connect.includes("session.user.app_metadata?.provider!=='google'"), 'Campus Board must accept the unified Hapn Auth identity');
assert.match(profilePage, /id="account-settings"/);
assert.match(adminPage, /College verification/);
assert.match(adminJs, /get_college_verification_queue/);
assert.match(adminJs, /review_college_verification_request/);
assert.match(adminJs, /getAuthenticatorAssuranceLevel/);
assert.match(postgresRuntime, /Existing campus member was not backfilled/);
assert.match(postgresRuntime, /Normal account with unapproved email domain was not created/);
assert.match(postgresRuntime, /College Admin received a request from another college/);
assert.match(postgresRuntime, /College Admin reviewed a request belonging to another college/);
assert.match(postgresRuntime, /Student changed their own protected college verification flag/);
assert.match(postgresRuntime, /Verification token was accepted for a different user/);
assert.match(postgresRuntime, /College switch did not reset verification/);
assert.match(postgresRuntime, /College email token was not consumed/);
assert.match(common, /student-header\.js/);
assert.match(eventsPage, /common\.js/);
assert.match(campusBoardPage, /student-header\.js/);
assert.match(campusBoardPage, /location\.replace\('\/profile\/\?next='/);


const boardIdentityStart = campusBoardPage.indexOf(' async me(){');
const boardIdentityEnd = campusBoardPage.indexOf(' async updateMe(p){', boardIdentityStart);
assert.ok(boardIdentityStart >= 0 && boardIdentityEnd > boardIdentityStart, 'Campus Board identity loader must remain testable');
const boardIdentity = campusBoardPage.slice(boardIdentityStart, boardIdentityEnd);
assert.ok(boardIdentity.indexOf("DB.rpc('ensure_campus_member')") >= 0, 'Campus Board must validate membership through the database');
assert.ok(boardIdentity.indexOf("DB.rpc('ensure_campus_member')") < boardIdentity.indexOf("DB.from('campus_members')"), 'Membership validation must happen before reading the membership projection');
assert.doesNotMatch(boardIdentity, /update_campus_member_profile/, "Opening Campus Board must not overwrite the student profile from editable Auth metadata");
assert.match(boardIdentity, /S\.me\.name=String\(m\.full_name\|\|accountName\)/, 'Campus Board display name must come from the canonical member profile');


const notificationIdentityStart = notificationsPage.indexOf(' async me(){');
const notificationIdentityEnd = notificationsPage.indexOf(' async updateMe(p){', notificationIdentityStart);
assert.ok(notificationIdentityStart >= 0 && notificationIdentityEnd > notificationIdentityStart, 'Campus notifications identity loader must remain testable');
const notificationIdentity = notificationsPage.slice(notificationIdentityStart, notificationIdentityEnd);
assert.ok(notificationIdentity.indexOf("DB.rpc('ensure_campus_member')") >= 0, 'Notifications must validate campus membership through the database');
assert.ok(notificationIdentity.indexOf("DB.rpc('ensure_campus_member')") < notificationIdentity.indexOf("DB.from('campus_members')"), 'Notifications must validate membership before reading it');
assert.doesNotMatch(notificationIdentity, /update_campus_member_profile/, "Opening notifications must not overwrite the student's saved profile name");
assert.match(notificationsPage, /location\.replace\('\/profile\/\?next='/, 'Unverified students must be returned to profile verification from notifications');
assert.match(notificationsPage, /if\(!S\.me\)\{S\.loading=false;render\(\);return;\}/, 'Private notifications must stop loading when verification redirects the student');
assert.match(profile, /await loadColleges\(\);[\s\S]*await refreshProfile\(\)/, 'College catalogue must load independently before profile lookup');
assert.match(profile, /showProvisioningPending\(error\)/, 'Missing student profile must show a clear recoverable pending state');
assert.match(profile, /Colleges could not be loaded\. Please refresh\./, 'College catalogue failures must not leave a permanent loading placeholder');


assert.match(profile, /update\(changes\)\.eq\('user_id',user\.id\)\.select\('user_id'\)\.maybeSingle\(\)/, 'Profile save must detect an RLS-filtered zero-row update');
assert.match(profile, /update\(\{college_id:next\}\)\.eq\('user_id',user\.id\)\.select\('user_id'\)\.maybeSingle\(\)/, 'College changes must detect an RLS-filtered zero-row update');
const collegeChangeStart = profile.indexOf('async function changeCollege(){');
const collegeChangeEnd = profile.indexOf('\\nasync function sendVerification', collegeChangeStart);
const collegeChange = profile.slice(collegeChangeStart, collegeChangeEnd);
assert.match(collegeChange, /persisted=true/,'College update must track when the database commit succeeds');
assert.match(collegeChange, /profile\.college_id=next/,'Committed college selection must update the local canonical profile');
assert.match(collegeChange, /if\(!persisted\)\$\('college-select'\)\.value=previous\|\|''/,'Only an uncommitted college update may revert the selection');
assert.doesNotMatch(collegeChange, /catch\(error\)\{\$\('college-select'\)\.value=profile\.college_id/,'A failed post-commit refresh must not revert a committed college change');
assert.match(collegeChange, /Some profile or campus selection details could not refresh/,'Post-commit sync failures must be reported as recoverable, not as a failed save');
assert.match(profile, /if\(uploadedPath\)[\s\S]*remove\(\[uploadedPath\]\)/, 'Failed avatar profile updates must clean up the uploaded object');
assert.match(profile, /No active colleges are available right now\./, 'An empty college catalogue must not appear as an endless loading state');


for (const privateField of ['email','phone','roll_number','college_email','campus_verified_at','verification_method','account_settings','user_id']) {
  assert.ok(!publicView.includes('p.' + privateField), 'Public student profile view must not expose private field: ' + privateField);
}
assert.match(publicIdsMigration, /create function public\.get_public_campus_board_posts\(p_college_id uuid\)/);
const publicPostsFunction = publicIdsMigration.match(/create function public\.get_public_campus_board_posts[\s\S]*?\$function\$;/)?.[0] || '';
assert.ok(publicPostsFunction.length > 0, 'Public Campus Board feed function must be present');
assert.match(publicPostsFunction, /p.public_profile_id,p.public_avatar_path/);
assert.match(publicPostsFunction, /p.visibility='all'/);
assert.match(publicPostsFunction, /p.status='active'/);
assert.match(profilePage, /Your email, phone number, roll number and college email remain private/, 'Privacy notice belongs to the rendered profile page');
assert.match(profilePage, /class="account-skip-link" href="#account-settings"/, 'Profile must provide a keyboard skip link');
assert.match(profilePage, /id="avatar-file" class="account-file-input"[^>]*aria-label="Choose a profile photo"/, 'Avatar picker must have an accessible name and remain keyboard focusable');
assert.doesNotMatch(profilePage.match(/<input id="avatar-file"[^>]*>/)?.[0]||'', /\\shidden(?:\\s|>)/, 'Avatar picker must not be removed from keyboard navigation');


console.log('Phase 4 college verification and student profile smoke checks passed.');
