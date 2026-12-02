# Phase 52 — Phase 4 Migration Reconciliation Manifest

**Project:** Hapn.info  
**Supabase project:** xeablvxtlxdwuiiawsgq  
**Branch reviewed:** main  
**Execution mode:** read-only production audit; no database writes performed

## Purpose

Record the exact Phase 4 source migrations, current production prerequisites, dependencies, and safe execution order before attempting any migration-history repair or schema deployment.

## Source migration inventory

| Order | Version / file | Source commit |
|---|---|---|
| 1 | `20261130190000_phase4_college_verification_student_profiles.sql` | `6620f0c8ed68a509289bb3abcb10587bcd3b6eef` |
| 2 | `20261130200000_phase4_finalize_student_verification.sql` | `943835e3eb0c8f74085a322fb81f4ba7cdf826d1` |
| 3 | `20261130210000_phase4_verification_request_cancellation_status.sql` | `42a862f3ce9bb6433da23c0e5321408bd4a11e60` |
| 4 | `20261130220000_phase4_atomic_email_verification_rate_limit.sql` | `8020d07e5fcd5335e45b1a5575294f92642be61c` |
| 5 | `20261201180000_phase4_public_student_profile_ids.sql` | `e5f468a3fca1d6472fd83b4f68e2863c8406f75d` |

## Production preflight findings

- `public.profiles` has only: `user_id,email,full_name,role,college_id,is_active,created_at,updated_at`.
- Production role check currently allows only `super_admin` and `college_admin`.
- Production `profile_college_role_check` currently allows only super-admin with null college and college-admin with non-null college.
- `admin_invitations`, `campus_members`, `campus_member_private`, `campus_posts`, `college_email_domains`, and `colleges` exist.
- `college_verification_requests` and `college_verification_tokens` do not exist.
- `campus_posts` currently has no `public_profile_id` or `public_avatar_path` columns.
- `get_public_campus_board_posts(uuid)` exists and is replaced by migration 5.
- Auth currently has `on_auth_user_created_campus_member` invoking the legacy `handle_campus_member_signup()`.
- `profile-avatars` Storage bucket is absent; migration 5 creates it and its policies.
- The named profile length/format constraints added by migration 1 were not present in the inspected production constraint list.
- Required source columns were confirmed on `admin_invitations`, `campus_members`, `campus_member_private`, and `campus_posts`.

## Intended dependency order

1. Recover exact migration provenance and reconcile the migration ledger without guessing equivalence.
2. Obtain and verify a restorable production backup / restore point.
3. Review any intervening production changes since this preflight.
4. Apply migration 1 only after the ledger/order issue is resolved; verify profile schema, constraints, backfill counts, RLS, and Auth triggers.
5. Apply migration 2; verify successful verification closes outstanding token/request paths.
6. Apply migration 3; verify cancelled status and both cancellation trigger functions.
7. Apply migration 4; verify token issuance/completion privileges, locking, throttling, and single-use behavior.
8. Apply migration 5; verify public profile privacy, Campus Board RPC signature/behavior, avatar Storage policies, and public-ID synchronization.
9. Run signup/login, backfill, college selection, verification, Campus Board, RLS, and concurrency regression tests.

## Migration-history blocker

The hosted migration ledger is materially out of sync with the repository migration files. The first Phase 4 migration version is earlier than the latest recorded production migration. A matching filename or nearby version is not proof that the same SQL was executed.

**Do not** use `db push --include-all`, manually insert migration ledger rows, force-replay migrations, or mark migrations applied based only on names. Exact SQL provenance must be established first.

## Review risks to re-check before deployment

- Confirm no partial Phase 4 objects or constraints were introduced after this snapshot.
- Reconfirm all migration 1 dependencies and data assumptions, especially admin invitation state and legacy Campus Board membership.
- Confirm the production `get_public_campus_board_posts(uuid)` definition and dependent callers before migration 5 replaces it.
- Review the public view's RLS/security behavior and Storage bucket/policies after creation.
- Confirm backup restore procedure and rollback plan; DDL/data backfills may not be safely reversible by a simple down migration.

## Execution status

**No production schema, data, trigger, policy, or migration-ledger writes were performed for Phase 52.** This document records the audit and is not evidence that Phase 4 is deployed.


## Deployment filename reconciliation (2026-12-02)

The original source filenames above are retained in this provenance table because their commit history is part of the source record. For an ordered future deployment after the verified hosted ledger head `20261130213826`, the first three unapplied Phase 4 files have been assigned execution versions `20261130213827`, `20261130213828`, and `20261130213829`. Their SQL bodies are copied unchanged from the corresponding original source commits. The remaining Phase 4 files retain versions `20261130220000` and `20261201180000`, which remain before Phase 19 avatar storage at `20261201190000`.

This is a repository-side ordering correction only. It does not change or repair the hosted ledger and does not establish a restorable backup. Production execution remains gated on the backup/restore proof and the separate Phase 3/MFA prerequisites.
