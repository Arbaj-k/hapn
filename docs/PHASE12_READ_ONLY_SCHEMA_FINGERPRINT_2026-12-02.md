# Phase 12 — Read-only schema fingerprint capture

**Branch:** `phase12-readonly-schema-fingerprint`  
**Scope:** Free/local validation and preparation only. No paid Supabase branch, no production writes, no deployment.

## Purpose

Capture a privacy-minimized, deterministic-enough catalog snapshot before any migration reconciliation or privilege remediation. The query reads schema metadata only. It does not read application row contents and does not return function source text.

## How to run

1. Open the Hapn production Supabase SQL Editor.
2. Review `supabase/operations/phase12_read_only_schema_fingerprint.sql`.
3. Run it as a single query in read-only review mode.
4. Export the single JSON result to a restricted local file with capture timestamp.
5. Do not post the raw JSON publicly; it reveals internal schema names, policy expressions, grants, and function fingerprints.
6. Repeat the same query against a disposable local Supabase instance after applying only the individually verified historical chain.
7. Compare JSON sections. Treat expected environment-only differences (owners, extension versions, timestamps) separately; do not normalize away policy, grant, trigger, constraint, or function-hash differences.

## Captured catalog

- Hosted migration ledger versions and names
- Public relation owners, RLS flags, column definitions and defaults
- Constraints and validation status
- Index definitions
- Non-internal triggers and enabled state
- RLS policies and expressions
- Public routine signatures, security-definer/volatility/configuration metadata, and MD5 fingerprints of definitions (not source text)
- Browser table grants for `anon` and `authenticated`
- Public-schema default ACLs

## Safety limits

- SELECT/catalog inspection only; no DDL/DML, grants, role changes, migration repair, Auth changes, or Edge Function changes.
- Does not prove historical SQL provenance by itself. A catalog fingerprint shows current effects, not which migration body produced them.
- Does not include table data, Auth identities, Storage object contents, secrets, or Edge Function configuration.
- If the hosted `supabase_migrations.schema_migrations` table is inaccessible to the executing role, stop and use the already authorized read-only migration inventory query; do not change permissions to make this query work.

## Gate to next phase

Do not generate or execute production migrations until:
1. Exact historical SQL bodies are recovered or explicitly classified as unavailable.
2. Each hosted ledger version is tied to a source hash or documented disposition.
3. A production backup is available and restore-tested outside production.
4. The disposable rehearsal reproduces the verified current catalog closely enough to explain every relevant difference.
5. An ordered forward-only migration set has preflight and postflight assertions plus an approved rollback/restore procedure.
