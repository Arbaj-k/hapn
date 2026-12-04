# Phase 11 — Migration Reconciliation: Refreshed Production Snapshot

Date: 2026-12-04  
Repository: `Arbaj-k/hapn`, branch `main`  
Supabase project: `xeablvxtlxdwuiiawsgq`  
Execution mode: read-only. No production database changes performed.

## Refreshed inventory

A fresh read-only query of `supabase_migrations.schema_migrations` returned **94 hosted ledger rows**.

The current GitHub `main` tree contains:
- **99** SQL files under `supabase/migrations/`
- **82** files with 14-digit timestamp prefixes
- **17** legacy/non-14-digit filenames

Comparing the 82 current 14-digit filename versions with the hosted ledger returned:
- **1 exact version match**
- **81 current timestamped files without an exact ledger version**
- **93 hosted ledger rows without an exact current timestamped filename version**

The one exact match remains `20261130213826_phase2_security_audit_and_feature_flags.sql`.

This version-based comparison is deliberately conservative. It does not establish that unmatched migrations are unapplied, nor that a similarly named migration was executed. A ledger row with no exact filename may be a renamed/aliased/superseded migration or missing historical source.

## Important change from the earlier checkpoint

The prior Phase 11 checkpoint recorded 69 hosted rows and a latest ledger version of `20261130213826`. The live ledger has since advanced to 94 rows; its newest observed versions are dated 2026-12-04, including Phase 4 student verification, public profile view hardening, RLS optimization, Phase 8 event registration and avatar storage policy hardening.

Therefore, the earlier Phase 11 counts and latest-version statement are stale. Do not use them as the current production baseline.

## Safety decision

**Production migration execution remains blocked.** The exact-source/provenance gap remains significant even though the hosted ledger has advanced. Do not:
- run `db push --include-all`
- run migration repair or manually insert ledger rows
- replay migrations based on filename similarity
- apply the five browser privilege remediation migrations as a batch
- change role ownership/default ACLs or remove public RPC grants without a separately reviewed dependency and compatibility plan

The live migration history needs an evidence-backed source-to-ledger mapping first. In particular, preserve the duplicate `remove_fest_activity_limit` versions and recover their exact original SQL bodies before any repair.

## Completed read-only work

- Re-read the live hosted ledger and newest version entries.
- Counted current repository migration files and 14-digit versioned files.
- Recomputed exact version matches against the live ledger.
- Reconfirmed the previously documented single exact version match.
- Inspected the Phase 11 read-only preflight SQL and the five candidate browser privilege migrations; they contain material privilege changes and are not safe to replay blindly.

## Next safe actions

1. Recover exact historical SQL bodies and hashes for hosted versions, beginning with duplicate `remove_fest_activity_limit` and security-sensitive Campus Board/Chat migrations.
2. Build a per-version evidence matrix (exact source, alias, superseded, effect-only, missing, divergent).
3. Reconstruct the verified chain in disposable infrastructure and compare the resulting catalog to production.
4. Review the 5 browser privilege migrations and public/guest callsites in that reconstructed chain.
5. Produce a single dependency-ordered forward plan with preflight, postflight, rollback/restore and feature tests.
6. Obtain a separately approved production maintenance window before any mutation.

## Status

Phase 11's refreshed live inventory is complete. **Migration provenance and safe production remediation are not complete.** No production schema, data, privileges, migration ledger, Auth settings, secrets or Edge Functions were changed by this audit.
