# Phase 34 — Event Approval RPC Identity and Privilege Boundary (2026-12-02)

## Scope

Review the existing event-table RLS policies and Phase 3 trigger guards to identify the exact identity boundary a future transactional approval RPC must preserve. Documentation only.

## Existing event write policy

Source: `supabase/migrations/20261112_multi_college_platform.sql`, blob `30f4dfc46cf8334c3615c3968a25c1fbbc4ec375`.

The migration defines:
- Super Admin INSERT/UPDATE/DELETE policies based on `is_super_admin()`.
- College Admin INSERT/UPDATE policies requiring `is_college_admin()` and `college_id = current_college_id()`.
- Active status is embedded in `is_super_admin()`, `is_college_admin()`, and `current_college_id()` helper implementations through active profile/college checks.

The event table policy is a tenant boundary, but it is not a substitute for the submission-row authorization check. A future RPC must independently verify the submission's college and the actor's current role before inserting an event.

## Existing Phase 3 event triggers

Source files:
- `20261130000200_phase3_admin_mfa_enforcement.sql`, blob `97b8769f4042293b519ed1e3c23cd7868398c68d`
- `20261130000300_phase3_inactive_admin_mfa_guard.sql`, blob `6599de2e14e7ed23d58ec1c22d9016dcffedd0b6`
- `20261130000400_phase3_admin_session_revocation.sql`, blob `e9b6a4ffbe1b3c580e1df7117222c5c6e2eacb06`
- `20261201110000_phase3_event_submission_review_mfa_guard.sql`, blob `593c3f1ab4254da66ac4f547791039351f6609fa`

Phase 3 installs AAL2 and live-session BEFORE triggers on event writes, and the event-submission follow-up installs those checks on submission UPDATE/DELETE. The helper functions explicitly return without admin checks when `auth.uid()` is NULL. That behavior is intended to avoid blocking trusted migration/service contexts, but it creates a critical design requirement for any future SECURITY DEFINER approval endpoint.

## Critical identity-boundary finding

A SECURITY DEFINER PostgreSQL function does **not** automatically create a caller identity. It runs with the function owner's database privileges while request JWT claims remain the caller's claims. If an Edge Function invokes the RPC using a service-role client without forwarding the user's JWT, `auth.uid()` is NULL.

The current Phase 3 trigger helpers intentionally bypass admin AAL2/live-session checks for a NULL `auth.uid()`. Therefore, a future approval RPC that relies only on those table triggers could be called through a service-role path without those trigger-level identity checks. This is not proof of an existing exploit or a currently deployed RPC; no approval RPC exists in the reviewed source search. It is a mandatory control for the design.

### Required RPC rules

1. Require `auth.uid()` to be non-NULL and reject service-role/no-user-context calls for user-initiated approval.
2. Derive the actor exclusively from `auth.uid()`; never accept a user ID, role, college ID, or reviewer identity from request parameters.
3. Re-read the actor's active `profiles` row inside the transaction.
4. For College Admin, require the submission college to equal the active assigned college; for Super Admin, require an active Super Admin profile.
5. Explicitly enforce AAL2 from the caller JWT and verify the caller's `session_id` maps to a live `auth.sessions` row. Do not rely on a trigger that intentionally bypasses NULL user identity.
6. Keep the RPC EXECUTE grant narrow: revoke from PUBLIC/anon; grant only to authenticated. Confirm function owner, SECURITY DEFINER status, empty search_path, and all object references schema-qualified.
7. Never let a service-role Edge Function provide a shortcut that bypasses these checks. If an Edge Function is required, it must validate the original bearer token, AAL2 and session ID, then pass a verifiable actor context using a design that cannot be forged by browser clients. Prefer the authenticated PostgREST invocation when feasible.
8. Lock the pending submission row and perform event insert plus status transition in one transaction with a unique source-submission relationship.
9. Add an explicit audit record with actor ID and source submission ID; do not log secrets or student personal data.

## Trigger interaction and sequencing

- The event table's Phase 3 trigger will execute during the RPC's event INSERT.
- The submission's Phase 3 trigger will execute during the RPC's status UPDATE.
- Trigger checks are defense in depth; the RPC must still enforce its own caller and college authorization before performing either operation.
- Ensure trigger ordering remains live-session first, then AAL2, as encoded by the existing `aaa_...` and `require_admin_aal2_...` trigger names.
- Phase 3 helper migrations must be active before any new approval function is activated.
- Do not create an alternate privileged function or Edge Function that accepts caller-supplied actor identity.

## Test cases added to the Phase 33 acceptance matrix

| Invocation | Expected result |
|---|---|
| Authenticated matching College Admin, AAL2 and live session | Allowed for own college |
| Authenticated Super Admin, AAL2 and live session | Allowed |
| Authenticated College Admin for another college | Denied |
| Authenticated admin with AAL1 | Denied |
| Authenticated admin with revoked/missing session | Denied |
| Ordinary authenticated user | Denied |
| Anonymous caller | Denied |
| Service-role call with no end-user JWT / NULL auth.uid() | Denied |
| Caller-supplied actor ID differs from auth.uid() | Parameter ignored or request rejected |
| Trigger helper sees NULL auth.uid() in a privileged RPC context | RPC-level guard must already have denied the request |
| Direct event insert outside approval RPC | Existing event RLS and Phase 3 trigger protections remain enforced |

## Production evidence and limits

The 2026-12-02 read-only audit reported that the Phase 3 helper functions and event-submission triggers are absent from production. The hosted migration ledger remains unreconciled. The event policy and guard files above are source-level evidence only, not evidence of production activation.

The latest source review did not find an event-approval RPC. Current browser code still performs direct event INSERT and submission UPDATE as two separate requests, as documented in Phase 33.

## Safety

- Documentation-only branch and draft PR.
- No application source, tests, migrations, database schema/data/grants/policies, migration ledger, Auth, Storage, Edge Functions, secrets, Cloudflare or deployment changed.
- No production SQL, migration apply/repair/replay, merge or deploy performed.
