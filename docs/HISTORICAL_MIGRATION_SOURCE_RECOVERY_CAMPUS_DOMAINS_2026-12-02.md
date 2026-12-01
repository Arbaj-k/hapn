# Historical Migration Source Recovery — Campus Board Email Domains — 2 December 2026

## Evidence recovered

Git history preserves the original SQL file for the Campus Board college-domain allowlist migration:

- Historical source commit: `5c88f77d36b8d7d3ad689b88d0d342c8fae856b8`
- Historical path: `supabase/migrations/20261115000000_campus_board_email_domains.sql`
- Historical blob SHA: `b4e56b132b4cb1f45ea08ac3856460c3a4c731ed`
- Current branch blob SHA: `87fb1558a05b4ad5af1eb1d01aedc736813d21e5`
- Candidate hosted ledger row: `20261115052100 / campus_board_email_domains`

The historical commit is timestamped 2026-11-15 05:12 UTC; the candidate hosted ledger version is 2026-11-15 05:21 UTC. This is useful chronological evidence, but it does **not** prove that the historical blob was the exact SQL submitted to Supabase. No deployment artifact or recorded checksum linking this blob to the hosted ledger row has been recovered.

## Confirmed source drift

The historical blob and current branch file are not identical. The following differences are security-relevant:

1. Historical SQL granted authenticated users broad UPDATE on `campus_members`; current branch revokes that broad grant and grants column-level UPDATE only for `full_name`, `academic_year`, and `updated_at`.
2. Historical UPDATE policy required the row's `college_id` to remain unchanged; current branch policy uses a simpler own-row check, relying on the narrower column grant to prevent browser updates to `college_id`.
3. Historical upsert used a schema-qualified conflict target reference; current branch uses an unqualified target-table reference.

Therefore, the current migration file cannot be used as a byte-identical substitute for the historical source. The historical blob is a recoverable source candidate, not proof of the exact production-applied body.

## Reconciliation status

- Historical SQL source candidate recovered: **yes**.
- Current-vs-historical byte equality: **no**.
- Exact hosted-body provenance established: **no**.
- Production migration ledger/schema changed: **no**.

## Required next evidence

Recover a deployment record, SQL Editor export, CLI debug artifact, or historical database migration artifact that ties the candidate hosted version `20261115052100` to a specific SQL body or checksum. Until then, do not mark, repair, replay, or reapply this migration. Apply the same process to the remaining hosted ledger entries.
