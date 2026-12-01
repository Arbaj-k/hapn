# Hapn Phase 3 → Phase 4 → Phase 5 staging-first execution runbook

**Prepared:** 1 December 2026  
**Repository:** `Arbaj-k/hapn`  
**Production Supabase project:** `xeablvxtlxdwuiiawsgq`

## Safety boundary

This runbook is an execution plan, not permission to bypass the production migration-history blocker. This pass made read-only production queries and repository documentation changes only. No production SQL, migration-ledger, Auth, Edge Function, secret, or deployment change was made.

Do not run `supabase db push --include-all`, `migration repair`, manual replay, or Supabase `apply_migration` while the hosted/local migration history remains unresolved. The hosted ledger has 69 rows, 68 distinct names, 42 names without a current-main same-name file, and a duplicate `remove_fest_activity_limit` row. A staging run cannot make that provenance uncertainty disappear.

## 1. Fresh production preflight — 1 December 2026

| Check | Live result | Decision |
|---|---:|---|
| Active admin profiles | 4 (1 Super Admin, 3 College Admin) | All four must be included in MFA readiness |
| Active admins with verified TOTP | 2 of 4 | **BLOCKER** for Phase 3 guard activation |
| Legacy `profiles` rows | 4 admin rows | Preserve; no student rows yet |
| `profiles` columns | 8 legacy columns only | `phone` and Phase 4 fields are absent |
| `profiles_role_check` | Only `super_admin`, `college_admin` | Phase 4 must widen role constraint before provisioning |
| Campus members | 10 | Current count has increased from the earlier 9-member snapshot |
| Campus members linked to Auth users | 10 of 10 | No orphaned member identities |
| Campus members with active college | 10 of 10 | Backfill source rows currently resolve to active colleges |
| Campus members already having profiles | 0 of 10 | Expected Phase 4 student backfill is currently 10 |
| Duplicate Campus Board user IDs | 0 | No duplicate user identity found |
| Duplicate Campus Board emails | 0 | No duplicate email found |
| Non-anonymous Auth users with email | 14 | 4 admins + 10 existing Campus Board identities in the current snapshot |
| Pending admin invitations matching existing Auth emails | 0 | No collision detected by this check |
| Existing Auth signup trigger | `on_auth_user_created_campus_member` only | Phase 4 migration replaces/extends legacy provisioning |
| Verification request/token tables | Absent | Phase 4 schema not active |
| Chat queue, conversations, rate-limit table | Present | Phase 5 restore migration has base dependencies |
| `chat_user_blocks` | Absent | Apply block-controls migration before rate-limit restoration |
| Event submissions | 2 rows | Preserve; do not reset or reseed |

The expected Phase 4 backfill is **10 student profiles**, keyed to the existing Auth UUIDs, while preserving the four admin profiles. The migration's `ON CONFLICT (user_id) DO NOTHING` is the duplicate-protection mechanism; staging must prove that the two backfill paths do not create duplicates. The live counts can change, so rerun the full preflight immediately before activation rather than relying on this snapshot.

## 2. Hard production blockers

1. **Migration provenance:** the hosted/local history mismatch and duplicate hosted fest row are unresolved. Recover/export original SQL or a suitable historical backup, compare each exact SQL body and version, and classify every row. Never infer equivalence from the migration name or current schema effect.
2. **Admin MFA:** only 2/4 active admins currently have verified TOTP. Each of the four admins must independently enroll and complete a fresh AAL2 sign-in. Do not enroll factors or handle recovery codes for them. Phase 3 triggers gate sensitive admin writes; applying them while any active admin cannot obtain AAL2 risks locking that administrator out of routine work.
3. **Staging proof:** no isolated staging database cloned from the current production schema has been exercised in this run. CI fixtures are valuable but do not replace a staging clone with representative schema, constraints, triggers, and Auth identity relationships.
4. **Phase 4 email delivery:** verify the Resend sender/domain and the `RESEND_API_KEY`, `RESEND_FROM_EMAIL`, and `HAPN_SITE_URL` Edge Function configuration in Supabase. Secret values must remain in the provider dashboard; never paste or commit them.
5. **Edge Function activation:** `college-verification` is not confirmed deployed. Deploy only after its database migrations, JWT verification, secret configuration, and controlled-mailbox test pass.
6. **Rollback readiness:** take/verify a recoverable backup and rehearse restore/forward-fix on staging. Do not plan rollback by deleting student profiles, campus memberships, or Auth identities.

