# Phase 16 — Phase 4 Production Preflight Package

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`

## Work completed

Created a reusable, read-only SQL preflight at:

`docs/phase16_phase4_production_preflight_read_only.sql`

It contains SELECT-only checks for:
1. Base table and column prerequisites for the Phase 4 migration.
2. Presence/absence of the Phase 4 verification tables and profile columns.
3. Exact live Auth trigger and function definitions.
4. Student-profile backfill candidate counts, with admin invitations excluded.
5. Existing Campus Board members, missing profiles and orphaned Auth references.
6. Phase 4 migration ledger labels.
7. Required helper-function signatures.

The file contains no DDL, DML, migration repair, function invocation with side effects, or deployment command. It is intended for a controlled pre-deployment review.

## Fresh production compatibility findings

Read-only checks confirm the production database has the Phase 4 base dependencies inspected so far:
- `profiles`, `campus_members`, `campus_member_private`
- `college_email_domains`, `admin_invitations`, `colleges`
- Helper functions `is_super_admin()`, `is_real_campus_user()`, `is_college_admin()`, `current_college_id()`
- Legacy `handle_campus_member_signup()` and `ensure_campus_member()`

The production `profiles` table remains the legacy eight-column schema. The Phase 4 columns are absent. The two Phase 4 verification tables are absent. The live Auth trigger still calls the old domain-gated signup function. These findings agree with Phase 12 and Phase 15.

The inspected base objects exist, but this is **not** a complete dependency certification. Constraints, policies, grants, triggers, storage bucket policies, function bodies, and all later follow-up migration dependencies still need exact comparison before activation.

## Migration ordering and safety

The relevant source chain is:

1. `20261130190000_phase4_college_verification_student_profiles.sql` — profile role/columns, safe backfill, profile guards, verification tables/RPCs, storage policies and Auth trigger replacement.
2. `20261130200000_phase4_finalize_student_verification.sql` — closes competing verification paths after successful verification.
3. `20261130210000_phase4_verification_request_cancellation_status.sql` — adds explicit cancellation status semantics.
4. `20261130220000_phase4_atomic_email_verification_rate_limit.sql` — atomic token issuance and rate limiting.
5. `20261201180000_phase4_public_student_profile_ids.sql` — opaque public profile IDs and privacy-safe public profile projection follow-up.

This is a source dependency order, not an instruction to push these versions. The hosted ledger currently reports no rows for the core Phase 4 migrations, and the broader migration history remains unresolved. A source migration's presence or an object-level match cannot establish which SQL body was applied historically.

## Backfill safety requirements

Before any production activation:
- Preserve the existing four admin profiles and their role/college relationships.
- Preview all student candidates and pending admin invitation exclusions.
- Preserve the 10 existing Campus Board member identities and their existing verification evidence.
- Confirm no duplicate `profiles.user_id`, duplicate normalized emails, or invalid college references.
- Run the student backfill idempotently and compare before/after counts.
- Verify personal-email Auth signup, email confirmation, college verification, manual review, and admin-invitation flows in a non-production environment.

## Status

**Phase 16 preflight package committed.** The live database was inspected read-only; no production rows, columns, constraints, triggers, policies, functions, storage objects, Auth settings, secrets, migration records or deployments were changed.

The SQL file is a review aid, not a migration. It has not been executed as one batch and has not been validated against a staging clone. Production Phase 4 activation remains blocked on historical migration provenance and a complete dependency review.
