# Phase 37 — Live Event Submission Catalog and Privilege Audit (2026-12-02)

## Scope and method

Read-only audit of the connected production Supabase project `xeablvxtlxdwuiiawsgq`, plus GitHub source history. Queries inspected catalog metadata, constraints, indexes, policies, triggers, role grants, and aggregate row counts only. No submission PII or event content was selected.

## Production catalog snapshot

### Current `public.event_submissions`

- RLS is enabled.
- 20 columns: `id` (UUID PK), `title`, `poster_url`, `date`, `time`, `end_date`, `end_time`, `venue`, `organizer`, `category`, `short_description`, `description`, `registration_deadline`, `registration_link`, `submitter_name`, `submitter_email`, `status`, `reviewed_at`, `created_at`, and `college_id`.
- `college_id` references `colleges(id)` with ON DELETE SET NULL.
- Only indexes: primary key and `event_submissions_college_status_created_idx(college_id,status,created_at DESC)`.
- No user-defined triggers on this table in the catalog snapshot.
- Aggregate row count: 2; status counts: 1 pending, 1 approved. No row contents or PII were read.

### Approval linkage

- No `events` column with a submission identifier exists.
- No foreign key connects `events` to `event_submissions`.
- The only FK involving `events` in the inspected catalog is `events.college_id -> colleges.id`.
- No durable submission-to-event mapping table was found in the table inventory.
- Aggregate `events` row count: 28.
- The two submissions therefore have no catalog-enforced one-to-one approval mapping in the current schema. This does not prove whether a human could infer a historical relationship from external logs; no fuzzy matching was attempted.

### Current RLS policies

- Public INSERT is allowed only for pending, unreviewed submissions with a non-null active college.
- College Admin SELECT/UPDATE policies are scoped to `current_college_id()`.
- Super Admin has an ALL policy.
- RLS does not neutralize table-level TRUNCATE privilege.

## High-priority privilege finding

The production table ACL currently grants both `anon` and `authenticated` all seven listed table privileges on `event_submissions`: SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, and TRIGGER. The role grant is not grantable, but the privileges themselves are present.

**TRUNCATE is not row-filtered by RLS.** Therefore the public `anon` role's TRUNCATE grant is a direct least-privilege blocker, independent of the restrictive INSERT RLS policy. This audit did not attempt TRUNCATE or any write. Do not test it destructively.

The repository contains source-only browser-role privilege hardening migrations, including:
- `supabase/migrations/20261130071120_remove_unneeded_anon_table_privileges.sql`
- `supabase/migrations/20261201120000_revoke_browser_truncate_public.sql`
- `supabase/migrations/20261202000200_enforce_anon_least_privilege_defaults.sql`

These files must not be replayed blindly: hosted migration provenance is still unreconciled, and the complete application/Edge Function access paths must be preserved. The live grants need a reviewed, forward-only least-privilege correction after ledger reconciliation, with explicit public INSERT retained and service-role behavior preserved.

## Constraint hygiene

The live table has several overlapping/duplicate checks, including multiple HTTPS registration-link checks, multiple title/name length checks, and both 5,000- and 10,000-character description limits. This is not evidence of data corruption, but it indicates schema drift and makes the effective validation contract harder to reason about.

Do not drop or consolidate constraints until their origins and all existing data have been reconciled. Any cleanup should preserve the strictest intended rule only after verifying the UI/API compatibility and constraint validation state.

## Historical source trace

The earliest recovered public submission implementation is repository-only frontend source:
- `26dd479b82ae066011151f717d5805fa97746e09`: adds `submit-event.html`.
- `ffa3c1cc28579571aa883fc8f6f9f645d0045df3`: adds `js/submit-event.js`; uploads to `event-posters`, then inserts a pending row into `event_submissions`.
- `4e4ca400bea71acb7f3b5b2cc9df1c264ccebeb6`: adds the first admin review client; approval inserts into `events`, then separately updates `event_submissions`.
- Those three commits add frontend files only; none contains the original `CREATE TABLE public.event_submissions`, RLS bootstrap, or initial poster bucket/policy SQL.
- PR #40 later adds a separate email rate-limit migration; it is not the original table bootstrap.
- Later PRs #108/#131/#133 and tracked migrations add moderation role scoping, optional dates/posters, and college scoping. They do not reconstruct the original hosted bootstrap SQL.

Thus the live catalog snapshot is now grounded, but exact original hosted migration bodies and version-to-body attribution remain unresolved.

## Required next actions (not executed)

1. Preserve the current catalog snapshot and export the complete hosted migration ledger; reconcile it against Git and any available deployment artifacts.
2. Recover original `event_submissions` bootstrap SQL from a Supabase backup/schema export, historical SQL Editor export, deployment artifact, or other immutable evidence.
3. Prepare a least-privilege migration that revokes inappropriate browser privileges, explicitly retains public pending INSERT, preserves required authenticated admin paths, and does not grant browser TRUNCATE/TRIGGER/REFERENCES.
4. Add isolated PostgreSQL regression tests proving anon can submit pending rows but cannot SELECT/UPDATE/DELETE/TRUNCATE or change status; authenticated College Admin and Super Admin behavior remains scoped; service_role remains functional.
5. Reconcile duplicate constraints and establish a durable approval ledger/RPC before changing the approval UI.
6. Apply nothing to production until the complete migration sequence is reviewed and explicitly authorized.

## Safety

- Read-only production catalog inspection only.
- No user row contents, submitter names/emails, event titles, or poster URLs were retrieved.
- No SQL writes, DDL, DML, RLS/grant changes, migration ledger repair, migration apply/replay, Auth/Storage/Edge Function changes, secrets, Cloudflare changes, PR merges, or deployments.
- This report is documentation only.