## 3. Ordered migration chain

Only run this sequence after history reconciliation, staging validation, backup confirmation, and the Phase 3 MFA gate. Let the migration runner apply versions in ascending order; stop if its dry-run includes an unexpected file or dependency.

| Order | Migration | Purpose / dependency |
|---:|---|---|
| 1 | `20261130000200_phase3_admin_mfa_enforcement.sql` | Adds database AAL2 gate for sensitive admin writes |
| 2 | `20261130000300_phase3_inactive_admin_mfa_guard.sql` | Ensures inactive profile admins cannot fall back to legacy admin role |
| 3 | `20261130000400_phase3_admin_session_revocation.sql` | Requires live Auth session for admin writes; revokes College Admin sessions on deactivation |
| 4 | `20261130000500_phase3_edge_live_session_guard.sql` | Service-role-only `is_live_auth_session(uuid,uuid)` RPC for trusted Edge Functions |
| 5 | `20261201100000_phase_event_submission_rate_limit.sql` | Adds normalized-email 3/hour rate limit; independent of Phase 3 guards |
| 6 | `20261201110000_phase3_event_submission_review_mfa_guard.sql` | **Requires steps 1–4**; protects event-submission UPDATE/DELETE review |
| 7 | `20261130190000_phase4_college_verification_student_profiles.sql` | Adds student profile fields, student role, verification tables/RPCs, safe Auth backfill and provisioning |
| 8 | `20261130200000_phase4_finalize_student_verification.sql` | Closes competing verification paths after successful verification |
| 9 | `20261130210000_phase4_verification_request_cancellation_status.sql` | Adds explicit cancelled state for stale manual requests |
| 10 | `20261130220000_phase4_atomic_email_verification_rate_limit.sql` | Atomic token issuance, per-student rate limit and completion |
| 11 | `20261130230000_phase5_anonymous_chat_block_controls.sql` | Creates private anonymous-user block controls; no student identity coupling |
| 12 | `20261201170000_phase5_restore_matchmaking_rate_limits.sql` | **Requires step 11** because it preflights `chat_user_blocks`; restores 8/10-minute cap and cooldown while preserving block filtering |
| 13 | `20261201180000_phase4_public_student_profile_ids.sql` | Phase 4 public opaque IDs/privacy-safe Campus Board projection; version is later than the Phase 5 follow-up, so the chronological migration runner applies it last |

The public-ID follow-up is part of Phase 4 even though its version sorts after the Phase 5 migrations. Keep any frontend path that relies on `public_profiles.id` / `public_id` gated until step 13 has completed and been verified.

## 4. Staging execution gates

### Gate A — establish a safe clone

- Create/use a separate Supabase staging project; do not point CLI at production for a trial.
- Restore a current production backup into staging with access restricted to the project team. Mask or remove personal data where feasible while retaining valid FK/trigger relationships and representative admin/student Auth identities.
- Do not copy production service-role keys, Resend keys, FCM credentials, or other secrets into staging.
- Compare schemas, extensions, Auth triggers, storage buckets/policies, and migration ledger. Record the exact staging restore timestamp.
- Resolve migration provenance before applying any pending files. The staging history must accurately represent the restored database; do not fake it with `migration repair`.

### Gate B — run existing automated tests

The repository already defines these checks:

- `node tests/admin-mfa-enforcement.test.cjs`
- `psql -v ON_ERROR_STOP=1 -f tests/admin-mfa-postgres-runtime.sql`
- `node tests/phase4-college-verification.test.cjs`
- `node tests/public-student-profile.test.cjs`
- `node tests/phase2-4-preflight-object-names.test.cjs`
- `psql -v ON_ERROR_STOP=1 -f tests/phase4-college-verification-postgres-runtime.sql`
- `node tests/phase5-chat-block-controls.test.cjs`
- `psql -v ON_ERROR_STOP=1 -f tests/phase5-chat-block-controls-postgres-runtime.sql`
- `node tests/phase5-matchmaking-rate-limits.test.cjs`
- `psql -v ON_ERROR_STOP=1 -f tests/phase5-matchmaking-postgres-runtime.sql`
- Chromium tests: `tests/admin-mfa-browser-smoke.cjs`, `tests/phase4-student-browser-smoke.cjs`, `tests/public-student-profile-browser-smoke.cjs`, and `tests/phase5-blocked-users-browser-smoke.cjs`.
- Deno typecheck for `college-verification` and protected admin Edge Functions.

