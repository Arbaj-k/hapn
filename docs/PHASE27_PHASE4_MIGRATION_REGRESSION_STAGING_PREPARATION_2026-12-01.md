# Phase 27 — Automated Phase 4 Migration Regression & Staging Execution Preparation

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Objective

Prepare repeatable regression checks for the five Phase 4 student-profile and college-verification migrations, and document a safe isolated execution sequence. This phase does not activate the migrations in production.

## Changes committed

- `tests/phase4-migration-regression.test.cjs` — Node.js built-in assertion suite covering migration ordering/transaction boundaries, idempotent profile provisioning, admin-invitation exclusion, personal-email signup, email-confirmation provisioning, student self-update restrictions, protected fields, college-change invalidation, manual review/AAL2, private verification-table access, token expiry/consumption, atomic rate limiting, and opaque public student IDs.
- `.github/workflows/phase4-migration-regression.yml` — GitHub Actions workflow to run the Phase 4 regression suite and adjacent public-profile/header/college-selector regression tests on relevant pushes and pull requests.

No package installation or external test dependency was added.

## What this validates — and what it does not

The new Node suite is a source-level regression guard. It checks that security-critical SQL patterns and contracts remain present in the committed migration source. It is not a PostgreSQL execution test and cannot prove that the migrations apply cleanly against a complete Supabase schema, that trigger ordering is valid at runtime, or that concurrent Auth events behave correctly.

The GitHub Actions workflow completed successfully on 2026-12-01. Run: [Phase 4 migration regression #46682694398](https://github.com/Arbaj-k/hapn/actions/runs/46682694398), commit: `9d459fc5e5d823f778481f4b501f9f89949e4c48`. The Phase 4 source regression, public student profile privacy/linking, and college-selector regression steps all passed.

## Required disposable PostgreSQL / Supabase staging sequence

1. Recover the exact historical migration provenance and construct a clean database baseline from the repository's verified dependency migrations. Do not use the current incomplete production migration ledger as a migration replay plan.
2. Create an isolated, disposable database or staging branch only after its cost and lifecycle are known. Do not copy production personal data; use synthetic Auth users, colleges, domain mappings, campus members, admin invitations, and audit fixtures.
3. Apply the five Phase 4 migrations in timestamp order:
   - `20261130190000_phase4_college_verification_student_profiles.sql`
   - `20261130200000_phase4_finalize_student_verification.sql`
   - `20261130210000_phase4_verification_request_cancellation_status.sql`
   - `20261130220000_phase4_atomic_email_verification_rate_limit.sql`
   - `20261201180000_phase4_public_student_profile_ids.sql`
4. Verify rollback/atomicity by deliberately failing a disposable test transaction and confirming no partial migration objects remain.
5. Seed 10 synthetic existing Campus Board students, 4 synthetic admins, one pending admin invitation, and one fresh personal-email Auth user. Assert exactly one profile per eligible student, no admin role/college/active-state changes, and no student conversion for the pending invitation.
6. Replay Auth insert and email-confirmation events, including concurrent/retried calls. Assert no duplicate profiles or Campus Board membership rows.
7. Test student self-update and negative cases: own ordinary fields allowed; role, email, active state, college verification, roll number, public ID, and another user's row protected.
8. Test college change: old verification token consumed, pending manual request cancelled (not rejected), old Campus Board membership/private projection removed, and existing historical posts retained.
9. Test email verification: token hash only, 30-minute-class expiry boundary, single use, user/college binding, active domain mapping, fixed return-path allowlist, atomic per-user rate limit, and concurrent issue/complete attempts.
10. Test manual verification: confirmed Hapn login email required; active selected college required; assigned College Admin scope and live AAL2 required for review; anon and non-admin callers denied.
11. Test Campus Board entry and profile RPCs: only active verified student with active selected college may join; unverified, inactive, wrong-college, and admin actors denied.
12. Test public privacy: guest view returns opaque `public_id`, never Auth UUID, email, phone, roll number, college email, or private contact details. Verify post preview RPC grants only intended anon access and no authenticated execute.
13. Compare RLS policies, effective grants, SECURITY DEFINER function ACLs, trigger definitions, audit rows/actor attribution, and schema objects before/after.
14. Rehearse backup/restore and rollback on the disposable environment. Capture exact migration SQL checksums and execution logs as provenance artifacts.

## Current production gates (carried forward from Phase 26)

- Production still has the legacy eight-column `profiles` table and the legacy domain-gating Auth trigger.
- Phase 4 verification tables, public profile view, and required student schema are absent from production.
- Current snapshot: 14 non-anonymous Auth users, 4 existing admin profiles, 10 Auth users without profiles, and 10 Campus Board members eligible for the planned student-profile backfill.
- All five Phase 4 migration versions remain absent from the hosted ledger; historical applied-body provenance is unresolved.
- No disposable staging environment has been created. Branch creation was deferred because Supabase preview branches may incur recurring hourly charges.
- No production migration, migration-ledger repair, profile backfill, Auth-trigger replacement, storage creation, Auth setting change, or Edge Function deployment was performed.

## Phase 27 decision

**Regression source checks and CI are green; PostgreSQL/Supabase staging execution and production activation remain blocked.** Do not apply these migrations to production until the Phase 25 provenance issue is resolved and the complete chain passes isolated PostgreSQL/Supabase staging, including backfill, RLS, concurrency, and rollback checks.
