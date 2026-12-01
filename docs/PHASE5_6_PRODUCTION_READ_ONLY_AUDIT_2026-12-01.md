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


## Campus Board historical migration reconciliation — 1 December 2026

### Live object inventory

A fresh read-only catalog query confirms all eight expected Campus Board tables exist in production:

- `college_email_domains`
- `campus_members`
- `campus_posts`
- `campus_connect_requests`
- `campus_member_private`
- `campus_notifications`
- `campus_post_saves`
- `campus_post_reports`

The live catalog also confirms the following functions exist with the listed security posture:
- `current_campus_college_id()`, `ensure_campus_member()`, `handle_campus_member_signup()`, `set_college_email_domains(uuid,text[])`, `respond_to_campus_connect_request(uuid,boolean)`, and `update_campus_member_profile(text,text,text)` are SECURITY DEFINER with an empty search_path.
- `get_public_campus_board_colleges()` and `get_public_campus_board_posts(uuid)` are SECURITY DEFINER with an empty search_path.
- `is_real_campus_user()` is SECURITY INVOKER with an empty search_path.

This confirms object presence and function-level configuration, not that every historical migration body was replayed identically. The first table inventory query returned all eight table names.

### Source files recovered from current repository history

The following exact current-main SQL files are recovered as source artifacts and provide a strong candidate mapping to hosted migration names:

| Hosted ledger name | Repository source candidate | Evidence status |
|---|---|---|
| `campus_board_email_domains` | `20261115000000_campus_board_email_domains.sql` | Source recovered; hosted version differs |
| `campus_board_posts` | `20261115000100_campus_board_posts.sql` | Source recovered; hosted version differs |
| `campus_connect_original_backend` | `20261115000300_campus_connect_original_backend.sql` | Source recovered; hosted version differs |
| `security_function_grants` | `20261115000400_security_function_grants.sql` | Source recovered; hosted version differs |
| `privacy_hardening_campus_board` | `20261115000500_privacy_hardening_campus_board.sql` | Source recovered; hosted version differs |
| `public_campus_board_preview` | `20261126000100_public_campus_board_preview.sql` | Earlier public-feed source recovered |
| `revoke_anon_private_campus_reads` | `20261126000200_revoke_anon_private_campus_reads.sql` | Source recovered; hosted version differs |
| `share_n_care_college_scoped_public_feed` | `20261126000300_share_n_care_college_scoping.sql` | Source recovered; hosted version differs |

The hosted ledger also contains `safe_public_campus_board_feed`, `fix_ensure_campus_member_user_id_ambiguity`, `campus_board_post_image_storage`, and `campus_connect_security_fixes`. Their exact standalone SQL files are not present under those names in current `main`. Later source files may contain superseding definitions, but the hosted standalone SQL bodies have not yet been independently recovered. In particular, do not infer the historical image-storage bucket/policy configuration solely from the existence of `campus_posts.image_url`.

### Important reconciliation boundary

The production objects and function configurations corroborate that the Campus Board backend, privacy hardening, and selected public-feed functions are present. However:
- The current repository source candidates have different migration versions/names from hosted ledger entries.
- The catalog check did not compare complete function definitions, policy expressions, table ACLs, storage bucket policies, or trigger bodies.
- A hosted migration may have contained additional statements not represented by the candidate source file.
- The hosted migration history remains unchanged.

Therefore these rows are classified as **candidate source recovered / live object corroborated / exact hosted SQL equivalence pending** unless the exact hosted patch is independently found. Do not use `migration repair`, `--include-all`, or manually edit history to force alignment.


## Chat moderation, report retention and block-control reconciliation — 1 December 2026

### Historical source recovery

Exact repository source files were recovered from current `main` for:
- `20261130170000_restore_chat_moderation_security.sql` (blob `01ca0469c82d9abe1be405f45fc5e2727da946b7`)
- `20261130230000_phase5_anonymous_chat_block_controls.sql` (blob `dae380ec25b6b11b16c3fe861157f9446c263ee0`)
- `20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql` (blob `97fcb4aba72e8472fe8167baaae7fc7a1174933b`)
- `20261201160000_chat_community_abuse_and_private_report_guard.sql` (blob `b594e47042ef9b29150124f17e21a4342c9f3ce9`)

The referenced historical prerequisite `20261119000350_preserve_private_chat_report_evidence.sql` was not found at that path on current `main` (GitHub contents API returned 404). Do not infer its body from the later migration.

### Fresh live evidence: report tables and policies

Read-only catalog inspection confirms:
- Both `chat_reports` and `chat_private_reports` still have cascading foreign keys from `reporter_id` to `auth.users` and from `message_id` to their message tables.
- Neither report table has `message_snapshot` or `message_created_at`.
- The report RLS policies still allow authenticated anonymous sessions to insert reports and read their own reports. Private-report insert policy verifies the reporter is a participant in the referenced conversation; it does not enforce that the conversation is still open.
- Both report tables have existing AFTER INSERT triggers routing reports to Hapn Inbox. This is present functionality and must be preserved when hardening.
- `chat_moderation_audit`, `is_chat_moderator()`, `chat_user_blocks`, report snapshot trigger functions, community rate-limit function, and `hapn_guard_private_chat_report_insert()` were not found in the live catalog.
- Existing public chat message rate-limit trigger remains present. Community post/comment rate-limit triggers are absent.

### Live FK and block/matchmaking state

- `chat_match_queue` has a FK to `auth.users` for `user_id` with ON DELETE CASCADE.
- Its `matched_user_id` FK uses ON DELETE SET NULL.
- It has no FK from `conversation_id` to `chat_private_conversations`; the Phase 5 retention migration's preflight/cascade addition is not live.
- `chat_user_blocks` is absent, so the block controls and blocked-pair matchmaking exclusion are not production-active.

### Important dependency and rollout finding

The recovered migration order is dependency-sensitive:
1. `restore_chat_moderation_security` creates `is_chat_moderator()`, the audit table, and audit triggers.
2. `phase5_anonymous_chat_block_controls` creates block storage and replaces matchmaking behavior.
3. `phase5_chat_report_retention_and_privilege_hardening` requires the report/message tables, moderation audit table, and clean queue references; it changes report FK delete behavior and adds evidence snapshots.
4. `chat_community_abuse_and_private_report_guard` adds server-timestamped rate limits and an open-conversation private-report guard.

The live catalog confirms the first three migrations' key target effects are absent. The report-retention migration cannot safely be treated as standalone: its explicit preflight requires `chat_moderation_audit` and aborts if stale queue conversation references exist. Preserve the existing Inbox routing triggers and report rows during any future migration review.

No migration was applied, no ledger row was changed, and no production data was modified. This update records recovered source and live catalog evidence only.


## Phase 5 migration preflight and matchmaking compatibility review — 1 December 2026

### Live data preflight (read-only)

- `chat_reports`: 0 rows; `chat_private_reports`: 0 rows.
- No public/private report points to a missing message.
- `chat_match_queue`: 7 rows (6 matched, 1 waiting); 3 distinct non-null conversation references.
- `chat_private_conversations`: 16 rows (3 open, 13 ended).
- No queue row points to a missing conversation.
- No conversation has an unexpected queue-reference count (every referenced conversation has exactly two queue rows).
- Current FKs still use ON DELETE CASCADE for both report reporter/message references. Queue `conversation_id` has no FK; `user_id` cascades and `matched_user_id` sets null.
- The report-retention migration's expected existing FK names match the live catalog names. Its preflight would currently pass the stale-queue check, and there are no existing report rows to backfill.

### Newly identified blocker: block-controls migration drops existing matchmaking abuse limits

The live `chat_match_start(text)` currently enforces:
- a 15-second cooldown before a new join (with a leave-based immediate-next allowance),
- a maximum of 8 new join attempts per 10-minute window,
- polling an existing waiting queue row without consuming a new attempt,
- advisory-lock serialization using key `784221`.

The recovered `20261130230000_phase5_anonymous_chat_block_controls.sql` replaces `chat_match_start(text)` but its replacement omits all reads/writes to `chat_match_rate_limits`, including cooldown and attempt-window enforcement. It retains the global advisory lock and waiting-row polling, and adds blocked-pair exclusion, but it would silently remove existing anti-abuse controls if applied as written.

**Do not apply the block-controls migration as-is.** Before any deployment, reconcile the replacement function with the live rate-limit behavior and the existing `chat_match_rate_limits` schema, preserving the immediate-next-after-leave behavior and non-consuming waiting polls while excluding blocked pairs. Add regression tests for cooldown, attempt cap, polling, leave/rejoin, concurrent matching, and block-vs-match races.

