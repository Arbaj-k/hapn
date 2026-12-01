# Hapn Phase 5–6 production read-only reconciliation — 1 December 2026

## Scope and safety

Compared the live Supabase project `xeablvxtlxdwuiiawsgq` with the current repository migration inventory. This was a read-only inspection.

**No production writes were made.** No SQL migration, migration repair, data mutation, Edge Function deployment, secret update, merge, or site deployment was performed.

## Migration ledger snapshot

The live `supabase_migrations.schema_migrations` query returned **69 rows**. It includes the duplicate migration name `remove_fest_activity_limit` at versions `20261020212123` and `20261020212316`.

Current `main` contains **83 SQL migration files** under `supabase/migrations`. Exact filename/name matching remains insufficient to establish SQL equivalence; several historical migrations were applied under a different version/name, and historical SQL bodies are not all present in the current directory.

## Phase 5–6 migrations absent from production history

The following forward migrations are present in the current repository but were not found in the live migration ledger:

- `20261130170000_restore_chat_moderation_security.sql`
- `20261130230000_phase5_anonymous_chat_block_controls.sql`
- `20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql`
- `20261201120000_revoke_browser_truncate_public.sql`
- `20261201130000_revoke_browser_reference_trigger.sql`
- `20261201140000_revoke_unused_anon_dml.sql`
- `20261201150000_harden_internal_function_execute.sql`
- `20261201160000_chat_community_abuse_and_private_report_guard.sql`
- `20261130240000_phase6_super_admin_controls.sql`

Absence from the ledger does not alone prove every SQL effect is absent; verify each target effect before deciding whether a forward migration is needed.

## Verified live Phase 5 gaps

### Chat report retention

Live catalog inspection found:

- `chat_reports.reporter_id` references `auth.users(id) ON DELETE CASCADE`.
- `chat_reports.message_id` references `chat_messages(id) ON DELETE CASCADE`.
- `chat_private_reports.reporter_id` references `auth.users(id) ON DELETE CASCADE`.
- `chat_private_reports.message_id` references `chat_private_messages(id) ON DELETE CASCADE`.
- Neither report table has message snapshot columns.
- `chat_moderation_audit` is absent.
- `chat_match_queue` has no conversation FK; its `user_id` still cascades on account deletion.

These are confirmed retention/audit gaps. The report tables currently retain their own read/insert policies and route new reports into Hapn Inbox, but the evidence rows can still disappear with reporter/message deletion.

### Chat moderator surface and ACL

- `chat_reports` and `chat_private_reports` still expose broad authenticated table grants, including INSERT, SELECT, UPDATE, DELETE, TRUNCATE, REFERENCES and TRIGGER at the table ACL layer.
- RLS policies constrain row access, but table-level TRUNCATE is not filtered by RLS. Separate browser-role TRUNCATE hardening remains unapplied.
- `chat_moderation_audit` and `is_chat_moderator()` are absent, so the Phase 5 audit-backed moderation path is not production-active.

### Phase 5 abuse controls

- Existing group chat message rate-limit trigger exists.
- The production `enforce_chat_message_rate_limit` implementation was previously found incomplete (no server-generated timestamp/advisory-lock enforcement).
- Community post/comment rate-limit triggers and `hapn_guard_private_chat_report_insert` were absent at the latest inspection.
- The corresponding forward-only migration `20261201160000_chat_community_abuse_and_private_report_guard.sql` is not recorded in production history.

### Phase 5 block controls

- `chat_user_blocks` is absent in production.
- The new-chat block controls in repository code/migration are therefore not production-active.

## Verified live function hardening

- `hapn_cleanup_expired_chat()` is directly executable by both `anon` and `authenticated`.
- Its active cron job is job 1, owned by `postgres`, scheduled `0 * * * *`, command `select public.hapn_cleanup_expired_chat()`.
- The function body uses schema-qualified table names. Its search_path is currently `public`; the forward migration sets it to empty and revokes browser EXECUTE while leaving the postgres cron owner intact.
- `set_updated_at()` has exactly two non-internal triggers: `events_set_updated_at` and `fests_set_updated_at`. Direct browser EXECUTE is unnecessary for those trigger invocations.
- The postgres default function ACL currently grants EXECUTE to `anon` and `authenticated` in both public and storage schemas. The current forward migration changes future postgres-owned public function defaults only; storage defaults need separate review, not an automatic broad change.

## Verified anonymous DML revocation scope

The live browser table grants show these anonymous privileges that the forward migration targets:

- `chat_rooms`: anon INSERT/UPDATE/DELETE
- `college_email_domains`: anon INSERT/UPDATE/DELETE
- `colleges`: anon UPDATE (and the migration revokes anon INSERT/UPDATE/DELETE)
- `fests`: anon INSERT/UPDATE/DELETE
- `event_archive`: anon table access, although the archive feature is no longer exposed
- `event_submissions`: anon SELECT/UPDATE/DELETE

The event-submission INSERT path is intentionally public and is preserved by the migration. The local event submission policy allows public pending submissions; do not revoke INSERT as part of this hardening.

