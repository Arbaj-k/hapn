# Phase 41 — Workflow-to-Privilege Matrix (2026-12-02)

## Purpose

Translate the live ACL/RLS inventory into workflow-specific permission requirements before drafting any production grants. Evidence combines the 2026-12-02 read-only catalog inventory with current-main client call sites. This is a source-level proposal, not proof that every code path is currently deployed or reachable.

No production changes were made.

## Key distinction

Supabase anonymous Auth users execute SQL as the PostgreSQL `authenticated` role with an anonymous JWT claim. They are not the SQL `anon` role. Hapn's anonymous-chat policies deliberately inspect `auth.jwt()->>'is_anonymous'`; any ACL cleanup must preserve that flow.

## Workflow matrix

| Table | Observed application operations | Candidate browser ACL | Critical row-policy boundary |
|---|---|---|---|
| `campus_posts` | SELECT, INSERT, UPDATE, DELETE | authenticated: SELECT/INSERT/UPDATE/DELETE | Own post / own college; College Admin moderation only in own college |
| `campus_post_saves` | SELECT, INSERT, DELETE | authenticated: SELECT/INSERT/DELETE | Own user_id and permitted post |
| `campus_post_reports` | SELECT, INSERT | authenticated: SELECT/INSERT | Own reporter_id; same-college visible post |
| `campus_connect_requests` | SELECT, INSERT; response through RPC | authenticated: SELECT/INSERT | Requester/owner participants; same-college active post; response via guarded RPC |
| `campus_notifications` | SELECT, UPDATE | authenticated: SELECT/UPDATE | Own user_id only |
| `campus_member_private` | SELECT; profile update via RPC | authenticated: SELECT (plus only any separately proven direct write) | Own row or approved connection; do not expose contact details broadly |
| `campus_members` | SELECT; profile update via RPC | authenticated: SELECT (plus only any separately proven direct write) | Own profile; Super Admin visibility |
| `chat_messages` | SELECT, INSERT; moderation UPDATE in legacy/dev tool | authenticated: SELECT/INSERT; moderation UPDATE only if supported admin tool is confirmed | Anonymous Auth claim, open room, own user_id; message not deleted; moderator authorization |
| `chat_private_conversations` | SELECT; matchmaking via RPC | authenticated: SELECT | Only user_a/user_b participants |
| `chat_private_messages` | SELECT, INSERT; moderation UPDATE in legacy/dev tool | authenticated: SELECT/INSERT; moderation UPDATE only if moderation surface is production-supported | Active conversation participant; sender_id = auth.uid; anonymous Auth claim |
| `chat_reports` | INSERT/SELECT; moderation UPDATE in legacy/dev tool | authenticated: INSERT/SELECT; UPDATE only if supported moderation UI is confirmed | Anonymous reporter owns report; message exists |
| `chat_private_reports` | INSERT/SELECT; moderation UPDATE in legacy/dev tool | authenticated: INSERT/SELECT; UPDATE only if supported moderation UI is confirmed | Anonymous reporter is conversation participant; message exists |
| `events` | Public SELECT; admin CRUD | anon: SELECT; authenticated: SELECT/INSERT/UPDATE/DELETE | Published public events; own-college College Admin; Super Admin |
| `fests` | Public SELECT; admin CRUD | anon: SELECT; authenticated: SELECT/INSERT/UPDATE/DELETE | Published public fests; own-college College Admin; Super Admin |
| `event_submissions` | Public INSERT; admin SELECT/UPDATE; Super Admin review | anon: INSERT; authenticated: INSERT/SELECT/UPDATE (verify whether authenticated public-form insert is required) | Pending + unreviewed + active college; own-college College Admin; Super Admin |
| `profiles` | Self/Super Admin SELECT; Super Admin management | authenticated: SELECT/INSERT/UPDATE/DELETE only where each admin provisioning workflow requires it | Self-read; Super Admin; student role and verification fields protected |
| `admins` | Own admin-row SELECT | authenticated: SELECT | Own user_id |
| `admin_audit_log` | Super Admin SELECT; server writes | authenticated: SELECT; service_role: INSERT/SELECT | Super Admin read; server-side append path |
| `admin_invitations` | Super Admin management | authenticated: SELECT/INSERT/UPDATE/DELETE | Super Admin only |

## Anon-role candidate

The six live anon-overgranted tables require separate least-privilege treatment:

- `chat_rooms`: SELECT only for open rooms.
- `college_email_domains`: SELECT only for active domains.
- `colleges`: SELECT only for active colleges.
- `event_archive`: no anon policy found; remove browser access unless a concrete public route is identified.
- `event_submissions`: INSERT only; preserve the public submission workflow.
- `fests`: SELECT only for published rows.

Do not apply the candidate matrix without verifying public pages and API calls across all routes.

## Important mismatches / open questions

1. The public campus board has a public-mode path using `get_public_campus_board_posts` RPC, while signed-in board views query tables directly. Keep those paths separate.
2. `campus_posts` deletion and `campus_post_saves` deletion are real UI operations; a blanket authenticated DELETE revoke would break them.
3. `campus_notifications` read marking uses direct UPDATE and must remain available only for the user's own rows.
4. `campus_connect_requests` response is performed through `respond_to_campus_connect_request`, not direct table UPDATE in the inspected client.
5. Anonymous-chat participants use authenticated Postgres role with anonymous JWT claim. Do not mistake these for `anon` grants.
6. The old/dev moderation page directly updates chat reports/messages and queries message tables. Confirm whether this tool is still deployed and supported before retaining moderation UPDATE grants.
7. `college_feature_flags` has public-read RLS policies but no browser ACL in the live catalog. No matching direct client call was found in the targeted code search. Confirm whether the feature is unused, RPC-backed, or missing its intended grant.
8. Event-submission form source was not found through the targeted exact search. The production RLS policy allows anon and authenticated INSERT, but the actual client role path should be confirmed before changing grants.
9. `profiles` and `campus_members` are central to signup, verification and admin login. Do not reduce their grants until Phase 4 provisioning and every client/trigger/RPC path are reconciled.

## Safe implementation sequence

1. Add tests for the observed current workflows in isolated PostgreSQL/Supabase fixtures.
2. Test anonymous Auth JWT separately from SQL `anon`.
3. Test own-college and cross-college Campus Board read/update/delete boundaries.
4. Test notification own-row update, participant connection reads, approved contact reads, and guarded RPC response.
5. Test event public read, submission pending insert, College Admin own-college review, and Super Admin review.
6. Test anonymous chat read/insert and moderation path with realistic claims.
7. Generate a per-table grant plan from proven call sites and RLS policies; include browser non-row privileges (TRUNCATE, REFERENCES, TRIGGER, MAINTAIN) as a separate universal deny list.
8. Reconcile exact hosted migration provenance and owner-specific default ACL coverage before preparing a migration.
9. Obtain explicit approval before any production grant or policy change.

## Stop conditions

No `db push`, `--include-all`, migration repair, SQL replay, manual ledger edits, role-membership changes, production ACL/RLS changes, or deployment are part of this phase.
