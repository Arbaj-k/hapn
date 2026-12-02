# Phase 32 — Event Submission Approval Workflow Security Audit (2026-12-02)

## Scope

Repository-source and previously recorded read-only production evidence review for:
- public event submission INSERT;
- College Admin and Super Admin review/read/update/delete policies;
- MFA/live-session enforcement for review writes;
- browser-role table ACLs;
- event-submission rate-limit activation;
- historical migration provenance.

No live database mutation or migration operation was performed in this phase.

## Intended access model in current source

### Public submission

The current college-scoped migration permits anon/authenticated INSERT only when:
- `status = 'pending'`;
- `reviewed_at IS NULL`;
- `college_id IS NOT NULL`;
- the referenced college exists and is active.

This is the intended public submission path. Public INSERT must remain available unless the product changes its submission model.

### College Admin review

The later revised migration `20261129120000_college_scoped_event_submission_review.sql` defines SELECT, UPDATE and DELETE policies requiring a real campus user and either:
- Super Admin; or
- College Admin whose assigned `current_college_id()` matches the row's `college_id`.

The earlier alternative `20261129000100_scope_event_submissions_to_college_admins.sql` instead has a Super Admin `FOR ALL` policy, College Admin SELECT and UPDATE, and public pending INSERT. It does not include the same explicit DELETE policy. These are alternative/revised policy sources; do not combine them blindly.

### Super Admin-only historical policy

`20261119001600_scope_event_submission_moderation_to_super_admin.sql` removes the broad legacy admin review policy and creates a Super Admin-only `FOR ALL` policy using `is_real_campus_user()` and `is_super_admin()`.

The later college-scoped migration changes that policy model. Treat the current merged policy source as the desired later state, not as proof that the hosted ledger contains those exact bytes.

## Privilege and enforcement findings from prior production read-only audits

### 1. Browser table grants are broader than the RLS policy surface

The 1 Dec hosted migration snapshot records broad table-level grants on `public.event_submissions`, including excess DELETE/UPDATE/TRUNCATE privileges to anon and authenticated. RLS policies limit row operations but do not make unnecessary ACL grants good least-privilege design; in particular, TRUNCATE is not row-filtered by RLS.

A later forward migration `20261201140000_revoke_unused_anon_dml.sql` revokes anon SELECT/UPDATE/DELETE on `event_submissions` while preserving anon INSERT. Its source does not revoke anon TRUNCATE, nor does it reduce authenticated table-level grants.

A further global forward migration `20261202000200_enforce_anon_least_privilege_defaults.sql` adjusts anon defaults/privileges, but its presence in repository source alone does not prove production activation. Do not claim these grants are fixed in production without a fresh live ACL query.

### 2. Review writes lack the intended MFA/live-session trigger in the recorded live audit

The 1 Dec Phase 5–6 production audit records that the College Admin UPDATE/DELETE review path had no AAL2/live-session trigger at that snapshot.

The repository migration `20261201110000_phase3_event_submission_review_mfa_guard.sql` installs BEFORE UPDATE OR DELETE triggers and preflights for both:
- `public.require_live_admin_session_for_sensitive_writes()`;
- `public.require_admin_aal2_for_sensitive_writes()`.

It deliberately does not guard public INSERT. It depends on the Phase 3 helper chain being present first. The audit snapshot reports no event-submission triggers at that time, and Phase 3 helper functions were absent in the separate production preflight. Therefore do not state that moderation writes are MFA-protected in production.

### 3. Event submission rate limit was not active in the recorded live audit

The earlier PR #40 SQL source implements a per-email 3/hour trigger. A newer migration `20261201100000_phase_event_submission_rate_limit.sql` implements normalized-email rate limiting. The recorded live audit found no event-submission rate-limit trigger/function or normalized-email/time index. Do not state that this abuse control is active in production.

### 4. Small live data set and overlapping checks

The recorded read-only production audit found two rows in `event_submissions` and several overlapping legacy CHECK constraints, including duplicate HTTPS and length checks. Do not drop or rewrite any checks until exact source provenance and live dependencies are reconciled.

## Approval workflow behavior to validate before activation

The current browser admin client performs approval as two separate requests:
1. Insert a new row into `public.events` using the submitted content.
2. Update the original `event_submissions` row to `approved` with `reviewed_at`.

This is not atomic. If event insertion succeeds but the submission update fails, the event may already be public while the submission still appears pending. Retrying approval may create a duplicate event unless a uniqueness/idempotency guard exists. This is a source-level workflow risk; no production duplicate was inferred.

A robust future implementation should move approval into a single transactional database RPC or trusted server endpoint with:
- row lock / pending-state check;
- exactly-once event creation tied to submission ID;
- atomic status/review timestamp update;
- explicit reviewer identity;
- college/super-admin authorization enforced server-side;
- AAL2 and live-session verification;
- idempotent retry response.

Do not implement this as an ad hoc production patch. It needs a reviewed forward migration, test coverage for concurrent/retried approvals and an audited deployment plan.

## Evidence matrix

| Area | Evidence | Assessment |
|---|---|---|
| Public pending INSERT | College-scoped RLS migration source | Intended path documented |
| College-scoped SELECT/UPDATE/DELETE | Revised migration source | Source-level authorization model documented |
| Super Admin access | Super Admin policy and later revised policy | Source-level role path documented |
| MFA/live session | Phase 3 event-submission guard source | Production activation not proven |
| Anon excess ACL | Hosted snapshot + later revoke source | Must recheck live grants; revoke source incomplete for TRUNCATE |
| Authenticated excess ACL | Hosted snapshot | Remains a least-privilege review item |
| Rate-limit trigger | PR #40 and Phase 3 follow-up sources | Recorded live audit says absent |
| Atomic approval | Current browser client uses separate insert/update | Workflow idempotency/atomicity risk |
| Historical bootstrap SQL | Phase 29–31 findings | Original hosted SQL provenance unresolved |

## Recommended safe next work

1. Perform a fresh read-only live query of grants, RLS policies, triggers, functions, indexes, constraints and the two current submission rows.
2. Compare the exact hosted ACL state against the final intended policy model; explicitly include TRUNCATE and authenticated grants.
3. Reconcile Phase 3 helper chain and event-submission guard prerequisites before any MFA activation.
4. Design and test a transactional, idempotent approval RPC in isolated CI PostgreSQL fixtures.
5. Keep public INSERT intact and test anonymous submissions separately from admin review.
6. Do not replay historical October bootstrap or moderation migrations.

## Safety decision

- Documentation-only branch and draft PR.
- No production SQL, schema, RLS, table ACL, data, migration ledger, Auth, Storage, Edge Function, secret, Cloudflare resource or deployment changed.
- No migration applied, repaired, reordered or replayed.
- Do not run `supabase db push`, `--include-all`, migration repair, SQL Editor replay or manual ledger edits based on this report.
- Production activation remains blocked pending complete migration provenance, fresh live ACL verification, transactional approval design, backups and explicit approval.
