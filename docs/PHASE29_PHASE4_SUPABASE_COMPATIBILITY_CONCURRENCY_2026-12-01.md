# Phase 29 — Supabase Dependency Compatibility & Concurrent Auth/Verification Testing

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project reference: `xeablvxtlxdwuiiawsgq`

## Result

**PASS — the Phase 4 disposable PostgreSQL runtime suite and the new multi-session concurrency suite both passed in GitHub Actions.**

- Workflow: [Phase 4 PostgreSQL runtime simulation #46685777753](https://github.com/Arbaj-k/hapn/actions/runs/46685777753)
- Tested workflow commit: `a2e215ef79347833f4ff98d628c5a5592c82f86d`
- Database service: PostgreSQL 16
- Both the baseline migration/runtime step and the concurrency step completed successfully.

## What was added

- `tests/phase4-postgres-concurrency.sh`: creates fresh synthetic Auth users and drives concurrent SQL transactions through independent `psql` sessions.
- `.github/workflows/phase4-postgres-runtime.yml`: runs the concurrency harness immediately after the five exact Phase 4 migrations and baseline runtime scenarios.
- The workflow path filter now includes the concurrency test script.

## Verified scenarios

1. **Migration/dependency application:** the five Phase 4 migrations apply in timestamp order against the disposable PostgreSQL 16 service using the fixture's Auth, session-claim, storage-schema, role and legacy Hapn dependency shims.
2. **Atomic hourly issuance limit:** a synthetic student begins with two recent token rows. Two independent PostgreSQL sessions request a token at the same time. Exactly one returns `true` (the third allowed request) and the other returns `false` (hourly limit reached).
3. **Concurrent single-use completion:** two independent sessions attempt to complete the same valid token. Exactly one reports success and one is rejected after the token is consumed.
4. **Post-race integrity:** the completion race leaves the profile college-verified and creates exactly one Campus Board membership.
5. **Baseline security and lifecycle suite:** backfill, admin preservation, invitation exclusion, personal-email signup, idempotent provisioning, token verification, AAL2 manual review, college-switch invalidation, RLS/protected fields and opaque public profile IDs continue to pass.

The successful CI log contains both:
- `Phase 4 PostgreSQL runtime simulation passed: ...`
- `Phase 29 concurrent PostgreSQL tests passed: hourly issuance boundary and single-use token completion.`

## Test harness correction

The first concurrency run exposed collisions between test token hashes and hashes already seeded by the baseline fixture. The harness now uses distinct hashes for each scenario; the final workflow run passed end-to-end.

## Compatibility boundary

This is a real multi-session PostgreSQL 16 test, not merely a static SQL inspection. However, the fixture provides controlled Supabase-compatible shims; it is not a complete local Supabase stack. It does **not** validate:
- GoTrue's real Auth event delivery or retry semantics;
- PostgREST request/JWT parsing and API role switching;
- Supabase Storage API behavior or deployed bucket policies;
- the exact hosted production schema, grants, migration ledger or historical applied SQL;
- staging rollback, production concurrency or real user traffic.

No hosted Supabase schema, Auth settings, secrets, storage buckets, Edge Functions, or production records were changed. No production migration was applied.

## Decision

**Phase 4 passes the Phase 29 PostgreSQL multi-session concurrency gate.** Remaining work is a provenance-correct staging rehearsal against the actual dependency schema and a real Supabase local-stack/API test, followed by the existing migration-history reconciliation and rollback checks. Production activation remains blocked until those gates pass.
