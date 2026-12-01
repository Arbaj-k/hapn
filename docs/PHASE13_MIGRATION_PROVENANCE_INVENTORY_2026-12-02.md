# Phase 13 — Migration provenance inventory (preliminary)

**Date:** 2026-12-02  
**Production project:** Hapn Supabase (read-only inventory only)  
**Scope:** Compare hosted migration ledger version prefixes with current `main` migration filenames. This is an inventory, not a provenance proof or replay plan.

## Snapshot counts

- Hosted `supabase_migrations.schema_migrations` rows: **69**
- Current `main` timestamped SQL migration files: **88**
- Exact 14-digit version-prefix matches: **1**
- Repository files without a same-version hosted ledger row: **87**
- Hosted ledger rows without a same-version repository file: **68**
- Duplicate hosted migration name: `remove_fest_activity_limit`, versions `20261020212123` and `20261020212316`.

The sole exact prefix match is `20261130213826_phase2_security_audit_and_feature_flags.sql` for hosted version `20261130213826`.

## Interpretation — do not treat counts as pending migrations

A missing version-prefix match does **not** establish that a migration is pending. Repository files may be renamed, re-timestamped, consolidated, superseded, or may represent changes already deployed through another source. Likewise, a hosted ledger row without a matching filename does not prove its SQL is absent from the repository under another name.

No automatic pairing by similar names is accepted as evidence. The duplicate `remove_fest_activity_limit` ledger name is ambiguous until both exact SQL bodies and their effects are recovered.

## Required evidence per hosted ledger row

For each of the 69 hosted versions, capture:

1. Exact SQL body tied to that hosted version (SQL Editor/deployment export, CLI debug output, historical backup, or equivalent authoritative artifact).
2. SHA-256 hash of the recovered body and source provenance.
3. Structural diff against candidate repository SQL, including tables, columns, constraints, indexes, functions, triggers, policies, grants, storage and role effects.
4. Classification: exact source recovered; renamed/re-timestamped; superseded/consolidated; effect-only similarity; source unavailable; or divergent.
5. Independent review of ordering, dependencies, idempotency, destructive behavior and rollback/restore implications.

## Safe next sequence

1. Obtain exact historical SQL/deployment export for the hosted versions.
2. Hash and classify each body; do not infer from names or timestamps.
3. Compare the production catalog fingerprint with a disposable local PostgreSQL/Supabase instance.
4. Produce a forward-only ordered migration set with preflight and postflight assertions.
5. Verify an actual production backup and an isolated restore before requesting a separate production-change approval.

## Explicit exclusions

- No migration pushed, replayed, repaired, or marked applied.
- No production DDL/DML, grants, RLS, Auth, Storage, secrets, or Edge Function changes.
- No paid Supabase staging branch created.
- No deployment or PR merge performed.

## Source snapshot

Hosted ledger was read through the Supabase migration inventory API. Repository file list was read from the GitHub `main` tree on 2026-12-02. Re-run both inventories before any future execution decision because either side may change.
