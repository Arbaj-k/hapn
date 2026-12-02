# Phase 26 — Historical SQL Provenance Reconciliation

Date: 2026-12-02  
Repository: `Arbaj-k/hapn`  
Scope: GitHub history and source-body provenance review for two unresolved hosted migration cases. Read-only with respect to Supabase production.

## Executive result

This phase consolidates two historical-source investigations that are especially important to the hosted migration ledger:

1. Campus Board email-domain allowlist: the original SQL blob is recovered, but the current migration file is materially different in security-sensitive grants and policy logic. The exact body applied for hosted version `20261115052100` remains unproven.
2. Duplicate Fest activity-limit migration: one SQL migration body is recovered, and a separate nearby commit is confirmed to be UI-only. The hosted ledger still contains two same-name versions, and Git history contains only one SQL migration-file addition. Neither hosted row can be individually attributed to that body.

**No production SQL, migration ledger, schema, data, Auth settings, Storage policies, Edge Functions, or deployment was changed.** No migration repair, replay, rename, delete, or push was performed.

## 1. Campus Board email-domain allowlist

### Recovered historical source

- Hosted candidate: `20261115052100 / campus_board_email_domains`
- Historical source commit: `5c88f77d36b8d7d3ad689b88d0d342c8fae856b8`
- Historical path: `supabase/migrations/20261115000000_campus_board_email_domains.sql`
- Historical Git blob: `b4e56b132b4cb1f45ea08ac3856460c3a4c731ed`
- Historical commit time: 2026-11-15 05:12:26 UTC
- Hosted version timestamp: 2026-11-15 05:21:00 UTC
- Current branch blob: `87fb1558a05b4ad5af1eb1d01aedc736813d21e5`

The recovered commit adds the domain allowlist, Campus Board member table, RLS policies, Super Admin domain-management RPC, Auth signup trigger, and `ensure_campus_member()`.

### Security-relevant source drift

The historical source and current branch source are not byte-identical:

| Area | Historical blob | Current branch source |
|---|---|---|
| `campus_members` UPDATE grant | Broad table-level UPDATE to authenticated | Revokes broad UPDATE; grants only `full_name`, `academic_year`, `updated_at` |
| Own-row UPDATE policy | Explicitly prevents changing `college_id` | Simpler own-row check, with column grant narrowing the writable fields |
| Domain upsert conflict target | Schema-qualified table reference | Unqualified target-table reference |

These are meaningful authorization differences. The current file must not be treated as the exact hosted SQL merely because its filename and effects are similar.

### Disposition

- Historical source recovered: **yes**.
- Historical and current source byte-identical: **no**.
- Candidate hosted version tied to a specific body/hash: **no**.
- Live effect previously observed: the Campus Board domain/member structures and signup behavior exist, but that is effect-level evidence only.
- Safe action: preserve the ledger row; request the original SQL Editor export, deployment artifact, CLI log, or historical backup that binds version `20261115052100` to exact bytes.

## 2. Duplicate Fest activity-limit migration

### Git history recovered

Two nearby commits share the message “Remove fixed limit on fest activities”:

- `dd5e6c0fbd653fccced867e094b7473ab9ce76a0` — changes only `js/admin-fest-activities.js`; removes the UI-side 20-activity count/limit.
- `7b63eccf3066decd833d097f5d7402e1690c81f8` — adds `supabase/migrations/20261021_remove_fest_activity_limit.sql`.

The sole recovered SQL body is:

```sql
alter table public.fests drop constraint if exists fests_activities_array_max_20;
```

The SQL file's Git blob is `2349a357bef582717bef9d1cad046573ad438014`.

### Hosted ledger conflict

The hosted ledger contains both:

- `20261020212123 / remove_fest_activity_limit`
- `20261020212316 / remove_fest_activity_limit`

The source history shows one SQL migration-file addition, not two independently versioned SQL bodies. The UI-only commit is not a second SQL migration.

A previous read-only catalog check found that `public.fests.fests_activities_array_max_20` is absent. This corroborates the intended schema effect but cannot identify which hosted row executed the SQL, prove both rows ran identical bodies, or explain why the duplicate ledger row exists.

### Disposition

- One historical SQL source recovered: **yes**.
- UI-only adjacent commit distinguished from SQL commit: **yes**.
- Exact body attributed to hosted version `20261020212123`: **no**.
- Exact body attributed to hosted version `20261020212316`: **no**.
- Duplicate cause: **unresolved**.
- Safe action: preserve both rows; do not map one source body to both versions without deployment evidence.

## 3. Provenance evidence standard

A Git commit/blob proves what was present in repository history. It does not prove which bytes were executed against Supabase.

For each hosted version, acceptable closure evidence should include one of:

- SQL Editor execution export containing the exact SQL body;
- deployment/CLI artifact containing the exact file and commit SHA;
- immutable CI artifact with a checksum tied to the hosted version;
- historical database/deployment backup that records the applied migration body.

For each recovered body, calculate and record a SHA-256 checksum from the exact bytes. Git blob SHA-1 values above are identifiers, not SHA-256 checksums and not proof of hosted execution.

Then compare complete SQL semantics: DDL, indexes, constraints, policies, grants, triggers, function bodies, ownership, and transaction boundaries. Record one disposition per hosted version: exact source proven, alias/superseded, effect-only match, divergent, or missing source.

## 4. Updated global decision

The latest Phase 11 read-only checkpoint reports:

- Hosted migration ledger: 69 rows.
- Current `main` timestamp-prefixed migration files: 70.
- Exact same-version match: 1 (`20261130213826_phase2_security_audit_and_feature_flags.sql`).
- Hosted rows without same-version current-main files: 68.
- Duplicate hosted name: `remove_fest_activity_limit`, recorded twice.

These counts are version/name inventory facts, not a count of pending migrations. Aliases, superseded definitions, manual applications, and missing historical bodies must remain separately classified.

### Production stop conditions remain

Do not:
- run `supabase db push`, including `--include-all`;
- run `migration repair` or edit hosted migration history;
- replay SQL manually in the production SQL Editor;
- infer applied-body identity from a filename, timestamp, matching object, or current schema effect;
- deploy Phase 3 Edge Functions before their database/session dependencies are safely activated.

The 42-row count in the older 30 November reconciliation report is a previous snapshot and must not be substituted for the refreshed Phase 11 count of 68 hosted rows lacking same-version files.

## 5. Next evidence collection

1. Request the original operator's SQL Editor/deployment exports for `campus_board_email_domains` and both Fest ledger versions.
2. Search any available local migration archives, Supabase CLI debug logs, CI artifacts, and database backups for exact body/checksum evidence.
3. Continue recovery in bounded batches, prioritizing ledger-only rows whose live effects are security-sensitive (admin grants/RLS, event moderation, anonymous chat policies, Campus Board privacy, and inbox rate limits).
4. Keep a version-level provenance matrix; do not collapse two hosted versions into one alias row.
5. Only after provenance is sufficient, construct the disposable-database reconstruction and dependency-ordered activation rehearsal.

**Phase 26 status:** two source investigations consolidated; historical bodies recovered, but exact hosted applied-body attribution remains unresolved. Production activation remains blocked.