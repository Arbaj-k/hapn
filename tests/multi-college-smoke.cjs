'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const read = (p) => fs.readFileSync(path.join(__dirname, '..', p), 'utf8');
const migration = read('supabase/migrations/20261112_multi_college_platform.sql');
const eventPosterHardening = read('supabase/migrations/20261202123000_harden_event_poster_college_scope.sql');
const disableArchiveMigration = read('supabase/migrations/20261115000600_disable_event_archive.sql');
const home = read('index.html');
const publicEvents = read('events.html');
const adminAuth = read('js/auth.js');
const studentAuth = read('js/student-auth.js');
const adminEvents = read('js/admin.js');
const superPage = read('admin/super-admin.html');
const superJs = read('js/super-admin.js');
const edge = read('supabase/functions/super-admin-api/index.ts');
const supabaseClient = read('js/supabase.js');
const publicEventsJs = read('js/events.js');
const campusDomains = read('supabase/migrations/20261115000000_campus_board_email_domains.sql');
const campusPosts = read('supabase/migrations/20261115000100_campus_board_posts.sql');
const campusAdminRbac = read('supabase/migrations/20261119000100_campus_board_admin_rbac_hardening.sql');
const campusReportRouting = read('supabase/migrations/20261130160000_route_campus_reports_to_post_college.sql');
const campusLogin = read('connect/index.html');
const campusBoard = read('connect/board/index.html');