The `multi-college-smoke.yml` workflow includes Phase 3, Phase 4 and Phase 5 static tests, PostgreSQL runtime fixtures, local Supabase TOTP enrollment/repeat-login checks, Edge Function typechecking, and browser smoke tests. The separate `phase5-matchmaking-postgres.yml` runs PostgreSQL matchmaking and concurrency fixtures. Use successful runs on the exact candidate commit; do not substitute an earlier green run.

### Gate C — Phase 3 acceptance

- All 4 active admins independently show a verified TOTP factor.
- Each admin signs out/in and obtains a fresh AAL2 session.
- Confirm a valid session ID maps to that same Auth user in `auth.sessions`.
- Confirm AAL1 admin writes fail; AAL2 + live-session writes succeed.
- Confirm inactive admins and revoked/stale sessions fail even if an old JWT still exists.
- Confirm ordinary students, anonymous submissions, and public reads are not inadvertently MFA-gated.
- Confirm the Edge Function live-session RPC is executable by service_role only.
- Test event submission moderation with College Admin in own college, another college, and Super Admin contexts.

### Gate D — Phase 4 acceptance

- Re-run counts and prove the backfill candidate set still contains only eligible existing Auth users.
- After applying steps 7–10, expect exactly one student profile for each eligible existing Campus Board identity; admin profile count/roles/college assignments remain unchanged.
- Confirm Auth signup and email-confirmation provisioning are idempotent under repeated calls and concurrent retries.
- Confirm ordinary profile edits cannot change role, active state, college verification, roll number, or opaque public ID.
- Confirm personal Hapn email alone does not grant campus verification; only approved college-email verification or authorized manual review does.
- Test valid, expired, reused, wrong-user and wrong-college tokens; test college switching cancels old requests/tokens.
- Verify student Campus Board access only after successful college verification.
- Verify public profile projection excludes email, phone, roll number, college email, and internal Auth UUID; verify avatar storage path/type/size restrictions.
- Test `/connect/`, `/profile/`, Campus Board and mobile UI with existing and newly created controlled test accounts.

### Gate E — Phase 5 acceptance

- Use two disposable anonymous Auth browser sessions; do not use student/admin identities as anonymous chat test accounts.
- Verify block records are private to the blocker, blocked pairs never match, blocking an active pair ends that conversation and clears both queue entries, and unblocking permits a later match.
- Verify 15-second cooldown, 8 attempts/10 minutes, waiting polls not consuming attempts, stale queue cleanup, active conversation preservation, and the immediate-next allowance after leaving a match.
- Confirm ordinary signed-in student/admin identities cannot call anonymous block/match operations.
- Run concurrency fixture and browser blocked-user dialog tests.

## 5. Production rollout after staging sign-off

1. Capture a fresh backup and record its restore point.
2. Re-run the read-only production preflight, especially admin MFA count, Campus Board membership count, profile collisions, Auth triggers, schema constraints, and migration ledger.
3. Compare production and the validated staging schema/ledger. Stop on any drift.
4. Confirm all four admins have completed verified TOTP enrollment and fresh AAL2 login.
5. Apply only the reviewed migration chain, in the order above, with the normal migration runner and no history-repair shortcuts.
6. Verify each migration's resulting functions, triggers, constraints, grants, RLS policies and indexes with read-only catalog queries.
7. Deploy `college-verification` with JWT verification enabled only after the Phase 4 schema is live and required secrets are configured. Test email delivery to a controlled college mailbox.
8. Deploy frontend entry points only after the corresponding database and Edge Function checks pass. Keep Phase 4 public-profile features gated until migration 13 is confirmed.
9. Run the real-account acceptance checks with controlled accounts; monitor Auth, Edge Function, database and browser errors.
10. Record migration versions, commit SHA, CI run IDs, backup reference and observed test outcomes in the production change log.

## 6. Rollback and incident response

- Prefer a forward-fix migration for additive schema and data changes. Do not delete or recreate Auth users, profiles, campus memberships, verification history, chat reports, or user block records as a routine rollback.
- If Phase 3 rejects a legitimate admin action, stop privileged rollout and use a verified AAL2 admin session; do not disable database guards blindly.
- If Phase 4 email delivery fails, disable the verification entry point/Edge Function and retain the database records for diagnosis. Do not grant badges manually as a workaround.
- If Phase 5 matchmaking regresses, disable the new block/match UI entry point while preserving existing conversation/report data; investigate the queue and rate-limit state before any repair.
- Restore a backup only under an incident decision after assessing writes that occurred since the restore point.

