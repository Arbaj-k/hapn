# Phase 31 — Real Supabase Auth + Hapn Phase 4 End-to-End Integration

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`

## Result

**PASS — the isolated Supabase Local Stack successfully applied all five exact Phase 4 migrations and passed the GoTrue + PostgREST + PostgreSQL end-to-end test.**

- GitHub Actions: [Run #46687522010](https://github.com/Arbaj-k/hapn/actions/runs/46687522010)
- Tested commit: `379ad79834351af0d177a0c047399999aef64f72`
- Supabase CLI: `3.1.0`
- Isolated local project: `hapn-phase30-auth-api`
- PostgreSQL/Auth/PostgREST ran in disposable GitHub Actions containers.
- No hosted Supabase credentials were used.

## What was integrated

The workflow starts the actual local Supabase services, creates a minimal disposable legacy Hapn dependency schema without replacing Supabase-managed `auth` objects, then applies the five repository Phase 4 migration files in timestamp order:

1. `20261130190000_phase4_college_verification_student_profiles.sql`
2. `20261130200000_phase4_finalize_student_verification.sql`
3. `20261130210000_phase4_verification_request_cancellation_status.sql`
4. `20261130220000_phase4_atomic_email_verification_rate_limit.sql`
5. `20261201180000_phase4_public_student_profile_ids.sql`

The Phase 4 migrations are deliberately applied manually after local stack startup and after the legacy dependency fixture is created. This avoids the Supabase CLI automatically applying unrelated legacy Hapn migrations whose prerequisites are not part of this isolated test.

## Verified end-to-end

1. A new student account is created through the real local GoTrue `/auth/v1/signup` API using a personal email address.
2. The Phase 4 trigger provisions exactly the student profile row in Supabase-managed PostgreSQL `auth.users`.
3. The profile is readable through PostgREST with the real GoTrue-issued user JWT.
4. The student can update their selected college through PostgREST under the student self-update policy.
5. A student cannot self-assert `college_email_verified` or `verified_campus_badge`; the protected-field update is rejected.
6. A valid SHA-256 token hash is issued and consumed through the Phase 4 database verification functions.
7. The profile is marked college-verified with the `email_domain` method.
8. Campus Board membership is created for the verified college.
9. The resulting verified profile is readable again through PostgREST using the same Auth session.
10. Existing legacy Campus Board members are preserved and backfilled by the migrations.

The successful workflow log records:

`Phase 31 Supabase Auth + PostgREST + Phase 4 integration passed: GoTrue signup, Auth-trigger profile provisioning, student RLS read/update, protected-field rejection, token issue/consume, college verification, and Campus Board membership.`

## Harness corrections found during execution

- The first run showed that copying all legacy migrations into the local Supabase project caused unrelated event migrations to auto-run before their dependencies existed. The workflow was corrected to keep the local migration directory empty during startup.
- The next run showed that the Phase 4 SQL needs the legacy Hapn dependency fixture created first. The workflow now creates that fixture against the real Supabase-managed Auth schema, then applies only the five Phase 4 migrations.
- The final run passed all workflow steps, including stack startup and clean shutdown.

## Explicit limitations

This is a strong isolated integration gate, but it is not production activation and does not prove every external service path.

- Local email confirmation was disabled for this session-lifecycle test. Confirmation email delivery and confirmation-link exchange remain untested here.
- The college verification token functions were exercised through the disposable database connection, not through a deployed Edge Function and Resend email delivery.
- Manual College Admin AAL2 review was covered by the separate Phase 28/29 PostgreSQL runtime suite, not this Phase 31 API test.
- The fixture contains only the legacy Hapn tables and helper functions needed by Phase 4; it is not a clone of the entire production schema.
- The test does not establish that production migration history is reconciled or that production has the Phase 4 objects.

A non-blocking Supabase CLI deprecation warning remains for the email signup config key in the shared local Auth config.

## Production safety

No production database migration, profile backfill, Auth setting, secret, Storage bucket, Edge Function, or user record was changed. The hosted migration ledger mismatch and missing Phase 4 objects remain a separate production-readiness blocker.

## Decision

**Phase 31 integration gate: PASS.** The next safe gate is Phase 32 — real email-confirmation lifecycle and Edge Function integration with a local mail catcher, followed by full production migration provenance and staging validation.