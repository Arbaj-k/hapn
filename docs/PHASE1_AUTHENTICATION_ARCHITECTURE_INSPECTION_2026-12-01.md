# Phase 1 — Authentication, Student Profile & Campus Access Architecture Inspection

**Project:** Hapn.info  
**Repository:** `Arbaj-k/hapn`  
**Supabase project:** `xeablvxtlxdwuiiawsgq`  
**Inspection date:** 2026-12-01  
**Scope:** Read-only repository and production schema inspection. No production writes, migration repairs, secret changes, Edge Function deployments, or website deployments were performed.

## 1. Existing application architecture

- The website is a static HTML/CSS/JavaScript application; the inspected routes do not use a React/Vue/Next application framework.
- Supabase JS is loaded from the CDN (2.118.0 on the account routes).
- `/js/supabase.js` creates:
  - `window.sb`: persistent primary Supabase Auth client using storage key `hapn-auth-session`.
  - `window.sbPublic`: non-persistent anonymous client for public discovery.
- The main site uses static route folders such as `/login/`, `/signup/`, `/forgot-password/`, `/auth/callback/`, `/profile/`, `/connect/board/`, `/chat/`, and `/attendance/`.
- Existing homepage and module layouts should be preserved; this project does not require a framework rebuild.

## 2. Existing authentication implementation

Repository files present:
- `login/index.html`, `signup/index.html`, `forgot-password/index.html`, `auth/callback/index.html`
- `js/student-auth.js`, `js/supabase.js`, `js/config.js`
- Existing flows in `student-auth.js` include email/password sign-up and sign-in, Google OAuth, recovery email, password update, and OAuth code exchange.
- `safeNext` is used to constrain return destinations.

**Production caveat:** The existence of route/code is not proof that Google OAuth redirect allowlists, confirmation templates, Resend configuration, or every live callback path are correctly configured. These need a live, non-destructive authentication smoke test before activation.

## 3. Existing student profile structure

Production currently has a `public.profiles` table with these columns:

`user_id, email, full_name, role, college_id, is_active, created_at, updated_at`.

Read-only production inventory at inspection:
- Auth users: **111**
- Anonymous Auth users: **98**
- Non-anonymous Auth users: **13**
- Existing profile rows: **4**
- Non-anonymous users without a profile: **9**
- Campus Board member rows: **9**

The nine missing non-anonymous profiles correspond to the Campus Board member population observed during the inspection. The Phase 4 migration includes a backfill path; it has not been activated in production.

The repository Phase 4 migration adds private profile fields, college verification state, a public-profile projection, and the `profile-avatars` bucket. At inspection time, those Phase 4 columns, verification request/token tables, and `public_profiles` view were absent from production.

## 4. Existing college verification and Campus Board

- Production already has `campus_members`, `campus_member_private`, and `college_email_domains`.
- Campus Board code calls `ensure_campus_member` and reads the member's private phone record separately.
- Public Campus Board browsing uses `get_public_campus_board_posts(p_college_id)`; it is read-only and scoped to an active selected college.
- The Phase 4 code separates ordinary Hapn accounts from college-verified students and includes email-domain verification plus a manual College Admin review path.
- Production verification request/token tables and the public profile view were not present during inspection.
- Existing Campus Board data and connection workflows must be retained; profile backfill must map existing Auth IDs rather than create new Auth users.

## 5. Existing Anonymous Chat authentication

- The current deployed/repository chat client historically uses a separate Supabase Auth storage key: `hapn-chat-preview-auth-v1`.
- Legacy anonymous Auth users and their chat history exist in production; the inspection counted 98 anonymous Auth users.
- This is a second Auth session, not the desired new-user architecture.
- A dedicated implementation branch now proposes using `window.sb` for new chat sessions, preserving an already-existing legacy anonymous session only as a compatibility fallback. It does not delete or remap old anonymous users.
- The branch also assigns stable server-side chat nicknames, removes browser-controlled nickname authority, and narrows chat table privileges. It is not yet merged or deployed.

## 6. Existing Event and Fest registration