### Current rollout disposition

The report-retention migration's stale-reference preflight currently has clean data to work with, and report tables are empty. This is not authorization to apply it: moderation audit and block-control prerequisites are absent, and the block migration has the compatibility regression above. Keep all Phase 5 migrations unapplied until a corrected, reviewed migration sequence is available.

No production writes, migration ledger changes, or deployments were performed during this review.


### Corrective follow-up prepared — PR #221

- Opened [PR #221](https://github.com/Arbaj-k/hapn/pull/221) with a new follow-up migration, `20261201170000_phase5_restore_matchmaking_rate_limits.sql`.
- The replacement restores the live 15-second cooldown, 8-attempt/10-minute cap, and leave-based `allow_immediate_next` exception. Existing waiting-row polls do not consume attempts.
- Two-way block exclusion and advisory-lock serialization remain in place. The existing `chat_match_leave()` function is not replaced.
- Added source-level regression assertions and a Pages workflow step to run them. These are static/source checks, not a live PostgreSQL concurrency test; actual transactional tests for simultaneous match/block operations remain a pre-deployment validation requirement.
- PR #221 is open and unmerged. No production SQL, migration ledger, data, or deployment was changed.


### Follow-up migration compatibility review — 1 December 2026

A second source review compared the corrective follow-up against both the live `chat_match_start(text)` body and the recovered block-controls function. The first draft of PR #221 did not preserve the block migration's active-conversation join and stale matched-row cleanup. That could have returned an ended conversation or left a user stuck behind a stale matched row.

PR #221 was corrected in commit `6839ff624ad74261da53d1dea0e9c65b6e1b0992` and its regression test expanded in `4f458b9f0e7de15daf090abb54a3c37f3f176be4`. The revised function now:
- returns an existing matched row only when its conversation is still open;
- removes stale matched rows whose conversation is ended or missing;
- retains a waiting row and updates its nickname without consuming another attempt;
- consumes cooldown/attempt budget only for a new queue entry;
- enqueues a new user before selecting a partner, matching the original block-controls flow;
- retains two-way block exclusion and advisory-lock serialization.

The live `chat_match_rate_limits` schema was read-only verified: `user_id` primary key, `window_started_at`, `attempts`, `last_join_at`, and non-null `allow_immediate_next`; the follow-up references these existing columns. No production writes were made.

The new source regression test is now checking active-conversation reuse, stale-row cleanup, polling behavior, queue insertion order, bidirectional blocks, and grants. It does not substitute for transactional PostgreSQL tests of concurrent match/block/leave operations. CI for the latest correction was queued at the time of this note; wait for completed checks before considering review complete.


### PostgreSQL runtime coverage added to corrective PR #221

The corrective PR now includes `tests/phase5-matchmaking-postgres-runtime.sql` and a dedicated GitHub Actions workflow using an ephemeral PostgreSQL 16 service database. The suite applies the original block-controls migration followed by the follow-up migration and exercises:
- 15-second cooldown rejection;
- eight attempts per ten-minute window and rejection of the ninth;
- waiting-row polling without incrementing the attempt count;
- the currently deployed `chat_match_leave()` immediate-next allowance (represented by the deployed function body in the isolated test fixture);
- blocked-pair exclusion and successful matching after unblock;
- active-conversation reuse and stale matched-row cleanup;
- denial of matchmaking for a non-anonymous authenticated identity.

The PostgreSQL runtime job passed on PR #221 head `8f44437647ba28d539d203eb88c25322118219a4`. Pages build, smoke, and Edge Function typecheck also passed on that head. The remaining MFA runtime checks were still running at the time of this update.

This is an isolated PostgreSQL functional test, not a live production test. It does not yet stress two independent concurrent sessions racing to match or block the same pair. No production SQL was executed, no production data or migration ledger was changed, and PR #221 remains open/unmerged.


### Two-session matchmaking/block race test

PR #221 additionally adds `tests/phase5-matchmaking-concurrency-postgres.sql`. It uses two independent PostgreSQL connections (via `dblink`) and holds the shared advisory lock while both a matchmaking poll and a block insert are submitted concurrently. After releasing the lock, the test asserts that the block committed and that no open conversation remains between the blocked pair. The dedicated PostgreSQL 16 CI job passed this race test on PR head `7ade3e64eb85404be27b9df1bf0f27c48f4d1f30`.

The race test demonstrates the required serializable outcome for this tested interleaving; it is not a broad load/stress test across many concurrent users. A later workflow path-filter-only commit is `5bbf0377c78c7e142e64425766566397ce80b8ef`; its full CI suite was still running when this note was written. No production SQL or data was touched.


### Concurrent race test correction and rerun

The first race-test draft exposed a fixture issue: starting the second participant through the public matchmaking RPC immediately matched the pair before the intended race began. The fixture was corrected to seed that participant's waiting row directly, then submit only the waiting-row poll and block insert concurrently from separate sessions. This keeps the test focused on the intended serialization boundary and avoids consuming an extra fresh-join attempt. The dedicated PostgreSQL runtime job passed with this corrected setup on commit `d2ef27bdb168d6fda034dfef64489778f7278701`.

A small follow-up makes the asynchronous matcher result retrieval tolerant of a valid serialized error outcome, and CI is running again on latest PR #221 head `44933d038d7e123ec5763875a81cd2216e152a96`. The latest head's complete CI result is not yet established. No production SQL or data was touched.


### Final CI reconciliation — PR #221 — 1 December 2026

The latest PR #221 head was rechecked: `44933d038d7e123ec5763875a81cd2216e152a96`.

All eight executed validation checks completed successfully:
- PostgreSQL functional + two-session concurrency suite
- Build
- Smoke
- Edge Function typecheck
- PostgreSQL MFA runtime
- Admin MFA/browser runtime (including responsive Anonchat header checks)
- Supabase Auth MFA/TOTP runtime
- Workers preview build for `college-event-site`

The deployment job was skipped, as expected for this non-production validation. The earlier note saying the Supabase Auth TOTP runtime was still running is superseded by this completed successful result.

PR #221 remains open and unmerged. Its migration has not been applied to production. This CI result validates the isolated test workflow and repository checks only; it does not establish production activation or replace the remaining migration-history, dependency, backup, and rollout preflight work.

The PR description was reconciled to the completed check results. No production SQL, data, migration ledger, secrets, Edge Functions, or website deployment was changed.


## Fresh Phase 2–4 production preflight — 1 December 2026

A new read-only query against the linked production Supabase project reconfirmed the Phase 2–4 activation boundary:

| Check | Live result |
|---|---:|
| Existing `profiles` rows | 4 |
| Existing student profiles | 0 |
| Active admin profiles | 4 |
| Active admins with verified TOTP | 2 |
| Campus Board member rows | 9 |
| Campus members without a matching profile | 9 |
| Non-anonymous Auth users without a profile | 9 |
| `admin_audit_log` | Present |
| `college_feature_flags` | Present |
| Phase 4 verification request/token tables | Absent |
| `public_profiles` view | Absent |
| Atomic college verification token RPC | Absent |
| `profile-avatars` bucket | Absent |
| Hosted migration ledger | 69 rows / 68 distinct names |

The counts show that Phase 2's audit/feature-flag foundation is present, while Phase 4 has not been activated. The nine existing Campus Board members still need profile backfill by their existing Auth UUIDs; this must not create new Auth identities. Two of four active admins still lack verified TOTP, so sensitive Phase 3/6 admin enforcement must remain gated.

### Phase 2–4 repository PR validation snapshot

The following open PR heads were checked and all executed CI checks passed; deploy jobs were skipped:
- #216 unified Auth / Anonymous Chat: `c3b3b24939e15639c0bd328ce1230ee0ac0d14f5`
- #217 Phase 2–4 preflight object-name correction: `ed9655905f7d68d1394f6fabb2f4c67908508604`
- #218 privacy-safe public student profiles: `9384a3a40baded557246bf6c21a85b36b42819a`
- #219 Phase 1 architecture inspection: `8d419073f4fcd3b2fd209c774eda05c99a3b3fd8`

These are repository/CI results, not production activation. All four PRs remain open and unmerged. PR #218's Phase 4 runtime test explicitly applies the base student-profile migration plus its subsequent finalization, cancellation-status, and atomic email-verification rate-limit migrations in sequence. The college-verification Edge Function calls the atomic token-issuance RPC defined by that follow-up migration; it is not a missing function in the complete migration chain.

### Activation decision

Do not apply Phase 4 yet. First complete the exact hosted/local migration reconciliation and validate the ordered Phase 4 migration chain on an isolated/staging database. Resolve the remaining two active-admin TOTP enrollments before any dependent admin-enforcement activation. No production writes or deployments were made for this preflight.

## Migration-history reconciliation checkpoint — 1 December 2026

The production ledger was queried again read-only and compared against the current repository inventories.

| Inventory | Count |
|---|---:|
| Hosted migration ledger rows | 69 |
| Distinct hosted migration names | 68 |
| Duplicate hosted name | `remove_fest_activity_limit` (two different hosted versions) |
| Current `main` migration files | 85 |
| Phase 4 branch migration files | 83 |
| Same normalized basename matches (main vs hosted names) | 26 |
| Same normalized basename matches (Phase 4 branch vs hosted names) | 26 |

The basename comparison is a triage aid only. It deliberately does not equate migrations based on similar names, nor prove that a repository SQL body is the body historically executed in production. Several migrations use different timestamp/name conventions; the two hosted `remove_fest_activity_limit` rows are distinct version entries and must not be collapsed.

The current `main` inventory contains two files not present on the Phase 4 branch, including the newest unified-chat-identity migration and the Phase 5 matchmaking corrective migration. This is expected branch drift, not a reason to copy or replay migrations blindly. The hosted ledger's 69 version/name records do not contain original SQL bodies. Historical bodies still need recovery from Git commit history, PR patches, backups, or other retained artifacts; any body that cannot be recovered must be marked unknown rather than reconstructed from live catalog effects.

### Staging availability

The linked production project has no Supabase development branches. The Supabase account lists a second project named `student-brain`, but its purpose has not been established; it is not safe to assume that it is a Hapn staging environment. No staging project has therefore been confirmed. Do not run migrations against that project until its ownership, purpose, data isolation, and intended staging role are explicitly verified.

### Decision and next validation gate

- Keep all production migration and data writes blocked.
- Do not use `migration repair`, mark migrations applied, or replay the current directory wholesale.
- Build a version-by-version reconciliation matrix with exact hosted version, hosted name, candidate repository file, Git commit/PR source, and body-confidence status.
- Recover original SQL for the 42 distinct hosted migration names that do not match the current repository inventory; separately inspect the 26 basename matches for exact version/body provenance, including both hosted version entries for the duplicated name.
- Confirm or provision a dedicated isolated staging database, then replay a reviewed migration sequence from a known baseline and run the Phase 2–4 runtime suite plus the profile-backfill dry run there.
- Preserve the nine existing Campus Board/Auth identities; profile backfill must map existing Auth UUIDs and must not create duplicate Auth users.

This checkpoint is metadata/source inventory only. No production DDL, DML, migration-ledger repair, project branching, Edge Function deployment, or website deployment was performed.

## Historical migration source recovery — 1 December 2026

Git history was inspected through the migration-directory commit history (including older commits, not just the current directory). Full SQL file contents were successfully retrieved at their historical commit refs for these 15 migration files:

| Historical migration file | Source commit |
|---|---|
| `20261002_event_end_featured.sql` | `fe41bb521d99680973986d83a3a485570b582f28` |
| `20261003_allow_multiple_categories.sql` | `853eb4b05336c00ab83b69755d5b04e33fe7ad7f` |
| `20261010_optional_event_date_time.sql` | `526e552748c34a9d76c8a5091b8d68eace189698` |
| `20261010_all_event_fields_optional.sql` | `342397ecbd0bcb6e16f22f293b814e326cc6804f` |
| `20261020_event_submission_rate_limit.sql` | `5c9730fc8e5e4c3c238b3bfb720850fcfbe59167` |
| `20261020_admin_mfa_hardening.sql` | `1945670047289cd9eb70411c58d9c27b527ded44` |
| `20261021_create_fests.sql` (original table/RLS definition) | `55ab83b1961acff10837f3f1e2a359a2d8fad7b4` |
| `20261021_add_fest_activities.sql` | `8ed5e0ff7ac8ef2254cade3332eb9cde8c4367e2` |
| `20261021_add_fest_registration_link.sql` | `a6a3229fa176b5c7febbd8cd917b96786dcaf1a6` |
| `20261021_remove_fest_activity_limit.sql` | `7b63eccf3066decd833d097f5d7402e1690c81f8` |
| `20261115000000_campus_board_email_domains.sql` | `5c88f77d36b8d7d3ad689b88d0d342c8fae856b8` |
| `20261115000100_campus_board_posts.sql` | `ea2969b1fd5669eedb892ef3ad3ef45a69c211d5` |
| `20261115000500_privacy_hardening_campus_board.sql` | `2a61124278f2b0c656e6663042cff136369a0233` |
| `20261126000100_public_campus_board_preview.sql` | `54dc4306c99f9d679de21533c224ee490cd5961b` |
| `20261126000400_hapn_inbox.sql` | `df2a7689dc935d9460e5481120c8786cc2d1aca7` |

This is source recovery, not an execution ledger. Seven of these files have names that directly correspond to hosted ledger migration names after normalizing timestamps and underscores: the three fest changes, Campus Board email domains, Campus Board posts, Campus Board privacy hardening, and public Campus Board preview. The Hapn Inbox source file is a candidate source for the differently named hosted inbox migration, but that mapping still needs exact provenance confirmation. The other recovered files are historical repository artifacts and must not be presumed applied merely because their source exists.

A notable history hazard was found: `20261021_create_fests.sql` was later edited in place. Its original table/RLS body is preserved at commit `55ab83b...`; a later commit `9cb2091...` leaves the file containing only the `is_admin()` helper. Therefore, the current file at a later ref is not a reliable substitute for the original migration body. Do not rewrite or replay that history.

### Existing Campus Board identity backfill — read-only integrity result

A fresh aggregate-only query joined the nine `campus_members` rows to `auth.users` and `profiles` by UUID:

| Integrity check | Result |
|---|---:|
| Campus members | 9 |
| Linked Auth users | 9 |
| Orphan Campus Board rows | 0 |
| Existing profiles for those members | 0 |
| Missing profiles | 9 |
| Non-student profile collisions | 0 |
| Distinct member UUIDs | 9 |
| Distinct member emails | 9 |

This is a clean identity-mapping starting point for a staging dry run: all nine Campus Board rows map to existing Auth users, with no duplicate UUID/email values or existing profile-role collisions detected in this aggregate. It does not yet prove that the Phase 4 migration's profile backfill is safe against every production constraint/trigger; those must be checked in staging before any production write.

No migration was applied, repaired, or marked as executed. No user/profile rows were modified.

## Phase 4 profile-schema compatibility review — read-only — 1 December 2026

The current production profile schema was compared with the ordered Phase 4 base migration.

- Production currently permits only `super_admin` and `college_admin` roles. The Phase 4 base migration explicitly replaces both role constraints to admit `student` before inserting student rows. This ordering is correct in the reviewed migration source; the present constraint is not, by itself, a blocker.
- The current `profiles` primary key is `user_id`; its email index is non-unique, so the nine Auth-linked Campus Board rows do not encounter a profile-email uniqueness constraint from this schema.
- `campus_members.user_id` is the primary key and references `auth.users(id)`; `college_id` references `colleges(id)` with RESTRICT. Its lower(email) unique index is present, and the aggregate check found nine distinct member emails.
- `college_email_domains.domain` is unique and its existing domain-format check is present.
- The only current profile trigger observed is the Phase 2 security-audit trigger for insert/update/delete. The Phase 4 migration adds its own profile guards/synchronization triggers and does not replace this audit trigger.
- Existing `profiles` rows remain admin profiles; the Phase 4 campus-member insert uses `ON CONFLICT (user_id) DO NOTHING`, and the general Auth backfill excludes existing profile rows and pending admin invitations.

This supports compatibility at the catalog/constraint level, but is not a staging migration test. Before activation, the complete ordered Phase 4 chain still needs to run on a disposable staging database with the same baseline schema and data shape. Validate the audit trigger behavior for the nine inserted student profiles, all Phase 4 constraints/triggers/RPC grants, and the existing Campus Board policies/storage dependencies. Do not apply the chain to production on the basis of this read-only review alone.

## Migration candidate matrix refinement — hosted ledger row-level check — 1 December 2026

A row-by-row comparison was rerun against all 69 hosted ledger rows and the current `main` migration directory. This refines the earlier 26-match summary: there are **27 hosted ledger rows with one normalized-basename candidate file**, because both hosted rows named `remove_fest_activity_limit` point to the same single repository candidate. There are 42 hosted rows with no normalized-basename candidate.

The 27 candidate mappings (candidate filenames are not proof of exact SQL body or execution provenance):

| Hosted version | Hosted name | Candidate repository file |
|---|---|---|
| `20261020203653` | `add_fest_activities` | `20261021_add_fest_activities.sql` |
| `20261020210045` | `add_fest_registration_link` | `20261021_add_fest_registration_link.sql` |
| `20261020212123` | `remove_fest_activity_limit` | `20261021_remove_fest_activity_limit.sql` |
| `20261020212316` | `remove_fest_activity_limit` | `20261021_remove_fest_activity_limit.sql` |
| `20261112084941` | `multi_college_platform` | `20261112_multi_college_platform.sql` |
| `20261113190526` | `fest_carousel_order` | `20261114_fest_carousel_order.sql` |
| `20261113190954` | `fests_college_admin_permissions` | `20261114_fests_college_admin_permissions.sql` |
| `20261115052100` | `campus_board_email_domains` | `20261115000000_campus_board_email_domains.sql` |
| `20261115052106` | `campus_board_posts` | `20261115000100_campus_board_posts.sql` |
| `20261115065431` | `campus_connect_original_backend` | `20261115000300_campus_connect_original_backend.sql` |
| `20261115081250` | `security_function_grants` | `20261115000400_security_function_grants.sql` |
| `20261115082820` | `privacy_hardening_campus_board` | `20261115000500_privacy_hardening_campus_board.sql` |
| `20261115084023` | `disable_event_archive` | `20261115000600_disable_event_archive.sql` |
| `20261115175231` | `sharencare_home_carousel` | `20261115190000_sharencare_home_carousel.sql` |
| `20261118220258` | `add_missing_foreign_key_indexes` | `20261119_add_missing_foreign_key_indexes.sql` |
| `20261118220320` | `optimize_rls_auth_initplans` | `20261119_optimize_rls_auth_initplans.sql` |
| `20261118220604` | `harden_chat_match_leave_identity_check` | `20261119_harden_chat_match_leave_identity_check.sql` |
| `20261118220839` | `harden_campus_profile_and_request_rpcs` | `20261119_harden_campus_profile_and_request_rpcs.sql` |
| `20261124131649` | `event_visibility_scope` | `20261124000100_event_visibility_scope.sql` |
| `20261126072215` | `public_campus_board_preview` | `20261126000100_public_campus_board_preview.sql` |
| `20261126072359` | `revoke_anon_private_campus_reads` | `20261126000200_revoke_anon_private_campus_reads.sql` |
| `20261126113553` | `centralize_chat_reports_and_protect_private_chats` | `20261126000900_centralize_chat_reports_and_protect_private_chats.sql` |
| `20261126113835` | `limit_chat_admin_access_to_reported_messages` | `20261126001000_limit_chat_admin_access_to_reported_messages.sql` |
| `20261126115003` | `student_in_app_notifications` | `20261126001100_student_in_app_notifications.sql` |
| `20261129114004` | `allow_undated_event_submissions` | `20261129090000_allow_undated_event_submissions.sql` |
| `20261129133941` | `scope_event_submissions_to_college_admins` | `20261129000100_scope_event_submissions_to_college_admins.sql` |
| `20261130213826` | `phase2_security_audit_and_feature_flags` | `20261130213826_phase2_security_audit_and_feature_flags.sql` |

The duplicate hosted fest name has two distinct version entries but only one current candidate file. The original source body is recovered in Git history, but the ledger does not establish whether the second hosted row represents a second execution of identical SQL, a renamed/edited source, or another historical event. This remains a manual provenance item.

The other 42 unmatched hosted names still require source recovery or explicit "unrecoverable" classification. Candidate file content must be compared with the exact historical Git blob at the likely migration commit before any row can be upgraded from "name candidate" to "body provenance verified".

### CI snapshot for PR #222

At this checkpoint, the documentation PR's GitHub Actions had smoke/build checks passing, while the admin MFA browser runtime and Supabase Auth MFA runtime jobs were still in progress. The GitHub Pages workflow's deploy job was skipped. No production migration or deployment action was requested or run as part of this audit.

## Additional historical candidate paths from migration commit diffs — 1 December 2026

A second pass over the migration-directory commit history identified additional historical SQL paths for several hosted names that do not match current basenames. These are **candidate source mappings based on exact commit file-change metadata**, not proof that the hosted row ran that exact body. The candidate files were identified in the following commits:

| Hosted ledger name | Historical candidate path | Commit establishing path |
|---|---|---|
| `share_n_care_college_scoped_public_feed` | `supabase/migrations/20261126000300_share_n_care_college_scoping.sql` | `e205fe4c73e719f63fff9d5f58ea839d231fa5bd` |
| `create_hapn_inbox_and_college_scoped_moderation` | `supabase/migrations/20261126000400_hapn_inbox.sql` | `df2a7689dc935d9460e5481120c8786cc2d1aca7` |
| `route_campus_post_reports_to_hapn_inbox` | `supabase/migrations/20261126000500_route_campus_reports_to_inbox.sql` | `c595ce01662588db28cc225f92ac65d89604f6cd` |
| `rate_limit_public_hapn_inbox_submissions` | `supabase/migrations/20261126000600_hapn_inbox_rate_limit.sql` | `f26d2ab7a8b77d2b8d807c289a6bd74df01d9d46` |
| `tighten_hapn_inbox_validation_and_admin_updates` | `supabase/migrations/20261126000700_hapn_inbox_column_permissions.sql` | `d5a203fc712794f95fdd9aafdf5a215e3e882520` |
| `enforce_event_report_college_routing` | `supabase/migrations/20261126000800_enforce_event_report_routing.sql` | `41946bc0b59466dbb593c37b4051e6ba5bc12f6f` |
| `centralize_chat_reports_and_protect_private_chats` | `supabase/migrations/20261126000900_centralize_chat_reports_and_protect_private_chats.sql` | `1344ab8f25dd3d57e187746ef22fa7494afa4741` |
| `limit_chat_admin_access_to_reported_messages` | `supabase/migrations/20261126001000_limit_chat_admin_access_to_reported_messages.sql` | `31122812f4ba5f2110029aa648317935106dd47b` |
| `student_in_app_notifications` | `supabase/migrations/20261126001100_student_in_app_notifications.sql` | `8ce4512de211c548123b05f259db86dd6f2ff086` |
| `chat_moderator_role_scope` (historical related control) | `supabase/migrations/20261119001000_chat_moderator_role_scope.sql` | `95e55c302975b896ab09dc5e5ec42fa1d5f14c10` |
| `security_definer_trigger_search_paths` (historical related control) | `supabase/migrations/20261119001300_harden_security_definer_trigger_search_path.sql` | `642667f801b6c524a0f143c4da4ab1ad1353817b` |
| `campus_profile_and_request_rpcs` (historical related control) | `supabase/migrations/20261119_harden_campus_profile_and_request_rpcs.sql` | `6856babb95e78295d8490f9ea967dbcd6e3e0a38` |

The last three rows are related historical control migrations, not exact hosted-name matches; they must not be substituted for an exact migration body without comparing the full SQL and the relevant hosted version. Similarly, the Inbox sequence has multiple incremental revisions: a hosted name such as `tighten_hapn_inbox_validation_and_admin_updates` may include code from more than one historical commit. Preserve the commit chain and compare complete blobs/patches before assigning a confirmed provenance status.

This commit-history pass does not yet recover all remaining unmatched rows. Several older anonymous-chat bootstrap names and other incremental fix names remain unresolved and need targeted branch/PR/tag history review. No ledger rows were changed and no SQL was executed.

### PR #222 CI final status

For PR #222 head `8b56b3d700b871d56d79cb85ebf2edfff212aa50`, the latest workflow run completed successfully: smoke, PostgreSQL MFA runtime, Edge Function typecheck, admin MFA browser runtime, and Supabase Auth MFA runtime all passed. The separate GitHub Pages workflow build also passed and its deploy job was skipped. This is CI evidence only; PR #222 remains open and unmerged.
## Anonymous-chat historical source recovery — development branch artifacts — 1 December 2026

A targeted search of retained Git branches and PR history found three earlier SQL artifacts on branch `anonymous-chat-dev` (branch tip `030f066bcf59ba446519820afd808d16be28a315`):

| Artifact | Historical commit | Classification |
|---|---|---|
| `dev/anonymous-chat-schema.sql` | `44de21f22532333aa465e711b8cb84f60e24db7f` | Development-only baseline for `chat_rooms`, `chat_messages`, `chat_reports`, their initial RLS and grants |
| `dev/anonymous-chat-random-match-migration.sql` | `b51b954d1ee3a09af201ede5cb54e7af96b50e6c` | Development migration draft for `chat_match_queue`, `chat_private_conversations`, `chat_private_messages`, matching/leave RPCs and initial participant policies |
| `dev/anonymous-chat-admin-read-policy.sql` | `d94e167690805878a32aab9a522a5d3f23baf915` | Development-only admin SELECT policy draft for group chat messages |

These are real, recoverable historical source artifacts, but they are explicitly stored under `dev/` and contain development/manual-application warnings. They are **not proven to be the exact SQL bodies** for hosted ledger entries `create_anonymous_chat_tables`, `hapn_random_private_chat`, `add_admin_moderation_policies_for_chat`, or any other hosted migration. Later production migrations substantially changed chat policies and replaced raw admin message access with report-only moderation. Do not replay these drafts or treat their existence as proof that the hosted migrations ran.

The older hosted chat migration effects are documented in the merged PR #170 reconciliation: the live chat schema, anonymous-only matching, realtime publication, current participant policies, expiry job, and later moderation restrictions were checked read-only. The old raw admin-read policies are superseded by the later report-only moderation design. This is **live effect verification**, not recovery of original hosted SQL bodies.

### Historical event/admin source status

The older `event_submissions_moderation`, `event_submission_poster_uploads`, `harden_event_submission_validation`, and `harden_event_submission_rules_v2` hosted names still have no exact source-body mapping in the current migration directory or the recovered development-only chat branch. Their live effects (current event submission schema, poster bucket and policies, and admin review posture) were inspected in the merged PR #170 report, but that does not establish exact historical SQL provenance.

### Result and safe next step

- Recovered: three historical anonymous-chat SQL drafts, each with exact Git commit provenance.
- Not recovered: exact production SQL bodies for the hosted anonymous-chat ledger entries.
- Superseded: raw chat admin SELECT policy drafts; current moderation uses report-only access.
- Not authorized: replaying development SQL, editing the production migration ledger, or applying reconstructed SQL.

Next validation should compare each recovered draft with the schema and policy state at the time of the original hosted migration, then search the original PR/branch commit ancestry for any production-ready migration conversion. If that exact source is absent, classify the hosted SQL body as unrecoverable while retaining the verified live-effect evidence.
## Event-submission migration ancestry review — 1 December 2026

A targeted review of historical PR file lists, merge commits and migration patches establishes the following source chain for later event-submission changes:

| Evidence | Source | What it proves |
|---|---|---|
| PR #40 | `supabase/migrations/20261020_event_submission_rate_limit.sql` | A later rate-limit migration was added through a reviewed PR; it does not recover the earlier hosted moderation/poster/validation SQL bodies. |
| PR #108 / merge commit `d6cf0c8fa7f2669b60a95e740ffba72c1800efcd` | `20261119001600_scope_event_submission_moderation_to_super_admin.sql` | Exact source for a later Super Admin-only review-policy change. |
| PR #133 / merge commit `d734c152d9ddad3920630e70f1d6b989a798e701` | `20261129000100_scope_event_submissions_to_college_admins.sql` and `20261129120000_college_scoped_event_submission_review.sql` | Exact source for later college-scoped submission review and UI handling; not the original table/bootstrap migration. |
| PR #131 / merge commit `adb6a8866fbb8ae21ddb8cb7349b08bca157a76a` | `20261129090000_allow_undated_event_submissions.sql` | Exact source for the later nullable-date behavior and submitter-side validation/upload cleanup changes. |
| PR #180 / merge commit head `f8f2cc9e6031e07f9646ad827319bdcf476604b4` | `20261201100000_phase_event_submission_rate_limit.sql`, `20261201110000_phase3_event_submission_review_mfa_guard.sql` | Later security hardening was merged to the PR's base branch; this is not evidence that the older hosted migration bodies have been recovered. |

PR #172 was closed without merge. Its two migration filenames overlap PR #180's later security work, so PR #172 must not be treated as the applied source. PR #180 is the merged lineage for those later files.

### Remaining historical gaps

The original hosted names `event_submissions_moderation`, `event_submission_poster_uploads`, `harden_event_submission_validation`, and `harden_event_submission_rules_v2` still do not have exact historical SQL body provenance in the recovered current migration history. The PR ancestry confirms later UI, review-scope, date, rate-limit and MFA changes, but does not supply the original initial CREATE TABLE / storage bucket / validation migration bodies. The current live schema and poster bucket/RLS inspection remains evidence of resulting effects only.

Similarly, the recovered anonymous-chat SQL files are development/manual-application artifacts and cannot be upgraded to exact hosted migration provenance. The initial hosted chat bootstrap and subsequent private-chat changes remain unresolved at SQL-body level.

### PR #222 latest CI check

At head `735baf47c45b733d58ca6982938382c9e95cd9b9`, the commit-associated `Multi-college platform smoke checks` workflow completed successfully, and the `Deploy Hapn to GitHub Pages` workflow completed successfully. These are the workflows associated with this docs-only commit; the Pages deploy workflow's result is a workflow success and does not imply a production site deployment. The PR remains open and unmerged.

### Classification after this pass

- Recovered exact historical source bodies: 15 migration files from prior work; plus three anonymous-chat development SQL drafts (not production migration sources).
- Confirmed later event-submission lineage: PRs #40, #108, #131, #133 and #180.
- Not recovered: original hosted SQL bodies for the four early event-submission names and the initial anonymous-chat/private-chat bootstrap names.
- No production SQL, migration ledger, Auth/profile data, Edge Functions, secrets, or Cloudflare settings changed.
## Final targeted source-search result — manual Supabase setup evidence — 1 December 2026

PR #63's retained `dev/anonymous-chat-setup.md` provides direct historical documentation that the initial public chat tables, RLS, rate-limit trigger and Realtime publication, plus the random private-chat tables/RPCs and `chat_admin_read_messages` policy, were applied manually to the Hapn Supabase project. It also records live verification of the queue function privileges and the admin-read policy. The same document explicitly labels the SQL artifacts under `dev/` as development branch files and states that the original public-chat setup SQL is not present in that artifact list.

This resolves an important distinction for the hosted names `create_anonymous_chat_tables`, `enable_realtime_for_anonymous_chat_messages`, `restrict_chat_policies_to_anonymous_sessions`, `add_admin_moderation_policies_for_chat`, `hapn_random_private_chat`, and related early chat entries:

- **Historical application evidence:** yes — the development setup note says the structures/policies were manually applied to the correct Hapn Supabase project.
- **Exact original hosted SQL bodies:** no — the setup note does not include those original SQL bodies. The three recovered `.sql` files remain development/manual-application drafts and are not safe replay sources.
- **Later live effect evidence:** yes — the read-only production reconciliation documented in PR #170 observed the resulting chat tables, policies, functions, publication and subsequent hardening. This does not reconstruct the original DDL.

### Event-submission bootstrap evidence

The earliest recovered event-submission PR ancestry shows the admin review page and client code already querying/inserting `public.event_submissions` and uploading to the `event-posters` bucket before the later tracked security migrations. PR #40 adds only a subsequent rate-limit migration; later PRs add college association, role scoping, optional-date handling and MFA/rate-limit guards. No exact original CREATE TABLE, initial moderation-policy or poster-bucket provisioning SQL was found in the searched commit/PR ancestry. Therefore the four early hosted event-submission names remain **live-effect verified where inspected, but exact original SQL-body provenance unrecovered**.

### Search boundary and final classification

- Searched retained anonymous-chat development branch artifacts, PR #63/#64 and later chat security PR ancestry; reviewed `dev/anonymous-chat-setup.md` and its manual-application statements.
- Searched event-submission PR ancestry including #40, #49, #108, #131, #133, #172 and #180, and the associated migration commits.
- No exact original source SQL for the early hosted chat bootstrap or event-submission bootstrap names was located in those sources.
- Do not convert manual-application notes or current catalog state into fabricated migration files. Preserve the distinction between (1) ledger row exists, (2) historical note says manually applied, (3) current live effects observed, and (4) exact SQL body recovered.
- Remaining recovery avenue, if exact bodies are required, is a historical Supabase SQL editor export/backup or a pre-migration database snapshot. The Git repository search path has reached a defensible stopping point for these missing original bodies.

## Follow-up source reconciliation — additional renamed migration candidates — 1 December 2026

A second pass compared the live hosted ledger names against the current main-branch migration tree and the Git commit that first introduced several semantically matching SQL files. Four additional candidate source mappings were located:

| Hosted ledger name | Candidate repository migration | First source commit | Assessment |
|---|---|---|---|
| `allow_anonymous_chat_signup_without_campus_email` | `supabase/migrations/20261115173000_allow_anonymous_chat_signup.sql` | [`07501d5`](https://github.com/Arbaj-k/hapn/commit/07501d579fe893d6b53a4ace71a5cf7d3db56d30) | Strong semantic candidate; filename omits the hosted suffix `without_campus_email`. |
| `campus_board_college_scoped_push_deliveries` | `supabase/migrations/20261117000100_campus_board_college_push_deliveries.sql` | [`d36258c`](https://github.com/Arbaj-k/hapn/commit/d36258c3a08b7c286afff7e4dd59ce3d13ebf0f1) | Strong candidate; hosted and source names differ only by `scoped` wording. |
| `harden_security_definer_trigger_search_paths` | `supabase/migrations/20261119001300_harden_security_definer_trigger_search_path.sql` | [`642667f`](https://github.com/Arbaj-k/hapn/commit/642667f801b6c524a0f143c4da4ab1ad1353817b) | Strong semantic candidate; singular/plural filename difference. |
| `restrict_push_delivery_tables_to_service_role` | `supabase/migrations/20261119000200_lock_down_campus_push_deliveries.sql` | [`ca70041`](https://github.com/Arbaj-k/hapn/commit/ca7004107f2ca626b815d04d2c96391321fee92d) | Strong semantic candidate; source commit title explicitly says campus push deliveries restricted to service role. |

The candidate files and their introducing commits are real repository evidence. They do **not** prove that the hosted ledger row was generated from that exact SQL body: the hosted migration ledger contains version/name metadata, not a SQL-body checksum or stored original body. Therefore these four mappings are recorded as **candidate provenance**, not exact-body recovery and not permission to replay the migrations.

The source commit history also shows that the candidate files were introduced in the following commits:
- Anonymous chat signup: PR #83 commit `07501d5`.
- College-scoped Campus Board push delivery: `d36258c`.
- SECURITY DEFINER trigger search-path hardening: `642667f`.
- Service-role-only Campus Board push delivery: `ca70041`.

The hosted production ledger was queried read-only for this pass. No ledger rows were inserted, updated, or deleted; no migration was applied; no production data or configuration was changed.

### Updated recovery count

- 15 historical SQL source bodies remain recovered from the earlier exact-commit inspection.
- Four additional repository files now have plausible hosted-name candidates with first-introducing commit evidence.
- These four are not promoted to exact hosted-body provenance without a body checksum, historical SQL export, backup, or other independent evidence.
- The early event-submission bootstrap and anonymous/private-chat bootstrap SQL bodies remain unrecovered; their manual-application documentation and later live-effect checks are still separate evidence classes.


## Phase 4 production compatibility and backfill preflight — 1 December 2026

A read-only production catalog/data inspection was performed against the Phase 4 migration chain before considering any hosted migration execution.

### Current production state

- `public.profiles` currently contains 4 rows: 1 `super_admin` and 3 `college_admin` rows.
- The production `profiles.role` check currently permits only `super_admin` and `college_admin`; the Phase 4 base migration explicitly replaces this constraint to add `student`.
- The production `profile_college_role_check` currently permits only the two admin-role shapes; the Phase 4 base migration replaces it with a student-compatible check.
- The existing `profiles` table has only the original identity/admin columns. The Phase 4 student fields and `public_id` are absent.
- `public.campus_members` contains 9 rows. All 9 have a matching Auth user, a valid lower-case email, and an active college. No duplicate member user IDs or duplicate member emails were found.
- Production has 13 non-anonymous Auth users with email: the 4 already-profiled admins plus 9 existing Campus Board students. There are 98 anonymous Auth users, which the Phase 4 backfill correctly excludes.
- No active pending admin invitations were found in the backfill preview.
- The Phase 4 objects `college_verification_requests`, `college_verification_tokens`, `public_profiles`, and the `profile-avatars` bucket are absent.
- The existing `ensure_campus_member()` return signature matches the Phase 4 replacement signature. Existing student self-update policy and membership update policy are present and are explicitly replaced/revoked by the Phase 4 migration.
- One existing Auth signup trigger, `on_auth_user_created_campus_member`, is replaced by the Phase 4 migration; the email-confirmation trigger is added as a second path.
- All existing profile role/college values satisfy the Phase 4 target constraints. The existing Campus Board membership rows satisfy the proposed backfill's Auth-user and active-college joins.

### Backfill preview — no writes performed

The Phase 4 base migration's two insert paths would create exactly 9 student profile rows from the existing 9 Campus Board members / non-anonymous Auth identities. The four existing admin profile rows remain untouched because the inserts use the existing user IDs and `ON CONFLICT DO NOTHING`. The second Auth-user insert does not create duplicate student rows for those same nine users.

The Phase 4 public-ID follow-up would then assign opaque UUIDs to the resulting profile rows and link existing Campus Board posts through their existing `user_id`. This was assessed from the migration SQL and current catalog/data counts; no public IDs or profile rows were written in production.

### Safety and rollout decision

- **Compatibility preflight:** passed for the currently inspected profile roles, profile constraints, Campus Board/Auth linkage, active-college references, and expected backfill counts.
- **Production Phase 4 activation:** not performed. The migration chain includes schema, trigger, RPC, RLS, storage, and profile-backfill changes; it still requires a controlled rollout window and final full-chain review.
- **No production changes:** no SQL migration, DDL, DML, Auth change, storage bucket change, migration-ledger edit, or policy change was performed during this preflight.
- **Remaining rollout gate:** Phase 3 admin MFA is not fully enrolled (2 of 4 active admins have verified TOTP). Do not enable AAL2 enforcement or proceed with dependent admin workflow rollout until the remaining admins enroll and complete a verified AAL2 sign-in.

This preflight is a snapshot of the inspected production state on 1 December 2026. Re-run it immediately before any future migration application because production data and catalog state may change.


## Anonymous-chat bootstrap provenance follow-up — 1 December 2026

A targeted GitHub search for the original chat schema and matchmaking definitions found the following:

- `dev/anonymous-chat-schema.sql` (historical commit `44de21f22532333aa465e711b8cb84f60e24db7f`) is the development-only baseline for group chat tables, initial RLS and grants.
- `dev/anonymous-chat-random-match-migration.sql` (historical commit `b51b954d1ee3a09af201ede5cb54e7af96b50e6c`) contains the development draft for `chat_match_queue`, `chat_private_conversations`, `chat_private_messages`, matching/leave RPCs and initial participant policies.
- `dev/anonymous-chat-setup.md` records that the original public chat setup, Realtime publication, random private-chat schema/RPCs, and follow-up report policy were manually applied to the correct Supabase project. It also notes that the original production setup SQL was not included in the recovered artifacts.

The live-effect documentation in the existing reconciliation records that Realtime currently includes `chat_messages` and `chat_private_messages`, and that current participant policies and later report-only moderation superseded the early raw-admin-read policy.

**Classification:** historical manual-application evidence and live-effect corroboration recovered; exact hosted SQL bodies for `create_anonymous_chat_tables`, `enable_realtime_for_anonymous_chat_messages`, `restrict_chat_policies_to_anonymous_sessions`, `hapn_random_private_chat`, and related early chat ledger entries remain unrecovered. The `dev/` SQL drafts are not exact production sources and must not be replayed.

No production SQL, migration ledger, data, policies, or functions were changed.


## Event-submission and poster-storage provenance follow-up — 1 December 2026

A targeted search of the early repository bootstrap, README instructions, tracked storage-policy changes, and later admin-security migrations recovered additional **poster-storage provenance**, but not the original hosted event-submission table/moderation SQL bodies.

### Poster bucket bootstrap evidence

- The repository's original `supabase/schema.sql` contains an explicit bootstrap block for `storage.buckets`: it inserts bucket `event-posters` as public, with a 5 MiB file-size limit and allowed MIME types `image/jpeg`, `image/png`, and `image/webp`. It creates public-read access and initial admin-only insert/update/delete policies on `storage.objects`.
- The README's setup instructions explicitly say that `schema.sql` already creates the `event-posters` bucket and its policies, and tell an operator to run the schema script / inspect Storage in the dashboard. This is strong evidence that the initial bucket provisioning was part of the manual bootstrap workflow, rather than a recovered standalone hosted migration file.
- The original bootstrap storage policy is broad at the role level: any account accepted by the original `public.is_admin()` helper can upload, replace, or delete objects in the bucket. The README confirms intended public viewing and admin-only writes; it does not prove the exact SQL body of hosted ledger entry `event_submission_poster_uploads`.
- `20261112_multi_college_platform.sql` is a recovered tracked follow-up. It drops the original generic admin write policies and replaces them with separate Super Admin policies plus College Admin policies constrained to the first folder segment matching `public.current_college_id()::text`. This is a concrete source for the later college-folder-scoping behavior, not the initial bucket creation or original hosted migration body.
- `20261020_admin_mfa_hardening.sql` is another recovered tracked follow-up: it replaces generic event-poster write policies with MFA-gated upload/update/delete policies using `public.is_admin_mfa()`. This is a later security layer, not evidence that the original bootstrap policies were AAL2-gated.
- Current Phase 3 migrations add database triggers on `storage.objects` for `event-posters` to require AAL2 and a live admin session on privileged writes. Those source migrations are not production-applied, as separately recorded in the Phase 3 activation audit.

### Event-submission table and moderation bootstrap

- The early README/schema bootstrap recovered here documents the original `events` table and event-poster bucket; it does not recover an exact original `CREATE TABLE public.event_submissions` body or the original moderation-policy SQL.
- The earliest event-submission admin page/client ancestry establishes that the table and bucket were already in use before later tracked migrations. PR #40 is a subsequent rate-limit change; later tracked migrations add college association/review scoping, nullable dates, and Phase 3 rate-limit/AAL2 controls. These later files cannot be substituted for the original bootstrap SQL.
- The four early hosted rows — `event_submissions_moderation`, `event_submission_poster_uploads`, `harden_event_submission_validation`, and `harden_event_submission_rules_v2` — therefore remain **unrecovered exact SQL bodies**. The poster bucket's bootstrap source and later policy evolution are now better documented, but the exact hosted row-to-file mapping is still unproven.

### Safe reconciliation outcome

- Classify the initial `event-posters` bucket and generic public-read/admin-write policies as **repository bootstrap source recovered; manual-application provenance supported by README; exact hosted ledger body unproven**.
- Classify the college-folder scoping and MFA policy changes as **tracked later source recovered**, with their own production activation status checked separately.
- Do not replay `supabase/schema.sql` against production: it is a broad bootstrap script, not a forward-only migration, and contains policy/bucket upsert operations.
- Do not infer that the four early hosted event-submission rows are safe to mark applied from the current bucket/schema effects alone.
- No production SQL, storage bucket, storage object, policy, migration ledger, or event-submission data was changed during this follow-up.


## Event submission live-catalog reconciliation — read-only refresh, 1 December 2026

A fresh read-only production catalog query compared the live `storage.objects` policies for `event-posters` and all CHECK/FK/PK constraints on `public.event_submissions`.

### Live poster policy set confirmed

- Public SELECT is limited to `bucket_id = 'event-posters'`.
- Public INSERT is not general bucket upload: it requires the first folder segment to be `submissions`, an allowed JPG/JPEG/PNG/WebP extension, and a UUID-shaped filename with matching image extension.
- College Admin INSERT/UPDATE/DELETE is limited to the first folder segment matching `current_college_id()::text`.
- Super Admin INSERT/UPDATE/DELETE policies are separate.
- This confirms the intended least-privilege outcome of the later poster-storage evolution. It does not recover the exact SQL body of hosted migration `fix_public_event_poster_upload_filename_policy`, nor prove the original body of `event_submission_poster_uploads`.

### Live event-submission constraints

The current catalog includes HTTPS poster and registration-link checks, submitter email format and length checks, submitter-name/title length checks, content length checks, allowed status values, college foreign key, and nullable end-date ordering. Several overlapping constraints remain, including:
- Three equivalent registration-link HTTPS checks under different names.
- Two description length checks (5,000 and 10,000 characters).
- Two short-description length checks (200 and 500 characters).
- Two submitter-name length checks (1–100 and trimmed 2–100).
- Two title length checks (1–120 and trimmed 3–120).

These overlaps are live facts, not a recommendation to drop any constraint. Their exact migration provenance remains unresolved. The hosted name `fix_event_submission_email_validation_constraint` has a live email format constraint candidate, but exact source/body and whether it introduced or only repaired the check remain unproven.

### Decision

- The public poster-upload policy is currently constrained to a dedicated `submissions/` path and UUID filenames; this is materially safer than the original public-read/admin-write bootstrap.
- The four original event-submission hosted SQL bodies remain unrecovered. The two later hosted names `fix_public_event_poster_upload_filename_policy` and `fix_event_submission_email_validation_constraint` also lack exact source files in the current repository inventory.
- Preserve all overlapping constraints and storage policies until their historical source is mapped and a reviewed forward migration explicitly addresses them.
- This was a read-only catalog inspection. No production SQL, policies, constraints, bucket settings, migration ledger, or event-submission rows were changed.


## Campus Board unmatched hosted migrations — live-effect and source reconciliation, 1 December 2026

A read-only production catalog refresh was paired with inspection of the current tracked Campus Board migration chain and browser usage.

### Campus post image storage

- Live bucket `campus-post-images` exists, is public, has a 5 MiB limit, and permits JPEG, PNG, WebP, and GIF.
- Live storage policies allow public SELECT for this bucket. Authenticated INSERT/UPDATE/DELETE require `is_real_campus_user()` and the first folder segment of the object path to equal the caller's Auth UID.
- The current Campus Board client uploads to `campus-post-images/{auth.uid()}/{timestamp}.jpg`, which is consistent with the live ownership-folder policy.
- This verifies the current bucket and policy effect. It does not recover the original standalone hosted SQL body `campus_board_post_image_storage`; no exact migration source was found in current `main`. Do not reconstruct or replay that migration from the current state.

### Campus Connect and member profile helpers

- Live `ensure_campus_member()` is SECURITY DEFINER with an empty search_path. It requires a signed-in, email-confirmed user, excludes users already represented in `profiles`, maps the email domain to an active college/domain, and uses an upsert keyed by the campus-members primary key.
- Live `update_campus_member_profile(text,text,text)` is SECURITY DEFINER with an empty search_path. It checks the caller's membership, trims the display name, validates academic year and optional WhatsApp phone, and updates the member/private-contact rows.
- The current tracked source chain includes `20261115000000_campus_board_email_domains.sql`, `20261115000100_campus_board_posts.sql`, `20261115000300_campus_connect_original_backend.sql`, and `20261115000500_privacy_hardening_campus_board.sql`. These establish the later repository implementation and security posture. Their source/version names do not prove they are byte-identical to hosted entries such as `campus_connect_security_fixes`, `correct_campus_rpc_nullif_coalesce_calls`, or `fix_campus_member_profile_trim_function`.
- The live helper definitions were inspected directly and do not show an ambiguous unqualified `user_id` reference in the current `ensure_campus_member()` body. This is a live-effect observation, not proof of the exact historical repair migration.

### Public feed and visibility hardening

- Live `get_public_campus_board_colleges()` returns active college IDs/names only; it is SECURITY DEFINER with an empty search_path.
- Live `get_public_campus_board_posts(uuid)` is SECURITY DEFINER with an empty search_path and returns only the selected active college's active, non-expired posts with `visibility = 'all'`; it excludes posts present in `campus_post_reports`, orders newest first, and caps output at 100.
- The tracked source chain includes a first global public-preview RPC (`20261126000100_public_campus_board_preview.sql`) followed by a college-scoped replacement (`20261126000300_share_n_care_college_scoping.sql`). The live function is stricter than that local college-scoping source because it additionally filters `visibility='all'` and excludes reported posts. Treat the hosted `safe_public_campus_board_feed`, `share_n_care_college_scoped_public_feed`, and `restrict_public_campus_posts_to_public_visibility` entries as a layered/hardened live effect; exact per-row SQL bodies remain unproven.
- `20261126000200_revoke_anon_private_campus_reads.sql` is a tracked source for revoking anon table SELECT on private Campus Board tables; it is not itself proof of the original hosted row body.

### Classification and safety decision

- `campus_board_post_image_storage`: **live bucket/policies verified; exact original SQL source unrecovered**.
- `campus_connect_security_fixes`, `correct_campus_rpc_nullif_coalesce_calls`, `fix_campus_member_profile_trim_function`: **live helper effects inspected; exact original hosted bodies unrecovered**.
- `safe_public_campus_board_feed`, `share_n_care_college_scoped_public_feed`, `restrict_public_campus_posts_to_public_visibility`: **layered public-feed behavior verified; later tracked candidates exist, but exact hosted row-to-source mapping/body is not proven**.
- No production bucket, object, policy, table, function, data, or migration-ledger row was changed. No historical draft or current migration was replayed.


## Inbox, student notifications and event submission — fresh live reconciliation, 1 December 2026

The hosted ledger was re-read from Supabase and the following current production catalog checks were performed. All checks were read-only.

### Hapn Inbox

- `hapn_inbox` exists with RLS enabled. Its only browser-facing policies are authenticated SELECT and UPDATE scoped to Super Admin or College Admin for `current_college_id()`.
- Authenticated column privileges allow SELECT of inbox fields and UPDATE only of `status`, `admin_reply`, `replied_by`, `replied_at`, and `updated_at`; this matches the intended moderation write scope. Anon has no table policy/grant in the reviewed inventory.
- Live `submit_hapn_inbox(uuid,text,text,text,text,text,text,uuid,text)` remains SECURITY DEFINER with an empty search_path and is the legacy 9-argument RPC. Its body validates message/source fields, derives event-report college from the event, and applies advisory-lock-backed email/account rolling quotas (3/hour + 8/day per normalized email; 5/hour + 12/day per authenticated user).
- The Turnstile replacement is not active: the 10-argument RPC is absent, the migration `20261130180000_inbox_turnstile_server_verification.sql` is not in the hosted ledger, and the replacement Edge Function/secret activation has not been verified. Do not describe the public Inbox as Turnstile-protected yet.

### Student in-app notifications

- The hosted ledger contains `student_in_app_notifications` at `20261126115003`; current source candidate is `20261126001100_student_in_app_notifications.sql`.
- Live `campus_notifications` has the expected `target_url` and `source_key` columns, and its notification type supports event, fest, connect and reply in addition to the original connection statuses.
- Live triggers were confirmed for published college events, published college fests, new Connect posts, and community replies. Existing connection-request notification trigger is also present. The notification delivery helper and trigger functions use SECURITY DEFINER with an empty search_path; direct browser EXECUTE is revoked from the helper functions.
- RLS on `campus_notifications` is enabled. Authenticated SELECT and UPDATE policies require a genuine Campus Board user and restrict rows to `auth.uid()`.
- This is a strong live-effect match for the hosted student notification migration; the catalog confirms the schema/trigger behavior, not a byte-for-byte hosted SQL body.

### Event submission moderation and security

- Live `event_submissions` RLS includes public INSERT only for pending, unreviewed submissions tied to an active college; College Admin SELECT/UPDATE is scoped to `current_college_id()`; Super Admin retains the ALL policy. This matches the intended college-scoped moderation model.
- The table remains date-optional and has its college FK. The live constraints still include overlapping URL and length checks previously recorded; do not drop duplicates without exact provenance.
- Fresh catalog check: `limit_event_submission_rate()` is absent; there are zero user-defined triggers on `event_submissions`; Phase 3 AAL2 and live-session guard functions (`require_admin_aal2_for_sensitive_writes()`, `require_live_admin_session_for_sensitive_writes()`, `is_live_auth_session(uuid,uuid)`) are absent.
- Therefore, the public event submission rate-limit and admin MFA/live-session enforcement migrations merged in PR #180 are still not production-active. Their source files are forward-only and depend on the Phase 3 security foundation; do not apply the event review guard ahead of those dependencies.
- The older hosted event-submission validation/moderation rows remain only partially source-recovered. Current live constraints and policies show behavior, but cannot prove exact historical migration SQL.

### Updated classification

- `student_in_app_notifications`: **live behavior/schema/trigger effects verified; exact hosted body not independently compared**.
- `create_hapn_inbox_and_college_scoped_moderation`, report-routing and inbox column-permission rows: **live table, RLS, trigger and column-grant effects verified; hosted source aliases are not exact-body proof**.
- `strengthen_hapn_inbox_abuse_limits`: **live stronger rate limits verified; local weaker rate-limit candidate is superseded, not equivalent**.
- `20261130180000_inbox_turnstile_server_verification`: **not in production ledger; 10-argument RPC absent; activation blocked**.
- Event submission rate limit and MFA/live-session review guards: **not in production; explicit missing functions/triggers confirmed**.

No production SQL, data, policies, constraints, Edge Functions, secrets, or migration-history rows were changed.


## Final unmatched migration and legacy-collision pass — 1 December 2026

### Ledger reconciliation totals

A fresh Supabase migration-history read returned 69 rows and 68 distinct names. The current-main comparison recorded earlier remains:
- 27 hosted rows with a normalized-basename candidate (26 distinct candidate names because `remove_fest_activity_limit` occurs twice).
- 42 hosted rows without a same-name migration file in current `main`.
- 61 current-main migration files without a same-name hosted row.
- Only one exact version-plus-filename match in the prior row-level comparison.
- The two hosted `remove_fest_activity_limit` versions remain unresolved as separate historical executions; one Git source blob was recovered, but it does not identify the body for each hosted row.

These are inventory counts, not a list of migrations safe to replay. A candidate name, matching effect, or later replacement does not establish byte-identical SQL.

### Push delivery and FCM token migration effects

Fresh production catalog checks confirmed:
- `fcm_device_tokens` exists with RLS enabled, unique FCM token, Auth-user FK with cascade, and a user index. No browser policies or anon/authenticated table grants were found; table privileges are limited to postgres and service_role.
- `campus_push_deliveries` exists with RLS enabled, post primary key, college and post FKs, nonnegative recipient count, pending/sent status check, and college-created index. No browser policies or anon/authenticated table grants were found; table privileges are limited to postgres and service_role.
- This corroborates the hosted `create_fcm_device_tokens` and `restrict_push_delivery_tables_to_service_role` security effects. It does not prove exact original hosted SQL bodies.

### Event, fest and archive legacy behavior

- Live `events` RLS has public read for published events, College Admin operations scoped to `current_college_id()`, and Super Admin policies.
- Live `fests` RLS has public read for published fests, College Admin operations scoped to their college, and Super Admin management.
- `event_archive` still exists with RLS enabled and a Super Admin-only management policy. The current archive-removal behavior is a UI/feature removal; 30 historical archive rows remain. No historical records were deleted.
- These live catalog effects corroborate the multi-college, fest permission, event visibility and archive-disable lineage. They do not recover every hosted SQL body independently.

### Remaining source-recovery boundary

The repository/PR/commit history review and fresh live-effect checks do not recover exact SQL bodies for these older hosted entries:
- Four early event-submission bootstrap/hardening entries: `event_submissions_moderation`, `event_submission_poster_uploads`, `harden_event_submission_validation`, `harden_event_submission_rules_v2`.
- Later event repair entries: `fix_public_event_poster_upload_filename_policy`, `fix_event_submission_email_validation_constraint`.
- Campus Board repair/storage entries: `fix_ensure_campus_member_user_id_ambiguity`, `campus_board_post_image_storage`, `campus_connect_security_fixes`, `correct_campus_rpc_nullif_coalesce_calls`, `fix_campus_member_profile_trim_function`, `safe_public_campus_board_feed`, `restrict_public_campus_posts_to_public_visibility`.
- Early anonymous/private-chat bootstrap entries: `create_anonymous_chat_tables`, `enable_realtime_for_anonymous_chat_messages`, `restrict_chat_policies_to_anonymous_sessions`, `add_admin_moderation_policies_for_chat`, `chat_admin_read_messages_policy`, `hapn_random_private_chat`, and related early chat setup rows.
- The standalone report-routing completion entry `complete_hapn_central_report_routing`; its live trigger/function effect is verified, but its standalone original body is not present in current migrations.
- The duplicate `remove_fest_activity_limit` row's independent second body.

Some later migrations supersede or harden these effects. Do not recreate old versions from live definitions or replay old SQL. Exact recovery now requires an external historical artifact not exposed by the repository or hosted ledger: original SQL Editor exports, migration backups, CI artifacts, or a database snapshot containing migration source. If those artifacts are unavailable, retain the explicit unrecovered classification.

### Safe execution decision

- No `migration repair`, `db push`, manual replay, `apply_migration`, or ledger-row deletion is authorized by this reconciliation.
- No schema change should be applied solely to make the local migration directory resemble the hosted ledger.
- Phase 3/4/5 activation remains dependency-gated as already recorded: Phase 3 AAL2/live-session foundation and verified admin enrollment precede dependent admin guards; Phase 4 student profile migration chain requires a staging dry run and production re-preflight; Phase 5 block controls require the Phase 4 identity prerequisites.
- No production SQL, data, policy, bucket, Edge Function, secret, or migration-ledger state was changed during this pass.
