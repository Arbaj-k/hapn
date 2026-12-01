# Phase 23 — Migration History Recovery & Phase 4 Staging Preparation

Date: 2026-12-01  
Project: Hapn.info  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Completed

### 1. Recovered Phase 4 source history
GitHub path history for the Phase 4 core migration contains 28 commits, from initial introduction `e48d832be99f34dc01d82c49507124f43d842738` to latest path revision `8c16e40d1760e6746a157ef6b1c8b25b0a817287`.

- Initial body blob: `e69d194ed35d9778bc8be3919253ec4e2529d1db`, 27,029 bytes.
- Current main body blob: `6620f0c8ed68a509289bb3abcb10587bcd3b6eef`, 32,813 bytes.
- History includes SQL syntax repairs, duplicate RPC removal, AAL2 restrictions for verification queue/reviews, college-switch invalidation, token validation and user binding, Campus Board privilege revocation, and primary Auth email preservation.
- The initial migration body is not interchangeable with the current corrected source.

This recovers source history, not a deployed SQL body. No Phase 4 migration version is present in the current hosted ledger.

### 2. Reconciled the Phase 4 chain
The current Phase 4 chain is five files:
1. `20261130190000_phase4_college_verification_student_profiles.sql`
2. `20261130200000_phase4_finalize_student_verification.sql`
3. `20261130210000_phase4_verification_request_cancellation_status.sql`
4. `20261130220000_phase4_atomic_email_verification_rate_limit.sql`
5. `20261201180000_phase4_public_student_profile_ids.sql`

The first four files already had explicit transaction boundaries. The public-ID follow-up did not. Added `BEGIN/COMMIT` to that migration so its DDL/data changes execute atomically. Source commit: `5fa661341be86160963f9983a86c3f49e79bf476`.

### 3. Production preflight reconfirmed (read-only)
- Hosted migration ledger: 69 rows in the current inventory.
- Exact Phase 4 version rows: 0 of 5.
- Legacy `profiles` table still has eight columns only.
- 14 non-anonymous Auth users; 10 have no profile.
- 4 existing admin profiles; 0 student profiles.
- Legacy email-domain-gating Auth trigger still active.
- Phase 4 verification tables and public profile view absent.
- Required base relations and helper functions queried for the core migration are present.
- Supabase branch list is empty.

The database was not changed.

### 4. Added staging preparation artifacts
- `docs/PHASE23_PHASE4_STAGING_VALIDATION_RUNBOOK_2026-12-01.md`
- `tests/phase23-phase4-migration-chain.test.cjs`

The runbook defines the exact apply order, data-preservation checks, Auth/signup behavior tests, verification token and AAL2 tests, public-profile privacy checks, rollback evidence, and production exit criteria.

### 5. Source assertions
Executed 21 focused source assertions in the tool runtime against the five current migration files. All 21 passed, covering:
- explicit transaction boundaries;
- profile-first signup trigger with no college-domain gating;
- no unverified Campus Board membership creation;
- idempotent profile provisioning;
- legacy Campus Board backfill linked to Auth users;
- anonymous and pending-admin-invitation exclusions;
- public view deferred until opaque public IDs exist;
- follow-up migration ordering and required objects.

The Node test file has not been run in a Node environment, and no GitHub Actions workflow run was returned for the final commits. No CI pass is claimed.

## Not performed

- No Supabase staging branch created (branch list remains empty; branch usage can incur ongoing charges).
- No production migration, trigger replacement, profile backfill, migration repair, ledger mutation, Auth setting, Storage change, Edge Function deployment, or production deployment.
- No normal `db push` because the global hosted migration history is still unreconciled.

## Current decision

**Phase 23 source recovery and staging preparation are complete. Staging execution is not complete.**

The Phase 4 source chain is now more auditable and the public-ID migration is atomic, but production signup still runs the legacy domain-gating trigger. Do not call Phase 4 live or production-ready until the complete migration chain is reconciled and the full five-file sequence passes on a disposable staging clone.
