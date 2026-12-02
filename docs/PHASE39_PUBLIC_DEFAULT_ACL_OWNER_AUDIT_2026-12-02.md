# Phase 39 — Public Schema Default-ACL Owner Audit (2026-12-02)

## Status and scope

Read-only production catalog audit plus remediation design. This document does not apply SQL, change grants, alter default privileges, repair migration history, or deploy anything.

## Evidence collected

Project: `xeablvxtlxdwuiiawsgq`

### 1. Existing event_submissions ACL

A read-only `information_schema.role_table_grants` query returned the following direct table privileges:

- `anon`: SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
- `authenticated`: SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
- `service_role`: SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER

The intended public workflow needs anonymous INSERT only, constrained by RLS to pending, unreviewed submissions associated with an active college. The service role's broader access is retained for server-side operations. Authenticated admin review must be mapped explicitly to the actual RLS policies and least-privilege table ACLs.

### 2. Public-schema default ACLs

A read-only query against `pg_default_acl` and `aclexplode` found default ACL entries for **both** object-creating roles:

- `postgres`
- `supabase_admin`

For each owner, the catalog reports defaults on public-schema tables (`r`) granting the browser roles broad privileges including SELECT, INSERT, UPDATE, DELETE, MAINTAIN, REFERENCES, TRIGGER, and TRUNCATE. It also reports sequence defaults (`S`) for SELECT, UPDATE, USAGE and function defaults (`f`) for EXECUTE to anon/authenticated/service_role.

The results establish that a migration changing only `ALTER DEFAULT PRIVILEGES FOR ROLE postgres` does not cover objects created by `supabase_admin`.

### 3. Source migration coverage

Reviewed current-main source:

- `20261201120000_revoke_browser_truncate_public.sql` revokes TRUNCATE from PUBLIC/anon/authenticated on existing public tables and changes postgres-owned table defaults.
- `20261201140000_revoke_unused_anon_dml.sql` revokes selected anon DML, preserving supported public read/insert paths.
- `20261202000200_enforce_anon_least_privilege_defaults.sql` revokes all anon table privileges on a selected table list, restores selected anon SELECT and event-submission INSERT, and changes postgres-owned anon defaults for tables, sequences, and functions.

The third migration explicitly states it does not alter `supabase_admin` defaults because the migration owner cannot assume membership in that role. It also does not remove broad authenticated defaults. Therefore it is not a complete owner-independent browser-default policy.

The earlier historical source filename `20261130071120_remove_unneeded_anon_table_privileges.sql` was not found on current main during this review; no SQL body or hosted equivalence is inferred.

## Security implications

1. Existing browser-role grants on `event_submissions` remain excessive in production. RLS does not protect against table-level TRUNCATE.
2. Future tables created by `supabase_admin` may inherit broad browser ACLs unless the creating workflow explicitly applies safe grants.
3. Future tables created by `postgres` still have broad authenticated defaults in the observed catalog, even though the current anon-default migration attempts to narrow anon.
4. Function EXECUTE defaults need separate review: a function default grant is not proof that a particular function is safe or callable, but broad defaults can expose newly created public functions unless explicit revokes/grants are applied.
5. Sequence defaults also need review against actual identity/sequence usage; do not indiscriminately revoke privileges required for legitimate inserts.

## Required next work — no production execution

1. Inventory every public table's owner, RLS state, direct ACL, policies, and actual application use. Do not infer that every authenticated table requires CRUD.
2. Inventory all public functions' owner, SECURITY DEFINER/INVOKER status, search_path, EXECUTE ACL, and call sites. Treat PUBLIC EXECUTE separately from role-specific grants.
3. Inventory public sequences and identify which insert flows need USAGE/SELECT/UPDATE.
4. Determine supported, permission-safe ways to enforce least-privilege defaults for both object-creating roles. Do not attempt to alter `supabase_admin` defaults through a role the migration runner does not own or belong to; do not add role membership as a shortcut.
5. Design explicit per-table grants for public guest reads, public event submission, authenticated student operations, College Admin moderation, Super Admin operations, and service-role jobs.
6. Add disposable PostgreSQL tests for objects created as each owner role, verifying both existing-object remediation and future-object defaults. Tests must assert the public event form still inserts pending submissions and that legitimate admin/server flows remain functional.
7. Reconcile the full hosted migration ledger and exact SQL provenance before proposing any production migration. Apply only after a separately reviewed change and explicit user approval.

## Stop conditions

- Do not run `db push`, `--include-all`, migration repair, SQL replay, manual ledger edits, production grants/RLS changes, or role-membership changes as part of this audit.
- Do not assume the production catalog can be safely changed by a migration that executes as a different owner.
- Do not mark Phase 38 complete until its full required CI jobs finish.
