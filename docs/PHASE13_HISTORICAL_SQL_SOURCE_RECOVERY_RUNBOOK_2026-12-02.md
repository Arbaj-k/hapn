# Phase 13 — Historical migration SQL source recovery runbook

**Date:** 2026-12-02  
**Purpose:** Recover authoritative SQL bodies for hosted migration versions before any migration-history repair or production deployment.

## Why this is required

The hosted migration ledger records migration version/name metadata, not the original SQL body. A same-name file, nearby timestamp, current schema effect, or current database backup is not proof of which SQL body ran for a historical version.

## Evidence sources to check, in priority order

1. **Original deployment machine / CI artifact**
   - Locate the exact repository checkout or archived artifact used for the deployment.
   - Preserve the original migration file bytes and record its commit SHA, path, and SHA-256.
   - Include the CI/deployment run URL and timestamp that ties that checkout to the hosted migration version.
2. **Git history and all branches/tags**
   - Search repository history for the hosted migration name and version.
   - Inspect renamed/deleted files and commits before/after the relevant deployment.
   - Record the full commit SHA and exact blob SHA; do not treat a filename match alone as proof of deployment.
3. **Developer/operations backups**
   - Recover archived project folders, release bundles, or source-control mirrors from the deployment period.
   - Preserve originals; work from copies and hash the recovered SQL.
4. **Supabase operational records**
   - Review available deployment logs, CLI output, and SQL Editor history where retained.
   - Capture records that explicitly tie the SQL content or artifact to the hosted migration version.
   - A migration list or ledger row by itself supplies metadata only, not the SQL body.
5. **Database backup / schema dump**
   - Use a backup or schema-only dump as evidence of the database state at its capture time and to support effect comparison.
   - Do **not** label a schema dump as the original per-migration SQL. It cannot, by itself, reconstruct the exact historical statement sequence or prove which migration created an object.

## Safe recovery procedure

For every hosted ledger row:

1. Create a separate evidence folder named by the 14-digit hosted version.
2. Save the recovered source unchanged as `source.sql`; do not normalize or reformat the evidence copy.
3. Compute SHA-256 and record source URL/path, commit/blob SHA, deployment run, and capture date.
4. Compare the source with candidate repository files and classify:
   - `exact_source_and_deployment_link_proven`
   - `exact_source_recovered_deployment_link_missing`
   - `renamed_or_retimestamped_candidate_unproven`
   - `effect_only_match`
   - `source_unavailable`
   - `divergent_or_conflicting_sources`
5. Have a second reviewer inspect DDL, DML, functions, triggers, policies, grants, storage changes, dependencies, and destructive statements.
6. Attach evidence references and reviewer notes to the Phase 13 CSV. Never fill a SHA or classification from inference.

## Duplicate migration name handling

The two hosted `remove_fest_activity_limit` versions (`20261020212123` and `20261020212316`) must be investigated independently. One current repository candidate does not prove either hosted version, nor whether both ran the same SQL.

## Do not use these as substitutes for source recovery

- `supabase migration list --linked`
- A matching migration name or timestamp
- The current production schema fingerprint
- A current backup or schema-only dump, without original deployment artifacts
- A guessed reconstructed SQL file based on current object definitions

## Stop conditions

If the exact body and deployment provenance cannot be recovered, mark the row `source_unavailable` or `renamed_or_retimestamped_candidate_unproven` and keep it unresolved. Do not insert ledger rows, run `migration repair`, use `db push --include-all`, or replay candidate migrations to make the inventory appear consistent.

## Production safety boundary

This runbook is evidence preparation only. It does not authorize production changes. Any future migration activation requires a separately reviewed execution plan, verified restorable backup/restore test, current preflight, and explicit production approval.
