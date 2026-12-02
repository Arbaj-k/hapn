# Phase 42 — Campus Board ACL Call-Site Audit (2026-12-02)

## Scope

Focused review of current-main browser call sites and the source migrations that define Campus Board behavior. This is a code-path inventory, not a production permission change or proof that every migration is active in the hosted database.

Reviewed:
- `connect/board/index.html`
- `connect/notifications/index.html`
- `js/send-message.js`
- `20261115000300_campus_connect_original_backend.sql`
- `20261115000500_privacy_hardening_campus_board.sql`
- `20261126000200_revoke_anon_private_campus_reads.sql`

## Direct browser operations observed

| Relation | Operation | Call-site evidence | Minimum candidate |
|---|---|---|---|
| `campus_posts` | SELECT | Board list, college-filtered; notification page list | authenticated SELECT |
| `campus_posts` | INSERT | Post creation flow in board client | authenticated INSERT |
| `campus_posts` | UPDATE | Post edit flow in board client | authenticated UPDATE |
| `campus_posts` | DELETE | `removePost`, filtered by post id and current user id | authenticated DELETE |
| `campus_post_saves` | SELECT | Load saved post IDs for current user | authenticated SELECT |
| `campus_post_saves` | INSERT / DELETE | `toggleSave` | authenticated INSERT / DELETE |
| `campus_post_reports` | SELECT | Load reported post IDs for current user | authenticated SELECT |
| `campus_post_reports` | INSERT | `report` | authenticated INSERT |
| `campus_connect_requests` | SELECT | Load requests where current user is requester or owner | authenticated SELECT |
| `campus_connect_requests` | INSERT | `createRequest` inserts a request and returns it | authenticated INSERT |
| `campus_connect_requests` | UPDATE | No direct browser update observed; response uses RPC | no direct UPDATE justified by inspected call sites |
| `campus_notifications` | SELECT | Load own notification list | authenticated SELECT |
| `campus_notifications` | UPDATE | `markAllRead` updates own unread rows | authenticated UPDATE |
| `campus_member_private` | SELECT | Current user's WhatsApp phone; connection-gated contact lookup | authenticated SELECT |
| `campus_members` | SELECT | Current member details and college mapping | authenticated SELECT |
| `colleges` | SELECT | Resolve selected college name and active college lists | anon/authenticated SELECT where public discovery is intended |

## RPC paths (not direct table grants)

- `get_public_campus_board_posts(uuid)`: public-mode board feed uses this RPC rather than direct `campus_posts` access. Its public result is an intentionally limited projection.
- `get_public_campus_board_colleges()`: public college discovery uses the public RPC.
- `respond_to_campus_connect_request(uuid,boolean)`: response is executed through a SECURITY DEFINER RPC. The inspected browser code does not directly update request rows.
- `update_campus_member_profile(text,text,text)`: member profile edits are performed through the RPC, not direct writes to `campus_members` or `campus_member_private`.

The RPC execute grants and their internal authorization checks must be tested separately from table ACLs. Revoking direct table UPDATE must not accidentally revoke the authenticated RPC path.

## Sensitive data boundary

The source policy intent is that private WhatsApp contact is visible to the owner and after an explicitly approved connection. The public board feed must not return private phone numbers. Keep `campus_member_private` separate from public feed access. The public feed RPC and private contact lookup require distinct tests for:
- unauthenticated visitor;
- authenticated, verified member of the same college;
- member from another college;
- requester before approval;
- requester after approval;
- owner;
- inactive/unverified member.

## Least-privilege candidate (not an apply plan)

| Role | Candidate access |
|---|---|
| SQL `anon` | No direct SELECT on private Campus Board tables. Public board and college discovery only through explicitly granted safe RPCs; public post image reads are Storage-policy controlled. |
| `authenticated` verified member | SELECT/INSERT/UPDATE/DELETE on `campus_posts` as required by own-post flows; SELECT/INSERT/DELETE on saves; SELECT/INSERT on reports; SELECT/INSERT on connection requests; SELECT/UPDATE on own notifications; SELECT on member/private relations as constrained by RLS. |
| College Admin | No automatic cross-college bypass. Any moderation capability must be separately identified in policies/RPCs and scoped to assigned college. |
| Super Admin | Only the explicit admin policies/RPCs; not a reason to broaden student table ACLs. |
| `service_role` | Server-only operations; never expose this key or role to browser clients. |

## Critical observations

1. The UI's `removePost` and `toggleSave` make authenticated DELETE a real requirement for those relations; row-level policies must constrain it to the current user's own rows.
2. Connection-request response is RPC-based. Direct UPDATE on `campus_connect_requests` is not justified by the reviewed browser call sites.
3. Notification mark-read is a direct UPDATE and must remain available to authenticated clients only with own-row RLS.
4. Profile edits use SECURITY DEFINER RPCs. Direct UPDATE on member/private tables is not established by the inspected call sites.
5. The anonymous public feed uses RPCs, not direct SELECT on private tables. Keep SQL `anon` distinct from anonymous Auth sessions.
6. `connect/notifications/index.html` contains the same direct query patterns as the board page; do not audit only one route.
7. `js/send-message.js` reads the signed-in user's own private phone number; it does not justify broad public reads.

## Required isolated tests before ACL migration

- Verify every direct operation above under authenticated role and matching JWT claims.
- Verify owner-only post DELETE and save DELETE succeed; another user's row cannot be deleted.
- Verify notification UPDATE affects only the caller's unread notifications.
- Verify request INSERT succeeds for an eligible same-college post; direct request UPDATE is denied; authorized response RPC succeeds.
- Verify profile RPC updates allowed profile fields while direct table writes remain denied unless separately needed.
- Verify public RPC returns only approved public fields and never phone numbers or private contact columns.
- Verify cross-college reads and pre-approval contact reads are denied.
- Verify anonymous Auth sessions are tested as `authenticated`, not as SQL `anon`.

## Safety / deployment gate

This audit adds no SQL migration and makes no production changes. Do not infer a final grant list from the source snippets alone. Reconcile the hosted migration ledger and exact SQL provenance first, confirm all live routes and RLS policies, then run disposable runtime tests. No `db push`, migration repair, SQL replay, manual ledger edits, ACL/RLS change, or deployment is authorized by this phase.
