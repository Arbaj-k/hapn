# Phase 39 — Disposable Backup Restore and Rollback Drill

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Scope: isolated PostgreSQL 16 CI service only; synthetic schema and data.

## Objective

Prove a basic recovery path before any production migration activation: create a custom-format logical backup, restore it into a clean database, compare deterministic logical fingerprints, and prove a failed transactional schema/data change leaves no partial state.

## Checks

- Creates synthetic profiles, Campus Members, and audit rows.
- Captures profile, membership, and audit counts plus an ordered profile-content MD5 fingerprint.
- Creates a PostgreSQL custom-format dump and verifies its table-data entry.
- Restores the dump into a separately created empty database.
- Compares source and restored logical fingerprints.
- Injects a deliberate SQL error after transactional DDL and DML, then verifies both changes rolled back.

## CI

Workflow: [Phase 39 Disposable Backup Restore and Rollback Drill](https://github.com/Arbaj-k/hapn/actions/workflows/phase39-backup-restore-drill.yml)

- Earlier attempts: [46703807103](https://github.com/Arbaj-k/hapn/actions/runs/46703807103), [46704077990](https://github.com/Arbaj-k/hapn/actions/runs/46704077990) — failed.
- Final corrected run: [46704232815](https://github.com/Arbaj-k/hapn/actions/runs/46704232815) — **success**. Every job step passed: PostgreSQL container setup, custom-format backup, clean restore, logical fingerprint comparison, injected transactional failure, and rollback assertions.

The final run above is the authoritative CI result.

## Limits and production decision

This validates PostgreSQL logical dump/restore mechanics against a synthetic schema. It is **not** a restore of Hapn's hosted production backup, does not prove storage-object/Auth-secret/Edge-Function recovery, and does not establish RPO/RTO or production-equivalent restore readiness. The source schema intentionally remains small and synthetic.

**Production remains NO-GO.** No hosted database, migration ledger, Auth configuration, Storage bucket, Edge Function, secret, or Cloudflare setting is changed. A verified production backup and isolated production-equivalent restore are still required before activation.
