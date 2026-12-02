# Phase 28 — Anonymous Chat Original SQL Source Recovery

Date: 2026-12-02  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`  
Scope: historical Git source, setup notes, and previously recorded read-only live-catalog evidence. No production mutation.

## Executive result

Phase 28 strengthens the provenance record for the early anonymous-chat ledger entries:

- **Historical manual-application evidence exists.** The retained setup note says the initial public chat schema, RLS, rate-limit trigger, Realtime publication, random private-chat tables/RPCs, private reports and admin read policy were applied to the correct Hapn Supabase project.
- **Three development SQL artifacts were recovered with exact Git blob identities.** They are explicitly development/manual-application drafts, not proven copies of the SQL executed in production.
- **Later live-effect evidence exists.** The read-only production reconciliation recorded the resulting chat tables, Realtime publication, participant policies, matching controls, expiry job and later moderation restrictions.
- **No exact original SQL body has been tied to any of the early hosted chat migration versions.** The hosted migration ledger contains version/name metadata, not SQL text or a body checksum.

**Disposition:** retain the early chat rows as historically applied / live effects observed, but exact hosted SQL provenance unresolved. Do not replay development drafts or repair the ledger.

## 1. Historical application record

The retained `dev/anonymous-chat-setup.md` (Git blob `e1d6876a9f32e822e041051907fe051a9c99d2a0`) explicitly records:

1. Initial public chat tables, RLS policies, a rate-limit trigger and Realtime publication were already applied to the Hapn Supabase project.
2. Random private-chat migration objects were applied to that project: `chat_match_queue`, `chat_private_conversations`, `chat_private_messages`, related RLS policies and RPCs.
3. A follow-up added `chat_private_reports`, participant-only report insertion and admin-only report updates.
4. The `chat_private_messages` table was added to `supabase_realtime`.
5. `chat_match_start(text)` was subsequently hardened so a waiting user keeps their queue position while polling; anon cannot execute the RPC, authenticated can, with anonymous-session validation inside the function.
6. The `chat_admin_read_messages` policy was applied and checked in `pg_policies`.

This is direct historical operator documentation of manual application, but it does not contain the original public-chat setup SQL, a deployed artifact identifier, or a hash connecting a body to a hosted migration version.

## 2. Recovered development SQL artifacts

### A. Public chat schema draft

- Path: `dev/anonymous-chat-schema.sql`
- Git blob: `d6d7c3e493d3598eabc63dab56c0fee1675fe4a7`
- Contents: `chat_rooms`, `chat_messages`, `chat_reports`, basic constraints/index, RLS policies and browser grants.
- Header explicitly says DEVELOPMENT ONLY and says not to run against production without explicit approval.

Important limits:
- This draft does not include the original rate-limit trigger that the setup note says was applied.
- It does not execute a Realtime publication change; it says Presence is client-channel configured.
- It cannot be identified as the original body of hosted `create_anonymous_chat_tables`, `restrict_chat_policies_to_anonymous_sessions`, or `enable_realtime_for_anonymous_chat_messages`.

### B. Random private-chat migration draft

- Path: `dev/anonymous-chat-random-match-migration.sql`
- Git blob: `a5e3d562eb6cb07c080957c563a26a36eab80790`
- Contents: `chat_match_queue`, `chat_private_conversations`, `chat_private_messages`, participant/admin policies, `chat_match_start(text)`, `chat_match_leave()`, advisory-lock matching and explicit anonymous-JWT validation.
- Header calls it a migration draft and says it must be reviewed before application.
- It explicitly warns that the public `chat_messages` policies and client routing must be updated together so public Campus Lounge messages cannot expose private chats.
- It leaves adding `chat_private_messages` to `supabase_realtime` as a separate manual step.

The setup note documents that the random private-chat objects were applied, but the draft blob is not proven to be the exact deployed body. It also predates later queue-polling, cooldown, rate-limit, block, retention and identity changes.

### C. Admin raw-message read policy

- Path: `dev/anonymous-chat-admin-read-policy.sql`
- Git blob: `6505df4defe629205520c83782e0df6f96113c3a`
- Adds authenticated SELECT policy `chat_admin_read_messages` using `public.is_admin()`.
- The setup note says this policy was applied and verified.

This policy is **superseded** by the later moderation design. The read-only live reconciliation says no global admin SELECT policy remains on raw group/private message tables; moderation now uses report-scoped access and the Hapn Inbox. Do not restore the old broad message-history policy.

## 3. Hosted chat ledger rows and disposition

The following early hosted rows were identified in the latest migration inventory:

| Hosted version | Hosted name | Phase 28 disposition |
|---|---|---|
| `20261026113915` | `create_anonymous_chat_tables` | Manual-application evidence and later live schema evidence; exact bootstrap SQL unavailable |
| `20261026114553` | `enable_realtime_for_anonymous_chat_messages` | Setup note records Realtime application; later publication membership observed; exact publication SQL unavailable |
| `20261026115406` | `restrict_chat_policies_to_anonymous_sessions` | Development policy draft recovered, but not exact hosted body; later participant policies observed |
| `20261026115754` | `add_admin_moderation_policies_for_chat` | Historical moderation policy intent recorded; later raw-admin access superseded by report-only design |
| `20261026120912` | `chat_admin_read_messages_policy` | Dev policy body recovered and historical application recorded; superseded, not to be replayed |
| `20261028122724` | `hapn_random_private_chat` | Private-chat draft recovered; setup says applied; exact hosted body unverified |
| `20261028122758` | `hapn_private_chat_realtime` | Realtime membership documented and later observed; exact hosted SQL unavailable |
| `20261028123005` | `hapn_private_chat_reports` | Setup records follow-up report table/policies; exact SQL body not recovered |
| `20261028123115` | `hapn_random_chat_queue_stability` | Setup records live queue-polling correction; exact hosted body unavailable |
| `20261028145405` | `hapn_chat_community_and_expiry` | Later live community/expiry effects observed; original hosted body not recovered |
| `20261029182131` | `add_group_chat_message_replies` | Current/live reply snapshot fields were observed in later reconciliation; original hosted body not tied to version |

None of these rows is classified VERIFIED-APPLIED-BODY. The distinction is deliberate: manual application notes and current live effects establish feature history, not exact version-to-bytes provenance.

## 4. Later live-effect evidence

The read-only reconciliation captured in merged PR #170 and the subsequent production migration report records:

- Group rooms/messages/reports, private conversations/messages/reports, matchmaking queue/rate limits, community posts/comments and group-message reply snapshot columns exist.
- Realtime publication includes `chat_messages` and `chat_private_messages`.
- Group/private message INSERT and SELECT policies are constrained to anonymous-auth identities and conversation participants in the then-current model.
- Report insertion is limited to the reporter/participants.
- No global admin SELECT policy remains on raw message tables.
- The old raw admin policies were superseded by report-only moderation routed through Hapn Inbox.
- The hourly `hapn-chat-expiry-hourly` cron job and cleanup functions are present.
- `chat_match_start(text)` uses an advisory lock, anonymous-auth validation, 15-second cooldown and 8 attempts per 10 minutes; existing waiters may poll without consuming another attempt.
- `chat_match_rate_limits` is RLS-enabled and inaccessible to browser roles.

These are catalog/function-behavior observations from the referenced read-only audit, not a fresh production query in Phase 28 and not proof of the initial SQL body.

## 5. Identity model changed after the original anonymous-only setup

Current main includes `supabase/migrations/20261202000100_unify_chat_auth_identity.sql` (blob `7b812ee7bcced5cd3c308c7ccee068259acf0293`). It changes the client-facing model:

- Existing anonymous Auth identities remain supported for backward compatibility.
- Normal Hapn accounts can also use chat.
- Server-side nickname allocation and sender-identity triggers replace client-controlled nickname trust.
- Message/report policies are broadened from anonymous-only to authenticated participant flows with identity validation.
- Private report insertion is participant- and active-conversation-guarded.
- Block controls are adapted for normal Hapn accounts as well as legacy anonymous identities.

This is a forward behavior change, not an alias for the original anonymous-only migrations. Validate it after legacy behavior in an isolated environment; do not combine its application with replay of old development drafts.

## 6. Evidence still required for exact historical attribution

For each hosted version, obtain a source that ties the exact SQL bytes to that deployment:

1. Original SQL Editor export/history, including complete SQL text.
2. Production deployment artifact or archived migration directory with commit and checksum.
3. Supabase CLI logs that identify the deployed file/version and source commit.
4. Operator deployment record plus a trusted backup/schema snapshot from immediately after application.
5. SHA-256 of exact bytes and a full semantic diff of policies, grants, triggers, indexes, publication membership, function definitions and transaction boundaries.

If no artifact exists, keep the version classified as historical/manual application with live effect observed and exact SQL unrecoverable. Do not synthesize the missing original DDL from current catalog state.

## 7. Safety decision

- No production SQL, schema, data, RLS policy, Realtime publication, migration ledger, Auth setting, Edge Function, secret or deployment was changed.
- No migration was applied, replayed, repaired, renamed, deleted or marked applied.
- No development SQL draft was executed.
- No PR was merged.

**Phase 28 status:** manual-application history and three development SQL artifacts documented; later live effects cross-referenced; exact hosted SQL bodies remain unresolved; old raw admin-read policy is superseded. Production migration execution remains blocked.