## Current decision

**Not production-ready for execution.** Migration provenance is unresolved, only 2/4 active admins have verified MFA, and a staging clone run has not been demonstrated. The plan is now explicit and testable; the next safe action is to resolve these gates, not to mutate production.


## 7. Admin MFA self-enrollment readiness — refreshed 1 December 2026

A second read-only check of `auth.mfa_factors` confirms **2 of 4** active administrators currently have a verified TOTP factor: one College Admin and the Super Admin. Two College Admin accounts have no verified factor. No user IDs, email addresses, factor secrets, QR payloads, or authentication tokens are included in this runbook.

### Existing enrollment UI verified in current main

- Page: `/admin/mfa.html`
- Client: `js/admin-mfa.js`
- The page checks the signed-in Auth user and active admin profile, lists verified TOTP factors, and challenges an existing factor.
- If no TOTP factor exists, the page starts TOTP enrollment and displays a QR code/manual setup key; it verifies the first six-digit code before redirecting.
- A pending/unverified factor is not silently replaced; the page asks for Super Admin assistance rather than creating a second setup.
- Super Admin login and several protected admin pages redirect AAL1 sessions to this MFA page. This UI-level behavior does **not** mean the production database AAL2 write guards are active; the live database check found both guard functions absent.

### Required steps for the two admins without verified TOTP

1. Each College Admin opens Hapn's normal admin login in their own browser and signs in using their own account.
2. When redirected to `/admin/mfa.html`, they scan the QR code using an authenticator app they control, or enter the displayed setup key manually.
3. They enter the current six-digit code into the Hapn page and wait for the success confirmation.
4. They sign out, sign back in, and complete the authenticator challenge. They should reach their own role-appropriate dashboard.
5. A Super Admin or authorized operator repeats the read-only aggregate factor check. It must show four active admins and four verified TOTP factors before Phase 3 write guards are considered for activation.

**Never** send the QR code, manual setup key, six-digit code, session cookie, recovery material, or password to Hapn support or this chat. Each admin must complete their own setup. If setup is interrupted and a pending factor remains, stop and have the platform Super Admin use the documented safe account-recovery process; do not delete factors directly in SQL.

### Fresh production guard state

- Verified TOTP factors: 2/4 active admins.
- `public.require_admin_aal2_for_sensitive_writes()`: absent.
- `public.require_live_admin_session_for_sensitive_writes()`: absent.
- `public.is_live_auth_session(uuid,uuid)`: absent.
- No non-internal triggers exist on `public.event_submissions` at this snapshot.
- `auth.sessions` exposes `id`, `user_id`, and `aal`, among other fields, for the planned live-session check.

This confirms the production DB guards are not partially active at this snapshot. Keep all Phase 3 dependent migrations and protected Edge Function deployments blocked until the four-admin enrollment gate, exact migration provenance, and staging acceptance are complete.


## 8. Migration-ledger snapshot recheck — 1 December 2026

A fresh read-only call to the linked production project's migration listing and a fresh GitHub main directory listing were compared after the MFA audit.

| Check | Fresh result |
|---|---:|
| Hosted migration ledger rows | 69 |
| Distinct hosted version values | 69 |
| Current main SQL migration files | 87 |
| Exact version-prefix matches between hosted ledger and current files | 1 |
| Hosted names with a same-name current-main filename candidate | 26 |
| Hosted migration names without a same-name current-main filename | 42 |
| Current-main files without a same-name hosted ledger entry | 61 |

The one exact version-prefix match is 20261130213826_phase2_security_audit_and_feature_flags.sql. Same-name matches are only candidate mappings: they do not establish byte-identical SQL, correct execution order, or exact historical provenance. The single exact version match likewise does not prove the remaining hosted SQL bodies.

This fresh snapshot confirms the mismatch remains material. It does not authorize db push --include-all, migration repair, manual replay, or ledger edits. The safe next recovery input is a trusted export of the original hosted migration SQL bodies (or a verified backup/CI artifact containing those exact bodies) so each hosted version can be compared independently. In particular, the duplicated remove_fest_activity_limit name and older event-submission/chat migrations must remain unresolved until their individual bodies are recovered.