- Public event discovery remains available through the existing event pages and event data.
- Production `events` includes external `registration_link` support.
- Phase 8 repository migration adds first-party `event_registrations` and registration RPCs while preserving external registration as the default for existing events.
- Production `event_registrations` was absent during inspection. First-party registration must not be described as live until its migration is safely activated and tested.

## 7. Admin authentication and authorization

- Production `profiles` currently contains the four active admin profiles observed in the prior MFA readiness audit.
- At the last verified checkpoint, two of four active admins had verified TOTP factors; two had not enrolled.
- Phase 3 AAL2 and live-session helper functions were absent from production at the latest object check.
- Phase 6/7 role-control and staff/club migrations are present in the repository, but their production tables are not active.
- Admin roles must remain database-assigned; frontend route hiding is not an authorization boundary.

## 8. Database, RLS, and migration history

- Production has the existing profiles, campus, chat, event, and admin tables; public-schema RLS was enabled on the inspected public tables.
- RLS being enabled does not prove that table grants are least-privilege. Separate audits found browser-role grants that still need correction (including TRUNCATE, REFERENCES/TRIGGER, unused anonymous DML, internal function EXECUTE, and broad chat table DML).
- Phase 2 migration `20261130213826_phase2_security_audit_and_feature_flags` is applied in production.
- Phase 3–9 activation objects/migrations remain pending production activation.
- GitHub main had **83** migration SQL files at the inspection checkpoint; the hosted ledger had **69** rows and **68** distinct names.
- Filename-normalized comparison found **42** hosted names without a matching local filename, **58** local files without a matching hosted name, and one duplicate hosted name (`remove_fest_activity_limit`). A filename match alone is not proof of SQL-content equivalence.
- The unusual numeric migration version `20261130245000` is a valid migration version identifier; its clock-like digits are not a reason to rename it.
- No trusted local Supabase CLI checkout was available through the inspected connectors, so a genuine `supabase migration list` or `supabase db push --dry-run` has not been claimed.

## 9. Missing production components and activation blockers

1. Reconcile all hosted/local migration history using exact SQL content and verified live effects.
2. Run a trusted local Supabase CLI migration list and dry-run only after reconciliation.
3. Activate Phase 3 only after every active admin has verified MFA and session/secret prerequisites are confirmed.
4. Activate Phase 4 student profiles and college verification after backup/restore readiness and collision preflight.
5. Activate Phase 5 chat moderation/block/report hardening in dependency order, including the unified-chat identity compatibility migration.
6. Activate Phase 6/7 admin, staff, and club roles.
7. Activate Phase 8 first-party event registration.
8. Activate Phase 9 QR attendance.
9. Run guest, normal-account, verified-student, admin, privacy, RLS, mobile, and existing-module regression tests.
10. Deploy only after explicit production approval.

## 10. Non-breaking implementation plan

| Order | Work | Preservation requirement |
|---|---|---|
| A | Migration reconciliation | No `--include-all`, migration repair, manual ledger edits, or blind SQL replay |
| B | Unified Auth + Phase 4 profile/verification | Backfill existing users by existing Auth UUID; no duplicate accounts |
| C | Public/private profile separation | Public view contains only approved public fields; no email, phone, roll number, college email, or Auth UUID |
| D | Campus Board | Keep current posts, categories, requests, moderation, and privacy controls |
| E | Anonymous Chat | Preserve legacy anonymous identities and history; use primary Hapn Auth for new sessions |
| F | Events | Keep public browsing and existing external registration links |
| G | Admin/staff/clubs | Database role checks, MFA/AAL2, live-session validation, and RLS |
| H | Attendance | Verified college eligibility and one-time challenge/attendance constraints |
| I | Final verification and production activation | Backup, staging validation, explicit approval, then live smoke tests |

## Inspection conclusion

The repository already contains substantial Phase 2–9 implementation code and tests, but production activation is incomplete. The biggest blockers are migration-history reconciliation, incomplete profile backfill/Phase 4 objects, two active admins without verified TOTP at the last checkpoint, and unactivated Phase 5–9 database objects.

**This report is an inspection record, not a production activation approval.** No production database or deployment state was changed while preparing it.
