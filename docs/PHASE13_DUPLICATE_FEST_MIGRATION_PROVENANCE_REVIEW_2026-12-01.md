# Phase 13 — Duplicate Fest Migration Provenance Review

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`
Scope: compare the duplicate hosted migration ledger entries with the sole current-main source file and inspect the live constraint catalog. Read-only only.

## Finding

The hosted Supabase migration ledger contains two rows with the same migration name:

| Hosted version | Hosted name |
|---|---|
| `20261020212123` | `remove_fest_activity_limit` |
| `20261020212316` | `remove_fest_activity_limit` |

Current `main` contains one corresponding file:

`supabase/migrations/20261021_remove_fest_activity_limit.sql`

Its current Git blob SHA is `2349a357bef582717bef9d1cad046573ad438014`, and its SQL body is:

```sql
alter table public.fests drop constraint if exists fests_activities_array_max_20;
```

A read-only query against `pg_constraint` confirms that the named constraint `fests_activities_array_max_20` is currently absent from `public.fests`.

## What this proves — and what it does not

- **Effect-level match:** the live database has the effect expected from the current migration body: the named constraint is absent.
- **Not a source attribution:** this does not prove which hosted version executed this SQL, whether both rows were created by duplicate pushes, or whether another SQL statement removed the constraint.
- **No exact historical body/hash:** the current repository has one source file, while the hosted ledger has two same-name versions. No deployment artifact or historical SQL export was available to tie either version to the current file's exact body.
- **No repair decision:** do not delete either ledger row, run `migration repair`, replay this migration, or invent a second timestamped file.

## Reconciliation disposition

| Item | Disposition |
|---|---|
| Current source file | Recovered from current Git history |
| Live schema effect | Confirmed |
| Hosted version `20261020212123` body | Unattributed |
| Hosted version `20261020212316` body | Unattributed |
| Duplicate ledger cause | Unresolved |
| Safe action | Preserve both ledger rows; request historical deployment evidence |

## Evidence needed to close this item

Recover the exact SQL body (or immutable deployment artifact) associated with each hosted version, including any CLI/CI deployment logs. Hash each body and compare it with the current file. If both are proven byte-identical, document the duplicate execution history without rewriting the ledger. If they differ, review both bodies and their effects before any forward migration plan.

## Safety

No SQL mutation, migration replay/repair, ledger edit, data change, or production deployment was performed.

**Phase 13 status:** duplicate migration reviewed; live effect confirmed; exact provenance remains unresolved. This is a useful effect-level match, not clearance to modify the hosted migration ledger.
