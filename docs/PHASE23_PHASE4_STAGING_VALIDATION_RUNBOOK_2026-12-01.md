# Phase 4 staging validation runbook

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## 1. Recovered source lineage

The Phase 4 core migration was introduced in commit `e48d832be99f34dc01d82c49507124f43d842738` and its path has 28 GitHub commits in history. The current mainline blob is `6620f0c8ed68a509289bb3abcb10587bcd3b6eef` (32,813 bytes). The initial commit version was blob `e69d194ed35d9778bc8be3919253ec4e2529d1db` (27,029 bytes).

The intervening history includes material SQL/security corrections: duplicate verification RPC removal, AAL2 review/queue restrictions, college-switch token invalidation, token hash and row binding fixes, Campus Board write revocation, and primary Auth email preservation during legacy member backfill. Do not substitute the initial historical body for current main.

## 2. Exact Phase 4 source chain

Apply and validate these files in timestamp order on a disposable staging copy only:

| Order | Migration | Purpose |
|---:|---|---|
| 1 | `20261130190000_phase4_college_verification_student_profiles.sql` | Profile columns/role constraint, legacy-member and Auth backfills, Auth trigger replacement, profile RLS/guards, verification requests/tokens/RPCs, Campus Board compatibility |
| 2 | `20261130200000_phase4_finalize_student_verification.sql` | Close stale verification tokens and manual requests after successful verification |
| 3 | `20261130210000_phase4_verification_request_cancellation_status.sql` | Add explicit cancelled status and synchronize stale-request closure |
| 4 | `20261130220000_phase4_atomic_email_verification_rate_limit.sql` | Atomic token issue/rate limiting and hardened completion flow |
| 5 | `20261201180000_phase4_public_student_profile_ids.sql` | Opaque public IDs, privacy-safe public profile projection, Campus Board public ID synchronization |

The Phase 4 core migration itself creates the avatar bucket/policies; Phase 19 later standardizes the same bucket/policy names. Validate that the later migration remains compatible and idempotent.

All five files now have explicit transaction boundaries. The public-ID migration originally lacked explicit `BEGIN/COMMIT`; this was corrected in source commit `5fa661341be86160963f9983a86c3f49e79bf476` before any production application.

## 3. Current hosted evidence (read-only)

- Hosted migration ledger contains 69 rows in the latest inventory.
- None of the five Phase 4 versions above is recorded in the hosted ledger.
- Latest direct query returned no rows for those five exact versions.
- Production `profiles` remains the legacy eight-column table: `user_id,email,full_name,role,college_id,is_active,created_at,updated_at`.
- Production has 4 admin profiles, 0 student profiles, 14 non-anonymous Auth users, and 10 Auth users without profile rows.
- Production still has the legacy domain-gating Auth trigger.
- Required legacy relations/functions used by the Phase 4 core migration are present, including `campus_members`, `campus_member_private`, `admin_invitations`, `college_email_domains`, `colleges`, and the current admin/campus helper functions.
- Verification request/token tables and `public_profiles` are absent.
- Supabase currently reports zero database branches. No staging branch was created.

These facts demonstrate that Phase 4 is not activated on the current production database. They do not establish the SQL body of any historic applied migration.

## 4. Why normal production push is blocked

The global migration history is not reconciled: the hosted ledger has 69 rows while current main has a much larger migration inventory; exact version/name matches are sparse. A normal push can encounter unrelated historical migrations before/around Phase 4. Do not:
- run `db push --include-all` or a bulk push;
- run migration repair or manually insert/update ledger rows;
- apply only the Auth trigger function from the Phase 4 core file;
- manually backfill profiles or rewrite live triggers;
- assume a matching migration name proves matching SQL body.

Recover missing historical SQL bodies and deployment evidence for the whole pending chain before using the normal migration runner.

## 5. Staging clone validation gates

Use a disposable branch/clone of the production schema and data. Preserve the source production snapshot; do not run test signup or destructive test cases against production.

### Preflight snapshot
Capture, without exposing personal email addresses:
- migration ledger versions/names;
- profile role counts and profile-column definitions;
- Auth user counts (anonymous, confirmed, unconfirmed);
- Campus Board member counts and FK/orphan/duplicate checks;
- pending admin invitation counts;
- active colleges/domain-mapping counts;
- existing triggers/functions/policies/grants on profiles and Campus Board tables;
- Storage bucket/policy inventory;
- relevant foreign keys, indexes, and constraints.

### Apply order
1. Confirm the clone reproduces the current legacy eight-column profile table, the 4 admin profiles, 10 Campus Board member rows, the 14 non-anonymous Auth users, and the legacy signup trigger.
2. Verify every Phase 4 dependency listed above exists and matches the expected columns/signatures.
3. Apply the five Phase 4 migrations in the exact order in section 2, as complete files and within their transaction boundaries.
4. Stop on the first SQL error. Do not repair the clone's migration ledger to force progress.
5. Re-run all preflight counts and schema checks after each migration, recording the exact failing statement if any.

### Required behavior tests
- A personal-email Auth signup creates one active student profile and does not require a matching college domain.
- A college-domain email signup does not create duplicate profiles or duplicate Campus Board rows when both Auth insert and email-confirmation paths execute.
- Email confirmation alone only verifies the login identity; college verification remains separate unless a configured college-domain flow explicitly verifies a distinct college email.
- An approved college-email token is bound to its user, college, email, expiry and one-time consumption; reuse/expiry/wrong-user/wrong-college fail.
- Manual review is restricted to the assigned college or Super Admin and live AAL2 session.
- Anonymous users do not receive student profiles.
- Existing profile rows and all four admin roles/college assignments remain unchanged.
- All ten existing Campus Board memberships remain linked to the same user and college, and are backfilled as verified student profiles using the existing verified Campus Board email while retaining each Auth user's primary email in `profiles.email`.
- Re-running only the provisioning/backfill test harness does not duplicate rows; `ON CONFLICT (user_id) DO NOTHING` and unique keys behave as intended.
- A student cannot self-assign role, active state, college verification, college email, roll number, or another user's avatar path.
- Public profile view exposes opaque `public_id`, not `auth.users.id`, email, phone, roll number or verification timestamps.
- Campus Board entry is denied until the student has a verified college and matching membership.

### Rollback and evidence
Each migration must roll back as a whole on a forced failure inside its transaction. Preserve before/after row counts and schema snapshots. Test rollback on the disposable clone only. Do not use a migration-ledger repair as rollback. Record the clone ID, migration blob SHA for every file, execution timestamps, SQL output, and test results.

## 6. Staging branch / cost boundary

No branch currently exists. A Supabase staging branch can incur ongoing usage charges. This phase prepared the runbook and source checks but did not create a branch or incur that cost. The staging execution itself remains pending.

## 7. Exit criteria

Phase 4 can be considered staging-validated only after the complete chain passes on a disposable clone and all data-preservation/security tests above pass. Production activation additionally requires full global migration-history reconciliation, reviewed backup/restore readiness, and explicit production change approval.
