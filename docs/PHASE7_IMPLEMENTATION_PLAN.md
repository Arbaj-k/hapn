# Phase 7 — College Admin, Staff & Clubs

Status: implementation in progress on an isolated branch. Clubs schema, College Admin management UI, delegated Clubs staff access, invitation lifecycle, and student-facing Clubs discovery/join UI are implemented in the current branch. The latest completed CI run passed static smoke, PostgreSQL runtime, Edge Function typecheck, and Supabase Auth MFA runtime; its Chromium job exposed a test-fixture issue that has since been corrected. The corrected browser run on the latest head is pending. Broader delegated permissions and full end-to-end mail/MFA preview verification remain incomplete. No production migration, Edge Function deployment, Cloudflare change, merge, or production deployment.

## Goal

Extend Hapn's existing multi-college administration with safely delegated college staff access and a college-scoped Clubs directory/management workflow. Preserve the current College Admin dashboard, event submission review, Fests, inbox, verification, notifications, and existing UI language. Do not create a second College Admin login or broaden the Super Admin dashboard.

## Repository findings

- `profiles.role` currently permits only `super_admin` and `college_admin`; `college_admin` requires a college assignment.
- `js/auth.js` enforces the College Admin role, active profile, assigned active college, and AAL2 before showing the existing admin UI.
- Existing College Admin workflows include event CRUD, college-scoped Fests, college-scoped event submission review, and existing inbox/verification/notification pages.
- Fests already use `college_id` and college-scoped RLS.
- No dedicated college staff membership/permission system or Clubs tables/pages were found in the current `main` tree.
- The Phase 5 follow-up PR #164 remains open. Phase 7 is isolated on its own branch and must not overwrite that work.

## Proposed work packages

### 7.1 Delegated College Staff access
- Add a distinct college-staff membership model rather than adding `college_staff` to `profiles.role`. This keeps `CE.auth.requireAdmin()` and Super Admin / College Admin authentication boundaries intact.
- Support college-scoped staff invitations, activation, suspension, and revocation with expiry and one-time token verification.
- Use an explicit permission allowlist. The only currently approved delegated permission is `clubs_manage`; event review, Campus Board moderation, inbox response, and Fests remain unavailable to delegated staff until separately approved and implemented.
- Staff can never manage College Admin accounts, invite other staff, change college ownership, access other colleges, use Super Admin controls, or change role/permission grants unless a narrowly defined permission is explicitly approved.
- Every staff operation is authorized by database RLS/RPC or a protected Edge Function. Hiding buttons is not authorization.
- Keep MFA/live-session requirements for privileged staff actions consistent with existing admin security controls; do not silently weaken the current AAL2 gate.

### 7.2 Clubs data and lifecycle
- Create college-owned clubs with validated names/slugs, descriptions, category, optional logo, lifecycle status, and timestamps.
- Add club membership with explicit states and scoped roles (member, officer, club lead); one user cannot gain cross-college membership by changing a client-supplied college ID.
- Define a clear review/approval path controlled by the owning College Admin or a staff account with the specific club-management permission.
- Keep club ownership and membership college scope immutable through ordinary client updates.
- Add audit events for club creation, approval/suspension, membership-role changes, and staff permission lifecycle. Never audit invite tokens or private message content.
- Public discovery exposes only approved/published clubs and safe public fields. Private membership/contact data remains restricted.
- Do not add club event registration/attendance in this phase; that belongs to the later event registration/QR roadmap phases.

### 7.3 Existing College Admin UI integration
- Add staff and clubs sections to the existing College Admin experience using the current Hapn admin styling.
- Provide accessible invite/manage dialogs, clear empty/loading/error states, confirmation for suspension/removal, and responsive layouts.
- Preserve existing event, fest, inbox, verification, and notification links and behavior.

### 7.4 Tests and review
- PostgreSQL runtime tests for RLS, role boundaries, cross-college isolation, invitation expiry/replay, membership constraints, and audit immutability.
- Browser smoke tests for College Admin staff management and Clubs workflows, including keyboard/mobile behavior.
- Static tests for migration/function grants and no exposure of service-role secrets.
- Edge Function typecheck and existing Phase 3–6 regression suites.
- Review migration ordering against the unapplied production migration queue before any activation. Do not apply migrations to production in this phase.

## Security and compatibility invariants

- Existing College Admin authentication and AAL2 checks remain intact.
- Staff membership is not a Super Admin or College Admin profile role.
- Every staff and club record is tenant-scoped by database-enforced college identity, not a client-supplied filter alone.
- No cross-college data leakage; no access to student PII beyond what a specific permission requires.
- Existing users, event records, Fests, clubs (if any external data appears during implementation), and historical records must be preserved.
- No paid resources/services.
- No production database writes/migrations, Edge Function deployment, Cloudflare changes, secret changes, merge, or deployment without explicit approval.

