# Phase 37 — Production Dependency Reconstruction & Backfill Simulation

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`
Scope: read-only production catalog queries and source migration review. No writes or migrations.

## Decision

**NO-GO for production activation.** The live schema has most legacy Phase 4 prerequisites, and a count-only backfill preview can be reconstructed. However, this is not a safe substitute for a production-equivalent staging rehearsal or missing migration deployment provenance.

## Dependency inventory (live)

Present:
- `profiles`
- `campus_members`
- `campus_member_private`
- `colleges`
- `college_email_domains`
- `admin_invitations`
- `campus_posts`
- `campus_post_reports`
- `admin_audit_log`

Absent:
- `college_verification_requests`
- `college_verification_tokens`

Counts:
- Active colleges: 3
- Active college email domains: 3
- Campus members: 10
- Campus members without matching Auth identity: 0
- Duplicate Campus Member user IDs: 0
- Profiles: 4

## Backfill simulation — count-only

The current Phase 4 core migration inserts existing `campus_members` first, preserving their existing Campus Board membership as verified student profiles. It then inserts remaining eligible Auth users as unverified student profiles, excluding pending unexpired admin invitations.

Fresh read-only preview:
- Non-anonymous Auth identities without profiles: **10**
- Those 10 already have a matching `campus_members` row: **10**
- Unprofiled Auth identities without a Campus Member row: **0**
- Pending admin invitation exclusions: **0**
- Orphaned Campus Member rows: **0**

**Expected migration effect, if the exact current migration is approved and all prerequisites remain unchanged:** the first legacy-member insert would create 10 student profiles with the existing college membership and legacy verification state preserved; the second generic Auth backfill would then create 0 additional rows. This is a count-only projection, not an executed dry run. The migration also replaces the legacy signup handler so new personal-email accounts can receive unverified student profiles rather than being rejected for an unapproved campus email domain.

Do not manually insert these rows. The migration's transactional ordering, conflict handling, invitation exclusion, and trigger behavior must be preserved.

## Trigger, policy and constraint findings

- Auth trigger `on_auth_user_created_campus_member` is enabled and invokes `handle_campus_member_signup()`.
- The live handler still requires an active college email domain and inserts into `campus_members`; it does not provision a normal student profile.
- `profiles` currently has only the enabled `profiles_security_audit` trigger, invoking `capture_admin_security_audit()`.
- The audit log table exists. Its `actor_user_id` column is nullable, so a migration-time profile insert can be logged without a signed-in actor; inserts are recorded as profile audit events.
- Current profile role constraints permit only `super_admin` and `college_admin`; the Phase 4 core migration must replace these constraints before student backfill.
- Current profile RLS policies are admin/self-read policies; the Phase 4 migration must add the student update policy and field guard.
- `campus_members` and `campus_member_private` have the expected legacy relations/columns required by the Phase 4 core migration.

## Migration order and dependencies

The source chain must run in this exact order, within the reviewed migration framework:

1. `20261130190000_phase4_college_verification_student_profiles.sql` — expands profile roles/columns, backfills existing Campus Members and remaining eligible Auth users, replaces signup trigger/function, creates verification request/token schema and RPCs, and tightens Campus Board membership writes.
2. `20261130200000_phase4_finalize_student_verification.sql` — adds finalization behavior and depends on the token/request tables created in step 1.
3. `20261130210000_phase4_verification_request_cancellation_status.sql` — extends request status and updates cancellation/finalization functions; depends on the request table from step 1 and trigger/function from step 2.
4. `20261130220000_phase4_atomic_email_verification_rate_limit.sql` — hardens token issuance/consumption and depends on the token table and profile/college/domain relationships from step 1.
5. `20261201180000_phase4_public_student_profile_ids.sql` — adds opaque public IDs and public profile/post references; depends on Phase 4 profile columns and Campus Board post relations.

All five current source files have explicit transaction boundaries. This source-level observation does not establish what was deployed to the hosted database.

## Material risks still open

1. **No staging clone/restore rehearsal:** catalog presence and row counts do not validate every column type, FK, unique index, RLS policy, grant, dependent view, or function signature.
2. **Applied-body provenance unresolved:** hosted migration ledger does not contain any of the five Phase 4 versions; exact historical production SQL execution cannot be established.
3. **Legacy Auth trigger is still live:** until the first migration commits, normal personal-email signups may continue to fail under the old handler.
4. **Legacy Campus Member verification preservation:** the migration intentionally treats existing Campus Member rows as previously verified. This is consistent with the old domain-gated flow, but the provenance/quality of those legacy memberships must be accepted by the product owner.
5. **Backfill preview is not a dry run:** counts can change between audit and activation; recheck inside the approved migration window and compare before/after counts.
6. **Admin audit side effect:** the current profile audit trigger records each backfilled profile insert. Preserve this expected audit trail and verify storage/retention capacity before a large backfill (the current preview is 10 rows).

## Safe execution checklist

- Obtain deployment artifact / SQL Editor export proving historical migration application, or formally resolve the historical ledger mismatch with a reviewed recovery plan.
- Create a disposable production-equivalent database from a verified schema/data-safe snapshot.
- Apply the exact five current files in order and run the complete Phase 28–35 regression suite.
- Verify the 4 existing admin rows remain unchanged; verify 10 legacy Campus Member identities become student profiles; verify no duplicates and no pending invitations are converted.
- Verify new personal-email signup provisions an unverified student profile and does not create Campus Board membership until college verification.
- Verify legacy verified students retain the expected membership, token lifecycle is atomic and single-use, and public profile views expose opaque IDs only.
- Compare RLS, grants, triggers, functions, views, constraints and row counts before/after; rehearse restore.
- Obtain explicit production change approval before any hosted write.

## Production safety

Only read-only SQL catalog/count queries and GitHub source reads were performed. No production rows, schema, migration ledger, Auth trigger, Edge Function, secrets, settings or notifications were changed.