Repository code inspection also confirms legitimate authenticated access remains necessary for college discovery/profile flows, admin event/fest management and authenticated chat-room use. The migration only revokes the targeted privileges from `anon`; it does not revoke authenticated or service-role grants.

## Phase 6 status

The Phase 6 migration `20261130240000_phase6_super_admin_controls.sql` is absent from the live migration ledger. The earlier live schema inventory found `platform_settings` and `require_live_super_admin_aal2()` absent. Do not activate Phase 6 before the Phase 2 audit foundation and Phase 3 AAL2/live-session enforcement are present and verified.

## Safe next sequence

1. Recover the original hosted SQL bodies for the unmatched production ledger rows, including the duplicate `remove_fest_activity_limit` entries. Do not delete or repair either ledger row.
2. Archive and compare the exact SQL for Phase 5 migration dependencies, especially `restore_chat_moderation_security` and report-retention prerequisites. Do not apply the snapshot migration if its prerequisite columns/FK changes are absent.
3. Review the report-retention migration against existing report rows and any FK dependencies; preview row counts before any data cleanup or backfill.
4. Validate Phase 5 block/matchmaking changes against existing Anonchat clients and legacy history.
5. Confirm Phase 3 admin MFA enrollment and AAL2 readiness before any Phase 6 sensitive-write activation.
6. Use a trusted local Supabase CLI linked to this exact project to run `migration list` and `db push --dry-run`; inspect every proposed migration and stop on unexpected order or historical migrations.
7. Apply only after separate explicit production approval, verified backup/restore readiness, and reviewed migration plan.

## Decision

**Phase 5–6 production activation is not ready.** The retention, block-control, moderation-audit, browser privilege, and function ACL gaps are confirmed. The migration ledger mismatch remains unresolved, so no automatic migration repair or bulk push is safe.

This document is an audit record only; it does not authorize production changes.


## Historical source recovery update — 1 December 2026

### Recovered: combined inbox/chat abuse migration source

The closed, unmerged PR #140 contains commit `faf2dcfc6d690ed0d18b48826a88584894836899` with the original repository file:

`supabase/migrations/20261130000100_harden_inbox_and_anonymous_chat_abuse.sql`

The file was recovered directly from that commit. It defines:
- `submit_hapn_inbox` with normalized-email advisory locking and limits of 3/hour and 8/day, plus per-user limits of 5/hour and 12/day;
- private `chat_match_rate_limits` storage with browser grants revoked;
- anonymous-auth-only `chat_match_start` and `chat_match_leave`, serialized by an advisory lock;
- 8 matchmaking attempts per 10 minutes and a 15-second cooldown, with a one-time immediate-next allowance after leaving a matched conversation;
- 15-minute cleanup of abandoned waiting queue rows;
- revocation of anon grants from selected private Campus Board/community/profile/report tables.

This is valuable original source evidence, but **it is one combined file at version `20261130000100`, not the four hosted versions**:
- `20261130071034 strengthen_hapn_inbox_abuse_limits`
- `20261130071051 harden_anonymous_chat_matching_rate_limits`
- `20261130071120 remove_unneeded_anon_table_privileges`
- `20261130071303 preserve_next_chat_flow_with_abuse_limits`

PR #140's description states that matching SQL was applied live on 30 November and its live tests were performed with transactions rolled back. However, its branch was closed without merge. The combined SQL cannot be treated as the exact body of each hosted migration, and its combined grants are not a substitute for reconstructing the individual hosted migration boundaries. Do not add it to current `main` under a fabricated timestamp or use it to repair the four hosted ledger entries.

Live function/catalog evidence is consistent with the combined source's intended effects: inbox rolling limits, anonymous-only matchmaking, rate-limit state restricted to backend/service access, and no anon grants on the private chat queue/conversation/message tables. This is **effect corroboration**, not proof of byte-for-byte SQL equivalence for the four hosted entries.

### Recovered: duplicate fest migration source

Git history recovered commit `7b63eccf3066decd833d097f5d7402e1690c81f8` and the exact source file `supabase/migrations/20261021_remove_fest_activity_limit.sql`:

```sql
alter table public.fests drop constraint if exists fests_activities_array_max_20;
```

The live database has no `fests_activities_array_max_20` constraint, consistent with this migration's intended effect. The hosted ledger has two rows with the same name at `20261020212123` and `20261020212316`, while Git history surfaced one source commit/file. Therefore the intended schema effect is corroborated, but the exact SQL body associated with each of the two hosted history rows is **not independently recovered**. Do not delete either ledger row or assume that both hosted executions were byte-identical.

### Remaining recovery boundary

The four inbox/chat hosted versions and the duplicate fest history row remain classified as **source partially recovered / exact hosted body unresolved**. A production ledger stores version/name metadata and does not itself preserve the original SQL body. Continue searching repository commits, PR patches, backups and any user-controlled migration archives; do not reconstruct historical SQL by guessing from current live definitions.
