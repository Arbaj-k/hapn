# Phase 36 — Production Readiness & Migration Activation Gate

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`
Scope: read-only hosted schema/ledger verification and current-source review. No production mutation.

## Decision

**NO-GO — Phase 4 student profile provisioning is not safe to activate on production yet.**

The live database still lacks all five Phase 4 migration versions and the required Phase 4 schema objects. The legacy Auth signup trigger remains active. The existing ten non-anonymous Auth identities without profiles remain unprovisioned. Phase 31–35 disposable-stack tests pass, but those tests do not establish that production's complete schema/dependency graph is safe for this migration chain.

## Fresh hosted checks

Read-only Supabase checks on 2026-12-01 returned:

| Check | Result |
|---|---|
| Non-anonymous Auth users | 14 |
| Existing profiles | 4 |
| Profiles by role | 1 super_admin, 3 college_admin |
| Auth users without profiles | 10 |
| Current profile columns | user_id, email, full_name, role, college_id, is_active, created_at, updated_at |
| Verification requests table | absent |
| Verification tokens table | absent |
| Public student profiles view | absent |
| Phase 4 migration ledger entries | 0 of 5 |
| Auth signup trigger | on_auth_user_created_campus_member → handle_campus_member_signup |

The current role inventory contains no student profile. No personal user identifiers or email addresses are included in this report.

## Required Phase 4 migration versions

All five are absent from the current hosted migration ledger:

1. `20261130190000_phase4_college_verification_student_profiles.sql`
2. `20261130200000_phase4_finalize_student_verification.sql`
3. `20261130210000_phase4_verification_request_cancellation_status.sql`
4. `20261130220000_phase4_atomic_email_verification_rate_limit.sql`
5. `20261201180000_phase4_public_student_profile_ids.sql`

Current source is present on main. GitHub source history proves repository content, not which SQL body was executed against production. The historical applied-body provenance gap documented in Phase 25 remains unresolved.

## Activation blockers

1. **Applied-body provenance:** no deployment artifact, SQL Editor execution export, historical backup, or CLI deployment log ties the exact deployed SQL body to a hosted migration version.
2. **Legacy Auth trigger:** the currently active trigger still calls the old campus-domain-gated signup function. It is incompatible with the intended personal-email signup followed by separate college verification.
3. **Missing student schema:** the hosted profiles table lacks student role support and Phase 4 fields; verification tables, token flow and public profile view are absent.
4. **Ten existing Auth users:** safe backfill has not run. Do not manually insert profiles or assume metadata is sufficient without the migration's pending-admin-invitation exclusions and idempotency.
5. **Dependency and rollback evidence:** disposable fixtures have passed targeted runtime tests, but no production-equivalent schema clone, full dependency inventory, restore rehearsal or staging validation has been evidenced.

## What has been validated outside production

- Phase 28/29 PostgreSQL runtime and concurrency suites passed against disposable PostgreSQL.
- Phase 31 exercised GoTrue, PostgREST and the Phase 4 migration chain in a disposable Supabase stack.
- Phase 32 exercised the local email-confirmation lifecycle.
- Phase 33 exercised the local college-verification Edge Function with a mock mail provider.
- Phase 34 exercised browser integration with a mocked Supabase client.
- Phase 35 exercised the full disposable-stack student signup-to-verified-Campus-Board journey.

These are meaningful source/runtime regression tests. They do not prove production migration readiness, live email delivery, or hosted signup success.

## Safe next steps

1. Obtain any original production deployment artifact or SQL Editor export that identifies exact SQL bodies and deployment commit/checksum.
2. Build a production-equivalent disposable schema/data fixture from a verified backup or schema export; do not create a paid hosted branch without explicit approval.
3. Rehearse the current five-file chain on that fixture, including legacy-trigger replacement, existing-admin preservation, pending invitation exclusion, exact ten-user backfill preview, idempotent rerun, RLS and grants, verification-token single use/rate limits, Campus Board membership and public-ID privacy.
4. Capture before/after counts, policy/function/trigger diffs, and a tested restore/rollback plan.
5. Have the production migration and backfill reviewed and explicitly authorized before any hosted write.

## Production safety

No SQL write, migration application, migration-ledger repair, Auth trigger change, profile backfill, Edge Function deployment, secret/Auth setting change, or push notification was performed. Production data and configuration were left unchanged.

**Current user-facing consequence:** the message “Your student profile has not been provisioned yet” is consistent with the verified hosted schema state. The safe remedy remains a reviewed and validated Phase 4 activation—not a client-side workaround.