for (const table of ['colleges','profiles','admin_invitations','event_archive']) {
  assert.ok(migration.includes('create table if not exists public.' + table), 'Missing table: ' + table);
}
assert.ok(migration.includes('Public read published events" on public.events for select to anon using'));
assert.ok(!migration.includes('Public read published events" on public.events for select to anon, authenticated'));
assert.ok(migration.includes('College admins read own events'));
assert.ok(migration.includes('college_id = public.current_college_id()'));
assert.ok(migration.includes("(storage.foldername(name))[1] = public.current_college_id()::text"), 'College Admin poster writes must stay inside their assigned college folder');
for (const legacyPolicy of ['Admins with MFA can upload event posters','Admins with MFA can update event posters','Admins with MFA can delete event posters']) {
  assert.ok(eventPosterHardening.includes('drop policy if exists "' + legacyPolicy + '" on storage.objects'), 'Forward migration must remove broad legacy policy: ' + legacyPolicy);
}
assert.ok(eventPosterHardening.includes("(storage.foldername(name))[1] = public.current_college_id()::text"), 'Forward poster policy must enforce college folder isolation');
assert.ok(eventPosterHardening.includes("and (select auth.jwt() ->> 'aal') = 'aal2'"), 'Forward event and poster writes must require AAL2');
for (const legacyPolicy of ['Admins with MFA can read all events','Admins with MFA can insert events','Admins with MFA can update events','Admins with MFA can delete events']) {
  assert.ok(eventPosterHardening.includes('drop policy if exists "' + legacyPolicy + '" on public.events'), 'Forward migration must remove broad global event policy: ' + legacyPolicy);
}
assert.ok(eventPosterHardening.includes('create policy "College admins insert own events"'), 'College Admin event insert must remain available');
assert.ok(eventPosterHardening.includes('college_id = public.current_college_id()'), 'College Admin event writes must be restricted to their college');
assert.ok(eventPosterHardening.includes("and (select auth.jwt() ->> 'aal') = 'aal2'"), 'Event and poster writes must require AAL2');
assert.ok(!/grant\s+select\s+on\s+public\.event_archive\s+to\s+anon/i.test(migration), 'Archive must not be readable by anon');
assert.ok(!/create\s+policy\s+\"Public can read archived event summaries\"/i.test(migration), 'Archive must not have a public read policy');
assert.ok(migration.includes('create policy "Super admins manage archive"'), 'Archive must be Super Admin-only');
assert.ok(migration.includes('to_jsonb(e)'));
assert.ok(migration.includes('source_event_id uuid not null unique'));
assert.ok(!/delete\s+from\s+public\.events/i.test(migration), 'Archive must never delete original events');
assert.ok(migration.includes("values ('Legacy / Unassigned'"));
assert.ok(migration.includes("'college_admin', c.id, true"), 'Legacy Admins must remain College Admins');
assert.ok(migration.includes("'720be4a2-d704-4021-8fdd-80d23272a3da', 'mdarbaj62167@gmail.com', 'Platform Owner', 'super_admin'"), 'Only the explicitly designated owner UID is bootstrapped as Super Admin');
assert.ok(migration.includes('from public.admins a'), 'Existing Admin accounts must be preserved');
assert.ok(!/super-admin-login|super-admin\.html/i.test(home + publicEvents));
assert.ok(adminAuth.includes("profile.role !== 'college_admin'"));
assert.ok(adminEvents.includes('payload.college_id = currentProfile.college_id'));
assert.ok(adminEvents.includes("currentProfile.role === 'super_admin'"), 'Super Admin must be allowed to edit events across colleges');
assert.ok(adminEvents.includes("!isSuperAdmin && editing.college_id !== currentProfile.college_id"), 'College Admin event edits must remain limited to the assigned college');
assert.ok(adminEvents.includes("!isSuperAdmin && !currentProfile.college_id"), 'College Admin uploads must require an assigned college');
assert.ok(supabaseClient.includes('window.sbPublic'));
assert.ok(publicEventsJs.includes('const publicDb = window.sbPublic || window.sb'));
assert.ok(superPage.includes('name="robots" content="noindex,nofollow"'));
for (const section of ['overview','colleges','admins','events','analytics','settings']) {
  assert.ok(superPage.includes('data-view="' + section + '"'), 'Missing dashboard section: ' + section);
}
for (const action of ['invite_college_admin','finalize_admin_activation','revoke_invitation','reassign_admin','set_admin_status','delete_college_admin']) {
  assert.ok(edge.includes(action), 'Missing Edge Function action: ' + action);
}
assert.ok(edge.includes('SUPABASE_SERVICE_ROLE_KEY'));
assert.ok(superJs.includes('data-delete-event'));
assert.ok(superJs.includes('data-delete-college'));
assert.ok(!superJs.includes('loadArchive'));
assert.ok(!superJs.includes('run-archive'));
assert.ok(!superPage.includes('Event Archive'));
assert.ok(!home.includes('/archive.html'));
assert.ok(!publicEvents.includes('/archive.html'));
assert.ok(!edge.includes('archive_events'));
assert.ok(disableArchiveMigration.includes('cron.unschedule'));
assert.ok(disableArchiveMigration.includes('drop function if exists public.archive_expired_events()'));
assert.ok(!/drop table[^;]*event_archive/i.test(disableArchiveMigration));
assert.ok(!superJs.includes('permanently remove all events'));


assert.ok(campusDomains.includes('create table if not exists public.college_email_domains'));
assert.ok(campusDomains.includes('create table if not exists public.campus_members'));
assert.ok(campusDomains.includes('public.set_college_email_domains'));
assert.ok(campusDomains.includes('public.ensure_campus_member'));
assert.ok(campusDomains.includes('on_auth_user_created_campus_member'));
assert.ok(campusDomains.includes('public.is_super_admin()'));
assert.ok(campusPosts.includes('create table if not exists public.campus_posts'));
assert.ok(campusPosts.includes('Campus members read own college board'));
assert.ok(campusPosts.includes('college_id=public.current_campus_college_id()'));
assert.ok(campusLogin.includes("signInWithOAuth({provider:'google'"), 'Campus login must use Google OAuth');
assert.ok(campusLogin.includes("const redirectTo=location.origin+'/auth/callback/?next='+encodeURIComponent(nextPath)"), 'Campus Google OAuth must use the shared callback and preserve the requested destination');
assert.ok(!campusLogin.includes('exchangeCodeForSession(code)'), 'Campus Connect must not duplicate the shared OAuth callback exchange');
assert.ok(studentAuth.includes('exchangeCodeForSession(code)'), 'Shared OAuth callback must exchange the authorization code');
assert.ok(studentAuth.includes("from('profiles')"), 'Shared login callback must use the centralized student profile');
assert.ok(studentAuth.includes('college_email_verified'), 'Campus Board continuation must require college verification');
assert.ok(!campusLogin.includes("session.user.app_metadata?.provider!=='google'"), 'Campus Board must accept the unified Hapn Auth identity');
assert.ok(studentAuth.includes("rpc('ensure_campus_member')"), 'Shared login callback must verify campus membership server-side');
assert.ok(campusLogin.includes('safeBoardPath'), 'Campus Connect must constrain the OAuth return path to Campus Board routes');
assert.ok(studentAuth.includes("location.replace(next)"), 'Shared login callback must preserve the requested destination');
assert.ok(campusBoard.includes("from('campus_posts')"));
assert.ok(campusBoard.includes("ensure_campus_member"));
assert.ok(home.includes('class="campus-board-card"'));
assert.ok(home.includes('class="campus-board-card" href="/connect/board/"'), 'Campus Board card must open the board directly');
const shareCareMigration = read('supabase/migrations/20261115190000_sharencare_home_carousel.sql');
assert.ok(shareCareMigration.includes('get_sharencare_home_preview'));
assert.ok(shareCareMigration.includes('mark_sharencare_opened'));
assert.ok(shareCareMigration.includes('sharencare_opened_at'));
// The public homepage carousel is now the poster-only Campus Spotlight.
assert.ok(publicEventsJs.includes('event-poster-card'), 'Spotlight slides must use poster-only event cards');
assert.ok(publicEventsJs.includes('featured-poster'), 'Spotlight cards must render the event poster');
assert.ok(publicEventsJs.includes("Boolean(String(ev.poster_url || '').trim())"), 'Events without posters must be excluded');
assert.ok(publicEventsJs.includes("box.hidden = true"), 'Empty Spotlight must be hidden');
assert.ok(publicEventsJs.includes('past-events-toggle') && publicEventsJs.includes("state.showPast ? 'Hide' : 'Show'") && publicEventsJs.includes('state.showPast ? past : []'), 'Past events must be collapsed behind a visible control by default');
assert.ok(publicEventsJs.includes('carousel-dots'), 'Campus Spotlight must render pagination dots');
assert.ok(publicEventsJs.includes("dot.addEventListener('click'"), 'Campus Spotlight pagination dots must navigate');
assert.ok(home.includes('fest-carousel-section section') && home.includes('aria-labelledby="fest-carousel-title" hidden'), 'Empty College Fests section must remain hidden until content is loaded');
const festCarouselJs = read('js/fest-carousel.js');
assert.ok(festCarouselJs.includes('if(section)section.hidden=false'), 'College Fests section must only become visible when published fests exist');
assert.ok(publicEventsJs.includes("matchMedia('(prefers-reduced-motion: reduce)')"), 'Spotlight autoplay must respect reduced-motion preferences');
assert.ok(campusBoard.includes('mark_sharencare_opened'));
assert.ok(campusBoard.includes('params.get(\'post\')'));
assert.match(home, /events\.js\?v=[^"'\s]+/);
assert.ok(campusAdminRbac.includes('campus_posts_identity_immutable'));
assert.ok(campusAdminRbac.includes('new.user_id is distinct from old.user_id'));
assert.ok(campusAdminRbac.includes('new.college_id is distinct from old.college_id'));
assert.ok(campusAdminRbac.includes('Super admins read all campus posts'));
assert.ok(campusAdminRbac.includes('Super admins update all campus posts'));
assert.ok(campusAdminRbac.includes('Super admins delete all campus posts'));
assert.ok(campusAdminRbac.includes('Super admins review all campus reports'));
assert.ok(campusReportRouting.includes('p.college_id = campus_post_reports.college_id'), 'Reports must be associated with the reported post owner college');
assert.ok(campusBoard.includes('collegeId:r.college_id'), 'Campus Board post model must retain the owning college ID');
assert.ok(campusBoard.includes('college_id:post.collegeId||S.collegeId'), 'Reports must submit the reported post owner college, not blindly use the reporter college');
assert.ok(campusReportRouting.includes('public.current_campus_college_id() is not null'), 'Only active campus-scoped accounts may report posts');
assert.ok(campusReportRouting.includes('into v_post_college, v_body'), 'Report routing must load the reported post college');
assert.ok(campusReportRouting.includes('v_post_college, new.reporter_id'), 'Moderation inbox must route to the reported post college while preserving reporter identity');
assert.ok(campusReportRouting.includes('update public.campus_post_reports r'), 'Existing report rows must be corrected to the reported post college');
assert.ok(campusReportRouting.includes("i.source_type = 'campus_post_report'"), 'Existing inbox report copies must be corrected too');
assert.ok(!campusReportRouting.includes('values(new.college_id,new.reporter_id'), 'Do not route cross-college reports to the reporter college');
assert.ok(edge.includes('activation_profile_lookup_failed'));
assert.ok(edge.includes('A Super Admin account cannot be activated through a College Admin invitation.'));
assert.ok(edge.includes('This account already has an admin profile. Ask a Super Admin to manage its role.'));
assert.ok(edge.includes('.from("profiles").insert('), 'Invitation activation must use an insert, not an upsert');
assert.ok(edge.includes('profileErr.code === "23505"'), 'Unique constraint must guard activation races');
assert.ok(edge.includes('.select("id")'), 'Invitation consumption must confirm a pending row was actually updated');
assert.ok(edge.includes('This invitation has already been used or is no longer pending.'), 'Concurrent invitation consumption must be rejected');



console.log('Multi-college and Campus Board smoke checks passed.');

const pushDeliveryHardening = read('supabase/migrations/20261119000200_lock_down_campus_push_deliveries.sql');
assert.ok(pushDeliveryHardening.includes('revoke all privileges on table public.campus_push_deliveries from anon'));
assert.ok(pushDeliveryHardening.includes('revoke all privileges on table public.campus_push_deliveries from authenticated'));
assert.ok(!/grant\\s+.*on\\s+table\\s+public\\.campus_push_deliveries\\s+to\\s+(anon|authenticated)/i.test(pushDeliveryHardening));
