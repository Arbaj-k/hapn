# Phase 32 — Event Submission Approval and Permission Review (2026-12-02)

## Scope

Review the current repository's event-submission review policies, moderation triggers, production read-only audit findings, and privilege boundaries. This report is a security review and activation gate, not a production change.

## Review policy evolution recovered from source

### Super Admin-only moderation — `20261119001600_scope_event_submission_moderation_to_super_admin.sql`

Blob: `c970962fcfaf85f0a9b56351dd1aa1bcd4345168`.

This migration replaces the legacy broad admin review policy with an authenticated policy requiring both `is_real_campus_user()` and `is_super_admin()`. It prevents a legacy College Admin identity from receiving platform-wide access merely through the old global admin predicate.

### College-scoped review — `20261129000100_scope_event_submissions_to_college_admins.sql`

Blob: `8360a4c9ceda91dc96aa298c6f00bfc06a99d791`.

This migration:
- adds `college_id` and a college/status/created index;
- allows Super Admin review;
- allows College Admin SELECT and UPDATE only for the assigned college;
- preserves public INSERT only for pending submissions, unreviewed rows, and active colleges.

### Follow-on moderation policy revision — `20261129120000_college_scoped_event_submission_review.sql`

Blob: `40e3172706e5dc015e32010c7732130c9477aea0`.

This version requires `is_real_campus_user()` for the review policies and allows Super Admin or the matching College Admin to SELECT, UPDATE and DELETE submissions. The College Admin scope is tied to `current_college_id()`.

These are repository source facts. The presence of files on main is not proof they are active in production; migration history reconciliation remains incomplete.

## Approval workflow finding: publication is a multi-step client operation

The existing admin UI flow first inserts a new row into `public.events` when approving a submission, then separately updates `public.event_submissions.status` to `approved`.

This is not atomic. If event insertion succeeds but the status update fails, the event may already be public while the submission remains pending. A retry may insert a duplicate event unless there is a separate idempotency guard. The current client-side sequence should therefore be replaced by a reviewed server-side transactional approval RPC/Edge Function design before relying on it for high-assurance moderation.

Required server-side approval behavior:
1. Authenticate the caller and verify active admin profile, role, college scope, AAL2 and live session.
2. Lock the target pending submission row.
3. Re-check its current status and caller's authority inside the transaction.
4. Insert the public event once, carrying the submission ID as a unique idempotency key or enforcing an equivalent unique constraint.
5. Update the submission to approved with reviewer identity and timestamp.
6. Commit both changes together; any failure rolls back both.
7. Return the already-created event for a safe retry, rather than publishing a duplicate.

This is a design recommendation, not an implemented change.

## Production permission findings (read-only audit dated 2026-12-02)

The latest repository audit report records:
- `anon` has broad table-level grants on `event_submissions`, including SELECT/UPDATE/DELETE and TRUNCATE.
- `authenticated` also has broad legacy table grants in the wider public-schema ACL inventory.
- The observed RLS policy set narrows anon row access to public pending INSERT and restricts authenticated review rows by policy.
- RLS does **not** filter TRUNCATE. A browser-role TRUNCATE grant is a separate privilege boundary and cannot be made safe by row policies.
- The dedicated migration `20261201120000_revoke_browser_truncate_public.sql` is present in repository source but is absent from the hosted ledger snapshot.
- `20261201140000_revoke_unused_anon_dml.sql` is designed to revoke unused anon DML while preserving the public event-submission INSERT path; it is also absent from the hosted ledger snapshot.

The Phase 5–6 live audit also explicitly lists `event_submissions` among the anon tables with SELECT/UPDATE/DELETE and TRUNCATE. The Phase 10 audit confirms the wider browser-role TRUNCATE surface remains in production. Treat this as a high-priority production ACL exposure until rechecked and safely remediated through the reconciled migration chain.

Do not issue ad hoc GRANT/REVOKE statements or manually edit the migration ledger. First re-run a read-only privilege query at execution time, inspect all application/Edge Function access paths, reconcile historical migrations, then produce a reviewed least-privilege migration.

## MFA and live-session guard

Migration `20261201110000_phase3_event_submission_review_mfa_guard.sql` (blob `593c3f1ab4254da66ac4f547791039351f6609fa`) installs BEFORE UPDATE OR DELETE triggers for:
- `require_live_admin_session_for_sensitive_writes()`
- `require_admin_aal2_for_sensitive_writes()`

It explicitly leaves public/anonymous INSERT outside the admin-only triggers and fails closed if the Phase 3 helper functions are missing.

This is the correct separation in principle: public submissions remain possible; privileged moderation changes require the admin security gates. However, the Phase 3 helper chain and this migration were reported absent from production in the 2026-12-02 audit. The guard is therefore not production-active based on the latest evidence.

## Rate-limit guard status

The repository forward migration `20261201100000_phase_event_submission_rate_limit.sql` improves the earlier PR #40 rate limiter by normalizing email and serializing concurrent submissions with an advisory transaction lock. It preserves public INSERT and revokes direct EXECUTE on the trigger function from browser roles.

The latest hosted-ledger audit reports this migration is not recorded in production and no live `limit_event_submission_rate()` function/trigger was found. Do not claim the 3/hour server-side protection is live until a fresh catalog query confirms the function and trigger.

## Priority and safe next actions

1. **Critical:** confirm live `event_submissions` grants, including TRUNCATE, with a read-only catalog query immediately before any remediation.
2. Reconcile the complete hosted migration ledger before any production grant changes; do not use `--include-all`, migration repair, or manual ledger edits.
3. Design and test a transactional, idempotent approval RPC so event publication and submission status cannot diverge.
4. Validate role/college isolation for Super Admin, matching College Admin, wrong-college College Admin, ordinary authenticated user and anon.
5. Confirm public INSERT remains possible, but public SELECT/UPDATE/DELETE/TRUNCATE are not.
6. Confirm moderation UPDATE/DELETE require both AAL2 and a live admin session after Phase 3 prerequisites are active.
7. Confirm the normalized-email rate-limit trigger is active and concurrency-safe after its reviewed migration is safely activated.
8. Add PostgreSQL runtime tests for duplicate approval retries, insert failure rollback, status-update failure rollback, concurrent review attempts, and cross-college attempts.

## Safety decision

- Documentation-only branch and draft PR.
- No production SQL, grants, policies, schema, data, migration ledger, Auth, Storage, Edge Function, secret, Cloudflare resource or deployment changed.
- No migration was applied, repaired, reordered or replayed.
- No code workflow or approval RPC was changed in this phase.
- Do not activate production changes until migration provenance, dependency order, backup/restore readiness and explicit production authorization are complete.