## Implementation progress

- Added college-scoped staff and invitation tables with a strict initial permission allowlist (`clubs_manage`). These tables are not directly writable from browser roles; a secure invite/accept/revoke workflow and management UI still need implementation.
- Added Clubs and club membership schema with college-scoped RLS, public reads restricted to approved clubs, self-service pending membership requests, and audit logging for club lifecycle changes.
- Added the first College Admin Clubs page and dashboard entry. It supports college-scoped create, edit, status changes, and deletion using the existing authenticated Supabase client; database RLS remains the authority for access.
- Added membership request review in the same page: College Admin can approve/remove requests and assign member/officer/lead roles. Membership lifecycle changes are audited without writing student IDs into the audit payload.
- Added DB guards preventing a club's college or creator from being reassigned, and limited student join requests to approved clubs in their own college.
- Added follow-up migration `20261130280000_phase7_club_membership_rejections.sql` with an explicit `rejected` membership state, and included it in PostgreSQL/static smoke coverage.
- Added follow-up migration `20261130270000_phase7_verified_student_club_join_requests.sql`: the database now requires an active student profile with `college_email_verified=true` before accepting a club join request. A scoped SECURITY DEFINER helper checks the profile without granting browser SELECT access to profile rows. PostgreSQL runtime coverage includes a selected-but-unverified student rejection.
- Runtime-driven hardening: club and membership management policies now verify the actual active `college_admin` role (not just a profile college ID), while delegated staff scope is resolved through SECURITY DEFINER helpers so private staff tables need no browser SELECT grants. Ordinary students cannot approve themselves or administer clubs.
- Added static security smoke checks and wired them into the multi-college CI workflow.
- Added an isolated PostgreSQL runtime fixture for approved-only public discovery, tenant isolation, creator/college immutability, same-college join requests, membership approval/roles, staff-table privilege boundaries, ordinary-student privilege denial, delegated staff permission checks, and audit evidence. CI runs it in a separate disposable database.
- Added a Chromium smoke test for College Admin club creation and membership approval; wired it into the existing browser CI job.
- Added a College Admin staff-access panel to the existing Clubs page: email invitation, recent invitation list, cancel invitation, suspend/reactivate, and permanent revoke controls. Staff management remains separate from `profiles.role`.
- Added `/clubs/` for student-facing discovery of approved clubs at the selected/assigned college, with search/category filters and authenticated pending membership requests. College Admins and delegated Clubs staff can explicitly approve or reject pending requests; students see a clear declined state. Join controls are limited to active student profiles and the assigned college; the database RLS policy remains authoritative. Added Clubs navigation links on the homepage and Events footer.
- Added a Chromium browser flow for student Clubs discovery and join requests, and included `js/clubs.js` in CI syntax checks.
- Added a protected `college-staff` Edge Function. It validates the authenticated user, requires AAL2 for invitation issuance, generates 256-bit one-time tokens, stores only SHA-256 digests through database RPCs, sends a 7-day Resend invitation, and revokes the pending invitation if delivery fails. Acceptance is bound to the signed-in verified Auth email and is consumed atomically with membership activation.
- Added database RPCs for college-scoped invitation issuance/listing/revocation and staff status lifecycle. Management RPCs require an active College Admin and a live AAL2 session; invitation issuance is capped at 10 per college per hour.
- Added a staff invitation acceptance page and MFA route. Delegated Clubs access is granted only after the staff member has an active membership and a live AAL2 session; database policies enforce that check as well as college scope.
- CI now includes syntax/type checks for the new acceptance client and Edge Function, and static/PostgreSQL/Chromium coverage is being extended for the invitation lifecycle. CI must pass on the final PR head before this phase can be considered merge-ready.
- Still not implemented: delegated staff access to event review/Campus Board/inbox/Fests; broader permission assignment beyond the initial `clubs_manage` allowlist (not yet approved); and final end-to-end verification of the complete invitation email + MFA journey in a deployed preview. The latest corrected Chromium test and all CI jobs must pass on the final PR head before merge review. Do not treat Phase 7 as complete.

## Current phase branch

- Branch: `phase7-college-admin-staff-clubs`
- Base: `main` at Phase 6 merge commit `84e68da18ce08a2bbb1d0ac8d26a09c87cf4084b`
- This plan is an initial design checkpoint, not a claim that Phase 7 features are implemented.
