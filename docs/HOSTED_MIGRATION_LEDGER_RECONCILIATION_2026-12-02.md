# Hosted Migration Ledger vs Repository Inventory — 2 December 2026

## Scope and method

Read-only comparison performed against Supabase project `xeablvxtlxdwuiiawsgq` and GitHub branch `docs/dec1-live-privilege-checkpoint` at the current branch head.

- Supabase migration ledger: **69 rows**.
- Repository `supabase/migrations`: **70 timestamp-prefixed SQL files**.
- Exact version matches: **0**.
- Exact version-and-name matches: **0**.
- Repository timestamped files with no same-version ledger row: **70**.
- Ledger rows with no same-version timestamped file in this branch: **69**.

This is a version namespace/provenance mismatch, not evidence that all 139 records represent 139 distinct unapplied schema changes. Several older repository migrations use date-only filenames or have been renamed/re-timestamped; the hosted ledger records a different historical version sequence. Filename similarity or matching live schema effects cannot establish byte-identical migration provenance.

## Newer repository-only migrations confirmed in this snapshot

The following newer migration files are present in the branch and have no corresponding version row in the hosted ledger:

- `20261201100000_phase_event_submission_rate_limit.sql`
- `20261201110000_phase3_event_submission_review_mfa_guard.sql`
- `20261201120000_revoke_browser_truncate_public.sql`
- `20261201130000_revoke_browser_reference_trigger.sql`
- `20261201140000_revoke_unused_anon_dml.sql`
- `20261201150000_harden_internal_function_execute.sql`
- `20261201160000_chat_community_abuse_and_private_report_guard.sql`
- `20261201170000_phase5_restore_matchmaking_rate_limits.sql`
- `20261201180000_phase4_public_student_profile_ids.sql`
- `20261202000100_unify_chat_auth_identity.sql`
- `20261202000200_enforce_anon_least_privilege_defaults.sql`

Earlier Phase 3–9 and Phase 4/5 migrations are also represented in the branch under versions absent from the hosted ledger. The complete raw inventory should be retained from the GitHub tree and Supabase migration listing as the evidence set for a controlled reconciliation.

## Safety decision

**Do not run `supabase db push --include-all`, `migration repair`, `apply_migration`, manual SQL replay, or any migration-ledger insert/update.** Do not mark files applied based only on matching filenames, approximate names, or current schema effects.

Before any migration activation:

1. Recover exact historical SQL bodies for the 69 hosted ledger versions from authoritative deployment artifacts, SQL Editor exports, CI artifacts, backups, or historical snapshots.
2. Compare each recovered body byte-for-byte (or by a documented canonical hash procedure) against repository candidates; explicitly document missing and divergent bodies.
3. Reconcile renamed/re-timestamped files as a provenance mapping without changing the hosted ledger until the mapping is independently verified.
4. Build an ordered dependency graph from the verified SQL bodies and live schema state.
5. Validate the complete sequence against an isolated staging database with representative production-shaped fixtures and rollback/restore plan.
6. Repeat read-only production preflight immediately before any separately approved production deployment.

## Production impact

No database schema, data, migration ledger, Edge Function, secret, or production setting was changed during this inventory. This document records a read-only comparison only.

## Next safe action

Recover authoritative SQL for the hosted ledger versions and compare hashes. Until that evidence exists, production migration execution remains blocked.
