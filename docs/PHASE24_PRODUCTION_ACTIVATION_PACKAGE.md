# Phase 24 — Phase 3/4 Production Activation Package

Status: **prepared for review; not authorization to execute**  
Target Supabase project: `xeablvxtlxdwuiiawsgq`  
Repository: `Arbaj-k/hapn`  
Prepared: 2026-12-02

## 1. Production safety decision

Do not run `supabase db push`, `migration repair`, manual SQL replay, migration-ledger edits, or Edge Function deployment as part of this package.

The hosted migration history is not reconciled: the latest verified inventory is 69 rows, 68 distinct names, with the duplicate `remove_fest_activity_limit` recorded at versions `20261020212123` and `20261020212316`. Forty-two hosted rows have no exact normalized filename match in the repository inventory. Phase 3 and Phase 4 migration versions below are absent from the hosted ledger. A migration's presence in GitHub is not evidence that its SQL body was applied to production.

The currently configured project has no paid staging project. Do not create one or use production as a test environment.

## 2. Read-only production baseline (2026-12-02)

Verified through read-only catalog queries:

- Auth users: 14 non-anonymous accounts with email; 98 anonymous identities.
- Profiles: 4 rows — 3 `college_admin`, 1 `super_admin`; no student profiles.
- Ten non-anonymous accounts have no profile. All ten are existing Campus Board members.
- Campus members: 10; zero orphan Auth users, anonymous members, missing Auth emails, inactive/missing colleges, or email mismatches.
- All ten missing-profile accounts have confirmed email; no pending admin invitations were found for them.
- Existing `profiles` is the legacy 8-column schema. The role constraint permits only `super_admin` and `college_admin`; the separate college-role constraint also excludes students.
- Missing Phase 4 objects/columns include student profile fields, `college_verification_requests`, `college_verification_tokens`, `public_profiles`, `profiles.public_id`, and `profile-avatars`.
- `campus-post-images` exists; it is not the profile avatar bucket.
- Phase 3 helper functions `require_admin_aal2_for_sensitive_writes()`, `require_live_admin_session_for_sensitive_writes()`, `revoke_deactivated_college_admin_sessions()`, and `is_live_auth_session(uuid,uuid)` are absent. Corresponding Phase 3 triggers were not found.
- Two of four admin profiles have verified TOTP factors.
- Phase 3 protected Edge Functions are deployed at older versions: `send-event-push` v11, `super-admin-api` v5, and `fcm-notifications` v3. Their deployed handlers lack the current-main AAL2/live-session checks.
- `college-verification` is not yet deployed.

These counts are a point-in-time baseline and must be refreshed immediately before any approved execution.

## 3. Canonical migration sequence

### Phase 3 — privileged admin write controls

Apply/reconcile in this strict dependency order:

1. `20261130000200_phase3_admin_mfa_enforcement.sql` — AAL2 trigger function and triggers.
2. `20261130000300_phase3_inactive_admin_mfa_guard.sql` — profile-first role resolution and inactive-admin rejection.
3. `20261130000400_phase3_admin_session_revocation.sql` — live-session trigger guards and session revocation on College Admin deactivation.
4. `20261130000500_phase3_edge_live_session_guard.sql` — service-role-only `is_live_auth_session(uuid,uuid)` RPC.

The second migration is a required correction to the first, not an optional alternative. The fourth must follow the live-session database function's intended service-role ACL. Review trigger coverage, function ACLs, and auth.sessions access before execution.

### Phase 4 — student profile and college verification

After Phase 3 and its tests:

5. `20261130190000_phase4_college_verification_student_profiles.sql`
6. `20261130200000_phase4_finalize_student_verification.sql`
7. `20261130210000_phase4_verification_request_cancellation_status.sql`
8. `20261130220000_phase4_atomic_email_verification_rate_limit.sql`
9. `20261201180000_phase4_public_student_profile_ids.sql`

Then separately review and apply, only after Phase 4 succeeds:

10. `20261201190000_phase19_profile_avatar_storage.sql`

Do not skip the cancellation or atomic-rate-limit follow-ups. Do not deploy `college-verification` before its required schema and service-role RPCs exist.

## 4. Pre-execution gates

Every gate below must be green before the first production migration:

