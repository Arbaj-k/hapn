# Phase 28 — Phase 4 PostgreSQL Runtime Simulation & Migration Compatibility

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Result

**PASS — the five exact Phase 4 migration files applied successfully to a fresh PostgreSQL 16.16 disposable CI database, and the runtime scenario assertions completed successfully.**

GitHub Actions run: [Phase 4 PostgreSQL runtime simulation #46684869226](https://github.com/Arbaj-k/hapn/actions/runs/46684869226)  
Tested commit: `146167b2dabafab13f2a116d75ca9159f40e36d4`

The successful job log contains:

`Phase 4 PostgreSQL runtime simulation passed: backfill, admin preservation, invite exclusion, signup, token verification, AAL2 manual review, college-switch invalidation, RLS, and opaque public IDs.`

## Runtime scenarios that passed

1. **Migration application:** applied all five Phase 4 migration files in timestamp order on a clean database, including storage policies, profile extensions, verification tables/RPCs, token issuance and public profile ID migration.
2. **Legacy backfill:** ten synthetic existing Campus Board members received one student profile each and retained their legacy college verification.
3. **Admin preservation:** existing Super Admin and College Admin rows retained their roles, college assignment and active state.
4. **Invitation safety:** a pending admin-invitation identity was excluded from student backfill. After the invitation expired and a real null-to-confirmed email transition was simulated, the confirmation trigger provisioned a student profile.
5. **Fresh signup:** a personal-email Auth identity received a student profile without being marked campus-verified or receiving Campus Board membership.
6. **Idempotent provisioning:** replaying the email-confirmation trigger did not create a duplicate profile or overwrite the legacy student state.
7. **Email verification:** service-role token issuance and completion succeeded for an approved active college domain; token was consumed and Campus Board membership was created; reuse of the token was rejected.
8. **Manual verification:** a confirmed student submitted a manual request and a synthetic College Admin with a live AAL2 session approved it; the profile and Campus Board membership were updated.
9. **College change:** pending manual requests were marked `cancelled`, outstanding email tokens were consumed, and the profile could select the new active college.
10. **RLS and protected fields:** authenticated student self-service updated an ordinary profile field; changing the student's role was rejected.
11. **Public privacy:** public profile projection returned an opaque public ID, not the Auth UUID, and excluded private columns; the public Campus Board preview returned the eligible post.

## Test artifacts

- Runtime SQL fixture: `tests/phase4-postgres-runtime.sql`
- CI workflow: `.github/workflows/phase4-postgres-runtime.yml`
- Source-level regression suite: `tests/phase4-migration-regression.test.cjs`
- Source-level CI workflow: `.github/workflows/phase4-migration-regression.yml`

The PostgreSQL fixture builds a minimal Supabase-compatible test schema (Auth/session claims, storage schema, roles, and the legacy Hapn tables/helpers) using synthetic data. It applies the repository's exact migration files; it does not connect to the hosted Supabase project or use production personal data.

## Compatibility limitations / remaining gates

- This validates PostgreSQL 16 execution against the controlled fixture. It is **not** a full Supabase GoTrue, PostgREST, Storage API or production-schema clone.
- No concurrent multi-session stress test was run for simultaneous token issuance/completion or Auth-trigger retries.
- No full production dependency migration replay, migration-ledger repair, or staging branch was performed.
- The Phase 25 historical applied-SQL provenance mismatch remains unresolved.
- Hosted production still has the legacy profile schema and does not yet contain the Phase 4 objects; successful disposable runtime testing does not activate production.
- No production migration, data backfill, Auth-trigger replacement, Auth setting change, storage bucket creation, or Edge Function deployment was performed.

## Decision

**Phase 4 migration chain passes the Phase 28 disposable PostgreSQL runtime simulation.** The next gate is a complete, provenance-correct staging rehearsal against the actual dependency schema, including concurrent token/Auth scenarios, rollback, RLS/grant comparisons, and migration history reconciliation. Production activation remains blocked until those gates are satisfied.
