# Phase 7–9 production activation runbook

Status: Phases 7, 8 and 9 are merged into `main` (PRs #186, #189 and #193). All implementation CI passed. **None of these phase migrations has been activated in the hosted production database.** This document is a controlled checklist, not approval to make production changes.

## Non-negotiable safety boundary

- Do not apply migrations, change production data, deploy Edge Functions, change secrets, alter Cloudflare, or enable feature entry points without separate explicit approval.
- Do not use `migration repair`, `--include-all`, manual migration-history edits, or blind renaming to get past a mismatch.
- Do not delete or rewrite existing users, events, registrations, clubs, membership records, or attendance evidence as part of activation.
- Do not broaden delegated staff permissions. The only approved delegated permission remains `clubs_manage`. Staff do not receive Event Review, Campus Board moderation, Inbox, Fests, attendance, College Admin management, or Super Admin access.
- No paid resources or services.

## Hard prerequisites before any Phase 7–9 migration

1. **Resolve the complete hosted migration history.** The latest inspected snapshot had 68 hosted migration rows and 83 SQL files in `main`. That is not a safe basis for pushing. Review the exact full output of `supabase migration list --linked` and `supabase db push --dry-run` from a trusted local checkout linked to project `xeablvxtlxdwuiiawsgq`. Reconcile every unmatched legacy migration against its original SQL and live schema. Stop on any unexpected, duplicate, missing, or out-of-order migration.
2. **Activate prerequisites in dependency order.** Phase 3 AAL2/live-session helpers and Phase 4 student verification/profile fields must be present and tested before these phases. The latest read-only MFA check found zero verified factors for all four active admin profiles. Each active admin must enroll an authenticator, sign out/in, and prove a live AAL2 session before Phase 3 guarded writes are activated.
3. **Complete Phase 4 first.** Its profile fields and verification workflow are prerequisites for verified-student club requests, event registration, and QR attendance. The latest read-only preflight found nine Campus Board member accounts needing student profile backfill and no cross-user email collisions. Re-run the preflight immediately before activation.
4. **Back up and prove recovery.** Confirm a current managed backup, an owner-approved maintenance window, and a tested restore procedure. Do not proceed on the assumption that a backup exists or is restorable.
5. **Review the exact migration chain.** The phase-specific migration order is below, but it is not permission to selectively push these files around unresolved earlier migrations. Apply only the complete, reviewed pending queue in the order confirmed by the dry-run.

## Migration order

### Phase 7 — staff and Clubs

1. `20261130250000_phase7_college_staff_and_clubs.sql`
2. `20261130260000_phase7_staff_invitation_management.sql`
3. `20261130270000_phase7_verified_student_club_join_requests.sql`
4. `20261130280000_phase7_club_membership_rejections.sql`

The join-request workflow uses the `club_memberships` table and its `pending` / `active` / `rejected` / `left` / `removed` states; it does not create a separate `club_join_requests` table.

### Phase 8 — first-party event registration

5. `20261130290000_phase8_event_registration.sql`

Legacy events default to `registration_mode='external'`. Do not bulk-switch existing events to internal registration.

### Phase 9 — QR attendance and analytics

6. `20261130300000_phase9_qr_attendance.sql`

This migration installs the `pgcrypto` extension in the `extensions` schema if needed. Confirm the intended extension policy and schema ownership in the dry-run/review before applying it.

## Edge Function and secret gate

Phase 7 adds the `college-staff` Edge Function. Its current source reads these configured secrets:

- `RESEND_API_KEY`
- `RESEND_FROM_EMAIL` (must be a verified Resend sender/domain)
- `HAPN_SITE_URL` (defaults to `https://hapn.info`)

The Supabase runtime supplies `SUPABASE_URL` and `SUPABASE_ANON_KEY`. The function uses the signed-in user's bearer token for Auth and its scoped RPC calls; the current source does not require the service-role key.

Before deployment, verify secret *names and presence* in the intended Supabase project without printing values, verify the sender/domain, and deliver an invitation to a controlled test mailbox. Deploy only after the Phase 7 database migration succeeds. Use the normal JWT-verifying deployment; never pass `--no-verify-jwt`. If email delivery is not ready, keep staff invitations unavailable rather than claiming they work.

Phase 8 and Phase 9 do not add a new Edge Function in these migrations.

## Controlled activation sequence

After the full migration dry-run has been reviewed and production activation is explicitly approved:

1. Apply the complete reviewed pending migration queue in its exact dry-run order. Do not cherry-pick the six phase migrations if earlier prerequisites or unrelated pending migrations remain.
2. Verify Phase 7 tables, RLS policies, RPC grants, and the `clubs_manage` permission allowlist before deploying the function.
3. Confirm all four active admins have verified MFA and a current AAL2 session. Verify College Admin college scope and staff permissions are enforced in PostgreSQL, not only in the UI.
4. Configure the Resend secrets and verified sender, then deploy `college-staff`. Run invitation create, email delivery, accept, expiry, replay, revoke, and suspension tests using controlled accounts.
5. Verify Clubs discovery shows only published/approved public fields. Confirm only active verified students assigned to the same college can request membership; verify rejection and re-request behavior.
6. Verify Phase 8 leaves all existing events on external registration. For a controlled internal event, test capacity, duplicate registration, cancellation/re-registration, deadline enforcement, unpublished event denial, college isolation, and the College Admin roster.
7. Verify Phase 9 only opens attendance for eligible internal-registration events. Test QR expiry/rotation, replay denial, duplicate check-in denial, cancellation after check-in denial, session closure, event unpublish/visibility changes, student self-only attendance, and College Admin college scope.
8. Verify PWA install/update/offline behavior. Confirm no private registration, attendance, admin, Auth, or Supabase API responses enter service-worker caches.
9. Re-test existing Hapn login, Google callback, Campus Board, Anonchat, Events, Fests, College Admin, Super Admin, push notifications, and mobile layouts.

## Rollback and stop conditions

- Prefer a reviewed forward fix. Do not drop new tables, constraints, audit records, registration history, or attendance history as an automatic rollback.
- If invitation email delivery fails, disable the `college-staff` invitation entry point or restore the previous function version; inspect and reconcile any issued pending invitation before retrying.
- If a phase fails acceptance checks, stop activation at that phase. Do not expose later-phase UI or enable related event settings.
- Do not delete test or existing production rows to make capacity, uniqueness, or RLS checks pass.
- Stop on any unexpected cross-college visibility, missing audit evidence, admin lockout, data mutation outside the approved test records, or private data in PWA caches.

## Read-only preflight

Run the companion SQL file `supabase/preflight/phase7-9-production-readiness.sql` against the intended project immediately before the approved activation. It performs SELECT-only checks; it is not a migration dry-run and does not replace the Supabase CLI migration review.
