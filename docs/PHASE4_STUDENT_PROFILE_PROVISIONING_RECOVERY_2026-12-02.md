# Phase 4 student profile provisioning recovery

Date: 2026-12-01

## Production diagnosis (read-only)

The production `public.profiles` table currently permits only `super_admin` and `college_admin`. It has no student verification/profile columns. The existing `handle_campus_member_signup()` trigger is the legacy domain-gated implementation: it only creates a `campus_members` row and does not create a student profile.

Read-only production counts at implementation time:

- Auth users: 112 total; 98 anonymous; 14 non-anonymous with email (14 confirmed).
- Profiles: 4 active admin profiles (3 College Admin, 1 Super Admin); zero student profiles.
- Campus members without a corresponding profile: 10.
- Active pending admin invitations: 0.

This explains why OAuth can establish a valid Auth session and then `/connect/` fails at the student-profile lookup.

## Canonical implementation already in the repository

The complete Phase 4 implementation is already present on `main` in the canonical migration chain; adding a second partial migration would create competing schema definitions and is intentionally avoided:

1. `20261130190000_phase4_college_verification_student_profiles.sql`
   - Allows the `student` role while preserving Super Admin and College Admin invariants.
   - Adds student profile and college-verification fields.
   - Backfills legacy `campus_members` as verified students.
   - Backfills other non-anonymous Auth users as unverified students; excludes existing profiles and pending admin invitations.
   - Replaces legacy domain-gated Auth signup with idempotent server-side profile provisioning on Auth insert and email confirmation.
   - Protects privileged/verification fields and separates ordinary student profile edits.
   - Keeps college verification separate from Hapn account creation.
2. `20261130200000_phase4_finalize_student_verification.sql`
3. `20261130210000_phase4_verification_request_cancellation_status.sql`
4. `20261130220000_phase4_atomic_email_verification_rate_limit.sql`
5. `20261201180000_phase4_public_student_profile_ids.sql`

Production does not have these Phase 4 objects or migration versions. A fresh read-only preflight confirms: `profiles` still has only the eight legacy columns; its role check allows only `super_admin` and `college_admin`; only the legacy `on_auth_user_created_campus_member` trigger exists; verification request/token tables, `public_profiles`, and the `profile-avatars` bucket are absent. There are 10 Campus Board members, zero student profiles, and all 10 members lack a matching profile. The canonical migration backfills them using `ON CONFLICT (user_id) DO NOTHING`, preserving admin rows and existing profiles.

## Changes in this PR

- Updates `/connect/` to distinguish a profile lookup/network error from a missing profile and an inactive/non-student account. It no longer tells a user to sign in again when the session is still valid.
- Adds a focused regression test for the canonical migration's idempotent backfill, signup trigger, verification separation, and the corrected UI error classification.
- Documents the production migration reconciliation and required validation sequence.

## College verification remains separate

A newly provisioned student starts with `college_email_verified=false` and `verified_campus_badge=false`. Selecting a college does not verify the student. Only the Phase 4 college-domain email verification or assigned College Admin review can grant campus verification. Existing legacy `campus_members` rows retain verified status during backfill because they were created only after the legacy approved-domain check.

## Required deployment order / blocker

This PR contains source/test/docs changes only. It has **not** been applied to production. The hosted migration ledger currently contains 69 rows and 68 distinct names, including the duplicate `remove_fest_activity_limit`. Against 87 current migration files, only one row has an exact version-plus-filename match; 26 more rows have a same-name candidate at a different version, and 42 hosted rows have no same-name file in current `main`. A same-name candidate is not proof of identical SQL. The ledger does not expose SQL bodies, so these 42 entries and the 26 candidates require historical source recovery and exact SQL-body comparison before any repair. Do not run `db push --include-all`, manually replay migrations, or mark migrations applied until that work is complete.

Before production application:
1. Reconcile the hosted migration ledger against the canonical migration source and exact SQL bodies.
2. Confirm the Phase 4 sequence is safe against the live schema and apply the canonical Phase 4 migrations once, in dependency order.
3. Verify the 10 existing campus-member profiles were created as verified students, admin profile rows remained unchanged, and anonymous users remained without student profiles.
4. Test fresh email signup and Google OAuth signup: Auth session -> student profile -> unverified profile page -> college verification -> `ensure_campus_member()` -> Campus Board.
5. Test duplicate Auth callback/confirmation delivery and rerun-safe profile backfill; no duplicate profile or role overwrite is allowed.

## Test status

The static regression test is included at `tests/phase4-profile-provisioning-recovery.test.cjs`. The PR's latest CI run (`46651351388`) completed successfully: edge-function typecheck, PostgreSQL MFA runtime, smoke checks, admin-MFA browser runtime, and Supabase Auth MFA runtime all passed. These checks do not substitute for production Phase 4 end-to-end validation. A production signup/OAuth/college-verification/Campus Board test cannot pass until the canonical migration chain is safely applied and the Phase 4 verification dependencies are active. No production database changes were made by this PR.