- [ ] Take and verify a recoverable Supabase backup; record backup timestamp and restore procedure.
- [ ] Export the current hosted migration ledger and preserve it unchanged.
- [ ] Resolve the two `remove_fest_activity_limit` rows from original SQL provenance; do not delete or repair either row by guess.
- [ ] Reconcile all 42 unmatched hosted rows to exact source SQL or a documented, independently verified semantic alias. A semantic match must not be represented as exact filename/body provenance.
- [ ] Confirm current-main commit SHA and migration file hashes; review all diffs since the previous audit.
- [ ] Run the repository's isolated PostgreSQL Phase 3/4 runtime tests and all required CI checks against the exact candidate commit.
- [ ] Review the complete CLI migration inventory and `db push --dry-run` output from a trusted checkout. If it proposes any unreviewed migration, stops on out-of-order history, or omits an expected migration, stop. Dry-run output is evidence only, not permission to push.
- [ ] Verify all migration prerequisites, constraints, trigger dependencies, storage functions/columns, and grants against the live catalog.
- [ ] Enroll and verify TOTP for all four active admin profiles; test recovery procedures without sharing recovery secrets.
- [ ] Verify the approved college email domains, sender identity, Resend/API secret availability, OAuth callback URLs, and email deliverability without exposing secret values.
- [ ] Confirm a maintenance/rollback window and named operator approval.

## 5. Backfill impact and verification

Expected profile backfill from the latest read-only baseline:

- Ten existing Campus Board members become student profiles with their current college membership and verified-campus status preserved by the migration's `ON CONFLICT DO NOTHING` design.
- The 98 anonymous Auth identities must not receive student profiles.
- The four existing administrator profiles must remain unchanged.
- No new student should become campus-verified merely because a profile was created; verification remains a separate workflow for non-members.

After an approved Phase 4 execution, verify:

1. Exactly one profile exists per eligible non-anonymous Auth identity; no anonymous identity received a student profile.
2. The four admin profile IDs, roles, college assignments, and active flags are unchanged.
3. The ten existing campus members have matching student profiles and retain their college verification state.
4. No duplicate profiles, campus members, verification tokens, or pending requests were created.
5. College selection resets old verification and membership as intended.
6. Unverified students cannot access Campus Board; verified students can access only their selected active college.
7. Public profile view exposes opaque `public_id`, not Auth UUID, email, phone, or private contact fields.
8. Token issuance is single-use, expiry-bound, college-domain-bound, and limited to three per user per rolling hour.
9. Student self-updates cannot change role, verification, college-email, roll-number, or public ID protected fields.

## 6. Edge Function rollout order

Only after the Phase 3 database chain is installed and verified:

1. Deploy reviewed current-main `send-event-push`, `super-admin-api`, and `fcm-notifications` handlers that enforce AAL2 and validate JWT `session_id` through `is_live_auth_session`.
2. Smoke-test non-admin, admin AAL1, admin AAL2 with live session, and revoked-session cases.
3. Verify normal student/guest workflows remain unaffected.
4. After Phase 4 schema is installed, configure and deploy `college-verification` with JWT verification and service-role secrets configured in the platform secret store.
5. Test valid, expired, reused, wrong-user, wrong-college, unapproved-domain, rate-limited, and cancelled verification links.

Never paste service-role keys, Resend keys, Gemini keys, or other secrets into source control or chat.

## 7. Rollback and stop conditions

Stop immediately if any of these occur:

- Migration history is ambiguous, a migration is out of order, or the CLI plan contains an unreviewed file.
- A preflight assertion differs from the recorded baseline without an explained and approved reason.
- A constraint/index/trigger/policy already exists with a different definition.
- Backfill would overwrite an existing admin or student profile, reassign a college, or change verification status unexpectedly.
- Any runtime assertion, CI check, MFA test, email test, or authorization test fails.
- A production migration partially applies or an Edge Function begins failing.

Do not attempt an improvised reverse migration. Capture the error, stop further steps, preserve logs and the backup, and use a reviewed forward-fix or restore decision. DDL rollback is not assumed safe where data or sessions may have changed.

## 8. Explicit execution authorization

This document is a review package only. It does not authorize production changes. Before execution, obtain explicit approval naming:
- the exact migration versions approved,
- the production project,
- the backup/restore point,
- the deployment window,
- the approved Edge Functions,
- and the operator responsible for stop/rollback decisions.

No production SQL, migration-ledger, Auth-user, storage, or Edge Function changes were performed while preparing this package.
