# Phase 36 — Event Approval Idempotency Data Model and Safe Backfill (2026-12-02)

## Scope

Documentation-only review of the event/submission relationship needed to make approval transactional and retry-safe. This phase does not implement an RPC or alter database objects.

## Source evidence

1. Base event table: `supabase/schema.sql`, blob `bdb2a2719a8908975154542cc6fcbd9a445b0a85`.
   - `public.events.id` is a UUID primary key.
   - The recovered base definition has no `source_submission_id`, `submission_id`, or other submission-origin key.
   - The later college platform migration adds `college_id` and tenant-scoped event policies; it does not add a submission-origin key.
2. College-scoped submission migration: `supabase/migrations/20261129000100_scope_event_submissions_to_college_admins.sql`, blob `8360a4c9ceda91dc96aa298c6f00bfc06a99d791`.
   - Adds `college_id`, a college/status/created index, and role-scoped SELECT/UPDATE policies.
   - Does not add an event foreign key or idempotency key.
3. Follow-up moderation policy: `supabase/migrations/20261129120000_college_scoped_event_submission_review.sql`, blob `40e3172706e5dc015e32010c7732130c9477aea0`.
   - Adds/reasserts college-scoped review policies, not a durable event link.
4. Current approval client: `js/submissions-admin.js`, blob `2bda3d653f5f3b287f567fcc250f0173fd7fddd6`.
   - Inserts an event from cached submission fields.
   - Then separately updates submission status/reviewed_at.
   - Does not save the created event ID on the submission, request affected-row data for the status update, or use a unique source key.
5. The original hosted `event_submissions` bootstrap SQL remains unrecovered exactly. Therefore this report does not claim that every possible legacy column is absent from the live table; it records only what the reviewed tracked source and current client establish.

## Confirmed design gap

The reviewed event schema has no submission-origin uniqueness key, and the current browser flow does not persist an event ID back to the submission. Consequently, the client has no durable way to determine whether a previous approval attempt already created the event.

The split INSERT/UPDATE sequence from Phase 33 therefore remains non-idempotent:
- insert succeeds, status update fails → retry may publish a second event;
- concurrent reviewers can both insert before either status transition;
- a conditional update that affects zero rows is not distinguished from a successful one by the current client.

No duplicate production event or exploit is asserted; these are code-path failure modes.

## Data model options

### Preferred: durable approval ledger

Introduce a dedicated private table such as `event_submission_approvals` with:
- `submission_id` as PRIMARY KEY / UNIQUE FK to `event_submissions(id)`;
- `event_id` as UNIQUE FK to `events(id)`;
- `reviewed_by` from `auth.uid()`;
- `reviewed_at` and immutable outcome;
- restrictive RLS and no browser INSERT/UPDATE/DELETE grants;
- writes only from the transactional approval/rejection RPC.

Why this is safer than only adding `events.source_submission_id`:
- Existing UI permits deletion of non-pending submissions. Deleting a source row can erase a simple FK-based idempotency anchor if configured with `ON DELETE SET NULL`.
- A durable approval ledger can preserve the source-to-event relationship and audit trail even if a separate retention policy later removes submission payloads.
- A unique submission key serializes the invariant at the database boundary.

Alternative: add a nullable unique `events.source_submission_id` FK and prohibit deletion of approved source submissions. This is simpler, but the deletion policy and retention semantics must be explicitly changed and tested first.

Do not implement both alternatives blindly. Choose one canonical invariant and document its deletion/retention behavior.

## Transactional RPC contract

A future `approve_event_submission(uuid)` must:
1. Reject `auth.uid() IS NULL` before any write; derive actor solely from `auth.uid()`.
2. Enforce active Super Admin or matching-college College Admin, AAL2, and a live Auth session.
3. Lock the submission row with `SELECT ... FOR UPDATE`; verify it is still pending and has a valid active college.
4. Check the unique approval ledger key. If already approved, return the same event ID; never insert another event.
5. Insert the published event and approval-ledger row, then transition the submission to approved in the same transaction.
6. Treat any failed insert, ledger write, or state transition as a transaction failure; no partial publish.
7. Reject contradictory state (approved with no durable event mapping, or rejected then approved) with a controlled integrity error and audit trail.
8. Return the exact event ID and resulting status. The client must display success only after receiving this result.

A future rejection RPC must use the same actor/session rules and row lock, write the rejection outcome atomically, and prevent an approval/rejection race.

## Safe backfill and rollout sequence

1. Reconcile exact hosted `event_submissions` DDL and current production columns first; historical bootstrap is still unresolved.
2. Read-only inventory all approved/rejected/pending submissions, all events, and any existing audit evidence. Do not infer source links by matching titles, dates, or poster URLs.
3. Identify existing duplicates and ambiguous event/submission pairs for manual review; never auto-link on fuzzy matches.
4. Add new ledger table and indexes in a forward-only migration with least-privilege grants/RLS.
5. For existing approved rows, backfill only when an immutable event ID is established from reliable audit evidence; otherwise mark as legacy-unlinked and require human review.
6. Deploy and test the RPC before switching the UI; keep the old path disabled or gated to prevent concurrent old/new approval writes.
7. Switch browser code to one RPC call; verify exact returned row/event ID and handle idempotent retry.
8. Run concurrency, rollback, cross-college, inactive-college, AAL1, revoked-session, NULL-identity, rejection-race, and duplicate-retry tests in isolated PostgreSQL/Supabase.
9. Only after the hosted migration ledger is reconciled and explicit approval is granted, plan production activation.

## Acceptance invariants

- At most one published event per source submission.
- One submission cannot map to multiple events.
- Repeating an approval returns the same event ID.
- Two concurrent approvals serialize to one event.
- Event insert + approval record + status transition commit or roll back together.
- No caller-supplied actor/role/college identity is trusted.
- College Admin cannot approve another college's submission.
- Legacy unlinked approved submissions remain unchanged until evidence-based reconciliation.
- Deleting submission payloads cannot silently erase the approval audit/idempotency record.

## Safety and status

- Documentation-only branch; no application code, SQL migrations, tests, production schema/data/grants/policies, migration ledger, Auth, Storage, Edge Functions, secrets, Cloudflare or deployment changed.
- No production SQL, migration apply/repair/replay, data backfill, PR merge or deployment performed.
- PR remains draft pending review; CI status must be checked separately.
