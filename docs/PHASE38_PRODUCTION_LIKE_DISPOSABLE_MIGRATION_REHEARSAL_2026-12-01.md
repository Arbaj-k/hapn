# Phase 38 — Production-like Disposable Migration Rehearsal

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Scope: synthetic legacy schema/data fixture, disposable local Supabase Auth/Postgres/PostgREST, exact five Phase 4 migration files. No hosted Supabase writes.

## Purpose

Phase 37 reconstructed production dependencies and projected a 10-row legacy-member backfill, but did not execute it. Phase 38 adds a repeatable, production-like disposable rehearsal with synthetic fixtures for the observed legacy conditions.

## Fixture and assertions

- Starts from the existing Phase 31 legacy schema fixture.
- Adds eight more legacy Campus Members (ten total), three College Admin profiles (four admin profiles including the existing Super Admin), one ordinary Auth-only identity, and one pending admin-invitation identity.
- Adds a nullable-actor profile audit trigger to model the production audit side effect.
- Installs the old domain-gated Auth signup trigger before the migration, then checks that Phase 4 replaces it.
- Applies the five current Phase 4 migration files in the reviewed order.
- Asserts four admin profiles remain; ten existing Campus Members become verified student profiles; the generic Auth-only identity becomes an unverified student; the pending invite remains excluded; and all ten legacy Campus Member rows remain.
- Checks that eleven profile insert audit events are recorded.
- Replays the two backfill INSERT...ON CONFLICT statements and checks no additional profiles or audit rows are created.
- Creates a new personal-email Auth signup and checks it receives an unverified student profile without Campus Board membership.

## CI

Workflow: [Phase 38 Production-like Disposable Migration Rehearsal](https://github.com/Arbaj-k/hapn/actions/workflows/phase38-production-like-rehearsal.yml)

- Initial run: [46702192668](https://github.com/Arbaj-k/hapn/actions/runs/46702192668) — failed on the pre-correction assertion.
- Corrected harness run: [46702237581](https://github.com/Arbaj-k/hapn/actions/runs/46702237581) — failed.
- Final corrected run: [46703792070](https://github.com/Arbaj-k/hapn/actions/runs/46703792070) — **success**. All steps passed, including isolated Supabase startup, production-like fixture, exact Phase 4 chain, rehearsal assertions, and cleanup.

The final run above is the authoritative CI result.

## Limitations

This is a synthetic production-like fixture, not a clone of the hosted database. It does not reproduce every live column, constraint, index, policy, grant, dependent object, or row value. It does not validate backup restoration from a verified production snapshot. It does not establish historical applied-SQL provenance or migration-ledger reconciliation.

## Production decision

**NO-GO for production activation.** No production schema, data, migration ledger, Auth trigger, Edge Function, secrets, or settings were changed. The live migration chain remains unactivated pending verified historical provenance, a true production-equivalent staging/restore rehearsal, and explicit production change approval.
