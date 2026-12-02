# Phase 33 — Event Approval Idempotency and Failure-Mode Proof (2026-12-02)

## Scope

Trace the exact current `js/submissions-admin.js` approval/rejection path and define failure-mode acceptance criteria. Documentation only; no code or database changes.

## Exact current implementation

Source file: `js/submissions-admin.js`
Current main blob: `2bda3d653f5f3b287f567fcc250f0173fd7fddd6`.

The current `review(id, approve)` function:

1. Finds a submission in the page's in-memory `rows` array and returns unless its cached status is `pending`.
2. For approval, checks that `college_id` is present.
3. Inserts a new row into `public.events` with copied submission fields and `is_published: true`.
4. Separately updates `public.event_submissions` to `approved` with `reviewed_at`, filtered by `id` and `status='pending'`.
5. Does not request the updated row with `.select()` and does not verify that exactly one submission row was updated.
6. On an error, displays a notice and re-enables the button; on success, toasts and reloads.

The reject path skips event insertion and performs only the separate status update. It also does not verify that one row was updated.

## Confirmed failure modes from the code sequence

### A. Event insert succeeds; submission update fails

The public event has already been created and published. The submission remains pending if its status update fails. The UI reports failure and allows another attempt. Because no event/submission idempotency key is stored or checked in this client flow, a retry can create another public event.

This is a concrete non-atomicity/idempotency gap in the source sequence.

### B. Concurrent reviewer actions

Two tabs/reviewers can both hold a cached `pending` row. Both can pass the client-side check and attempt an event insert before either submission status update takes effect. The later conditional update can affect zero rows, but the client does not inspect affected-row count. Both event inserts may therefore succeed if the `events` RLS/constraints permit them.

The database must serialize review by locking the submission row and rechecking pending status within one transaction; client-side cached state is not a concurrency control.

### C. Conditional update affects zero rows

The status update is filtered by `id` and `status='pending'`, but the response is checked only for `error`. Supabase/PostgREST may return no error for a successful statement affecting zero rows. The UI can therefore report success even if another reviewer already changed the submission status or the row is no longer eligible.

Require `.select('id,status')` and exactly one returned row for any client-side conditional transition; server-side transaction remains the authoritative control.

### D. Event insertion and review status have separate authorization boundaries

The browser directly calls `events.insert()` and `event_submissions.update()`. The two tables' RLS policies may independently allow or deny the calls. This increases the number of partial states and makes a future role-policy change capable of breaking only half of approval. A single database function should check caller authority and perform both operations atomically.

## Proposed transactional contract

Implement one narrowly scoped database function, e.g. `public.approve_event_submission(uuid)`, with SECURITY DEFINER only if its full authorization contract is explicit and its EXECUTE grant is restricted to authenticated users. The function must:

1. Derive actor identity from `auth.uid()`; never accept caller-supplied reviewer identity or role.
2. Require an active genuine admin profile; permit Super Admin or an active College Admin whose assigned college equals the submission's college.
3. Enforce AAL2 and a live Auth session for the actor using the reviewed Phase 3 helpers.
4. Lock the target row with `SELECT ... FOR UPDATE`.
5. Recheck `status='pending'` after acquiring the lock.
6. Validate non-null active college and all event fields/constraints.
7. Insert the public event and associate it with the source submission through a unique `source_submission_id` (or equivalent unique idempotency key).
8. Update the submission to approved, recording reviewer ID/time and the created event ID.
9. Commit the event insert and status transition in the same transaction.
10. On retry, return the already-associated event for an already-approved submission; do not create a second event.
11. Reject inconsistent states (e.g. approved without an associated event) with an explicit integrity error and audit event; do not silently republish.

Implement rejection as a parallel transactional transition that locks the pending row, verifies the same caller/college/AAL2/live-session authority, updates it exactly once, and records reviewer/time/reason. No event is inserted.

Do not add a uniqueness constraint until existing event/submission rows have been checked for a safe backfill and duplicates. The migration must include a read-only duplicate preview and a separately reviewed backfill strategy.

## Required automated runtime tests

Run against an isolated PostgreSQL/Supabase fixture, never production:

| Scenario | Expected result |
|---|---|
| Matching College Admin approves own college pending submission | One event, one approved submission, linked IDs |
| College Admin attempts another college's submission | Denied; no event/status change |
| Super Admin approves eligible pending submission | One event and one approved submission |
| Ordinary authenticated user / anon calls approval RPC | Denied |
| Admin without AAL2 | Denied; no writes |
| Admin with stale/revoked session | Denied; no writes |
| Two concurrent approvals of same submission | Exactly one event; both responses resolve to same event or one explicit already-processed result |
| Event insert constraint fails | Entire transaction rolls back; submission remains pending |
| Submission status update fails | Entire transaction rolls back; no public event remains |
| Retry after successful approval | Returns same event; no duplicate |
| Reject twice / concurrent reject | One state transition; no false success |
| Approval after rejection | Denied; no event |
| Rejection after approval | Denied; existing event preserved |
| Missing/inactive college | Denied; no event |
| Legacy row with null college | Explicit Super Admin remediation path; never implicit publication |

Also test public submission INSERT independently to ensure the new moderation function does not inadvertently block anonymous/guest submissions.

## Operational sequencing

- Phase 3 AAL2/live-session helper migrations must be active and verified before enabling the approval RPC.
- Reconcile the hosted migration ledger before preparing any production migration.
- Review existing `events` and `event_submissions` constraints, RLS, grants, indexes and duplicate candidates from a read-only snapshot.
- Use isolated runtime fixtures and concurrency tests.
- Deploy UI and RPC as a coordinated release with a compatibility plan; the old direct-insert client path must not remain a fallback that bypasses the transactional contract.
- Confirm rollback behavior before any production rollout.

## Evidence and limitations

- The UI source above is fetched from current `main`; it proves the client-side sequence and missing returned-row verification.
- Existing RLS migration source proves intended role/college policy shape, but does not prove those migrations are active in production.
- Latest read-only production audit reports legacy browser-role grants including `TRUNCATE` on `event_submissions`; recheck exact live grants immediately before any remediation.
- This report does not claim a production exploit was exercised or that duplicate events have actually occurred. It documents a reproducible failure mode from the current source sequence.

## Safety

- Documentation-only branch and draft PR.
- No app code, tests, migration files, database schema/data/grants/policies, migration ledger, Auth, Storage, Edge Functions, secrets, Cloudflare or deployments changed.
- No production SQL, migration apply/repair/replay, merge or deploy performed.
