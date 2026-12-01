# Phase 4 student profile provisioning recovery

Date: 2026-12-02

## Production diagnosis (read-only)

The production `public.profiles` table currently permits only `super_admin` and `college_admin`. It has no student verification/profile columns. The existing `handle_campus_member_signup()` trigger is the legacy domain-gated implementation: it only creates a `campus_members` row and does not create a student profile.

Read-only production counts at implementation time:

- Auth users: 112 total; 98 anonymous; 14 non-anonymous with email (14 confirmed).
- Profiles: 4 active admin profiles (3 College Admin, 1 Super Admin); zero student profiles.
- Campus members without a corresponding profile: 10.
- Active pending admin invitations: 0.

This explains why OAuth can establish a valid Auth session and then `/connect/` fails at the student-profile lookup.

## Changes in this PR

- Adds `20261202010000_phase4_student_profile_provisioning_recovery.sql`.
- Expands the profile role check to allow `student` without weakening the two admin role/college invariants.
- Adds the Phase 4 student profile fields with safe defaults; college verification defaults to false.
- Backfills existing `campus_members` into student profiles as verified because those rows were created only after the legacy approved-domain check. The insert is keyed by `user_id` and uses `ON CONFLICT DO NOTHING`; it never overwrites an existing admin profile.
- Backfills other non-anonymous Auth users with an unverified student profile, excluding existing profiles and active pending admin invitations. Anonymous chat identities are excluded.
- Replaces the legacy Auth signup trigger with idempotent server-side student profile provisioning on Auth insert and email confirmation. A client cannot choose its own role or verification state.
- Allows students to update their own ordinary profile fields while keeping role, active status, login email, and verification fields protected. Changing college resets verification and deletes the old campus membership/private projection.
- Updates `/connect/` to distinguish a profile lookup/network error from a missing profile and an inactive/non-student account. It no longer tells a user to sign in again when the session is still valid.
- Adds a focused regression test for provisioning and error classification.

## College verification remains separate

A newly provisioned student starts with `college_email_verified=false` and `verified_campus_badge=false`. Selecting a college does not verify the student. Only the existing Phase 4 college-domain email verification or assigned College Admin review can grant campus verification. Existing legacy `campus_members` rows retain verified status during backfill.

## Required deployment order / blocker

This is a source-code and migration commit only. It has **not** been applied to production. The hosted migration ledger has an existing duplicate migration name and 42 unmatched hosted rows against current `main`; do not run `db push --include-all`, manually replay the Phase 4 chain, or mark migrations applied until that history is reconciled.

Before production application:
1. Reconcile the hosted migration ledger and confirm this recovery migration is the next valid migration.
2. Review the migration against the current live schema snapshot.
3. Apply it once through the approved migration workflow.
4. Verify the 10 existing campus-member profiles were created as verified students, admin profile rows remained unchanged, and anonymous users remained without student profiles.
5. Test a fresh email signup and Google OAuth signup: Auth session -> student profile -> unverified profile page -> college verification -> `ensure_campus_member()` -> Campus Board.
6. Test duplicate Auth callback/confirmation delivery and repeated backfill; no duplicate or role overwrite is allowed.

## Test status

The static regression test is included at `tests/phase4-profile-provisioning-recovery.test.cjs`. A production end-to-end test cannot pass until the migration is safely applied and the Phase 4 verification dependencies are active. No production database changes were made by this PR.
