# Phase 11 — Production Migration Reconciliation & Privilege Remediation

Date: 2026-12-02
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`
Scope: read-only live database inspection, current-main migration inventory, and preparation of a read-only preflight. No production mutation.

## Executive decision

**Production migration execution remains blocked.** The live migration ledger and current repository migration filenames do not share a trustworthy one-to-one history. A single same-version/same-name file was found; the remaining differences include renamed/re-timestamped migrations, historical aliases, superseded SQL and missing historical source. This is not evidence that every unmatched file is pending.

No migration was applied, repaired, marked applied, or replayed. No production grants, RLS policies, data, Auth settings, secrets or Edge Functions were changed.

## Refreshed migration inventory — current main

The live `supabase_migrations.schema_migrations` query returned 69 rows. Current `main/supabase/migrations` contains 70 timestamp-prefixed SQL files.

| Comparison | Result |
|---|---:|
| Hosted ledger rows | 69 |
| Current-main timestamp-prefixed SQL files | 70 |
| Exact same-version file/ledger matches | 1 |
| Current-main files without same-version ledger row | 69 |
| Hosted rows without same-version current-main file | 68 |

The one exact match is:
- File: `20261130213826_phase2_security_audit_and_feature_flags.sql`
- Ledger: `20261130213826 / phase2_security_audit_and_feature_flags`

A prior branch-specific checkpoint recorded zero exact matches. This refreshed comparison is against **current main**, where the Phase 2 security-audit migration is an exact match. The branch-specific count should not be reused as the current-main result.

The ledger's latest version remains `20261130213826`. The duplicate hosted name `remove_fest_activity_limit` still has two versions (`20261020212123`, `20261020212316`) while the current repository has one corresponding date-prefixed file. This duplicate requires historical source evidence; it must not be deleted or repaired.

## Provenance rules

Name similarity, timestamps, current schema effects, or matching function bodies do not prove that a specific SQL body was executed for a hosted ledger version. The existing Campus Board email-domain recovery report demonstrates this directly: the historical blob and current file differ in security-relevant grants/policies, and no deployment checksum ties either body to the hosted row.

Existing reconciliation evidence identifies multiple plausible alias/effect matches (including chat signup, push-delivery ACLs, public Share & Care feed, inbox routing/rate limits, and security-definer trigger search paths). Those are candidates or effect-level confirmations, not permission to run `migration repair`.

Required evidence for each hosted row:
1. Exact SQL body from SQL Editor/deployment export/CLI debug/CI artifact/backup or historical DB snapshot.
2. SHA-256 (or documented canonical hash) tied to the hosted version.
3. Diff against candidate repository migration(s), including triggers, policies, grants, indexes, constraints and function bodies.
4. A disposition: exact source recovered, alias/superseded, effect-only match, missing source, or divergent.
5. Independently reviewed dependency and ordering impact.

## Refreshed live privilege evidence

Read-only catalog inspection returned:

| Check | Live result |
|---|---:|
| Public tables with RLS enabled | 31 |
| RLS tables without policies | 3 |
| `anon` table-level grants | 43 |
| `authenticated` table-level grants | 167 |
| `anon` TRUNCATE | 6 tables |
| `authenticated` TRUNCATE | 23 tables |

The three RLS-enabled tables with no policies and no browser grants are:
- `campus_push_deliveries`
- `chat_match_rate_limits`
- `fcm_device_tokens`

These are service-mediated/private tables. Do not add browser policies to make the advisor output look cleaner.

The six `anon` TRUNCATE tables are:
- `chat_rooms`
- `college_email_domains`
- `colleges`
- `event_archive`
- `event_submissions`
- `fests`

The 23 `authenticated` TRUNCATE tables are:
- `admin_invitations`
- `campus_connect_requests`
- `campus_member_private`
- `campus_members`
- `campus_notifications`
- `campus_post_reports`
- `campus_post_saves`
- `campus_posts`
- `chat_community_comments`
- `chat_community_posts`
- `chat_match_queue`
- `chat_messages`
- `chat_private_conversations`
- `chat_private_messages`
- `chat_private_reports`
- `chat_reports`
- `chat_rooms`
- `college_email_domains`
- `colleges`
- `event_archive`
- `event_submissions`
- `fests`
- `profiles`

All inspected public application tables are owned by `postgres`. However, public-schema default ACLs exist for both `postgres` and `supabase_admin`. Their defaults currently include broad browser table rights, sequence usage, and function EXECUTE. The only observed membership involving `postgres` is `cli_login_postgres`; `postgres` is not a member of `supabase_admin`. Therefore, the current postgres-owned migration cannot safely change `supabase_admin` default ACLs using `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin`. Do not assume the existing postgres-only default-privilege migration fixes future objects created as `supabase_admin`.

## Remediation SQL already present in repository

The following reviewed source migrations are present on current main but absent from the hosted ledger:
- `20261201120000_revoke_browser_truncate_public.sql`
- `20261201130000_revoke_browser_reference_trigger.sql`
- `20261201140000_revoke_unused_anon_dml.sql`
- `20261201150000_harden_internal_function_execute.sql`
- `20261202000200_enforce_anon_least_privilege_defaults.sql`

They cover browser TRUNCATE, REFERENCES/TRIGGER, selected unused anon DML, internal helper EXECUTE, and postgres-owned future-object defaults. They are **not cleared for production replay**. The existing migration set needs a consolidated dependency and compatibility review first; blindly applying them out of order could break guest event submissions, public feeds, chat or required RPCs.

The `supabase_admin` default ACL gap needs a separate approved ownership/administration path. Do not attempt role escalation or blanket grants/revokes.

## Prepared read-only preflight

Added:
- `supabase/operations/phase11_read_only_preflight.sql`

It reports the live ledger, browser table grants, RLS tables without policies, default ACLs, default-ACL role memberships, and browser TRUNCATE tables. It contains only SELECT/catalog inspection; no DDL or DML.

## Safe execution order after evidence is complete

1. Recover and hash the exact SQL body for each of the 69 hosted versions, beginning with the duplicate `remove_fest_activity_limit` rows and historical Campus Board source.
2. Build a version-to-source matrix and identify every alias, superseded migration, duplicate, missing source and divergent body.
3. Reconstruct a clean disposable database using the verified historical chain; compare its catalog with production.
4. Produce a dependency graph for the current Phase 3–9 migrations and security migrations; identify which effects already exist and which are genuinely missing.
5. Prepare a single ordered forward migration plan with preflight assertions, postflight assertions, rollback/restore strategy and feature-compatibility checks.
6. Solve the `supabase_admin` default ACL issue using an authorized role/owner path, separately from postgres-owned migrations.
7. Re-run the read-only preflight immediately before a separately approved production window. Apply only the reviewed plan, then verify every expected grant, policy, trigger, RPC, schema object and live feature.

## Stop conditions

Stop if any migration body/hash cannot be attributed, a duplicate ledger row has no original SQL evidence, a migration's live effect is ambiguous, the dry-run queue differs from the reviewed order, or a privilege change would remove a required public/student/admin operation.

**Phase 11 status:** refreshed read-only inventory and privilege preflight are complete; migration provenance is still unresolved; no production remediation was applied. This is not a production security sign-off.
