# Phase 18 — Live Trigger, RLS, Audit & Storage Compatibility Review

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Executive result

Read-only inspection of the live production catalog was completed for `profiles`, Campus Board membership tables, college email domains, admin invitations, audit logging, and Storage policies.

**No production objects or data were changed.** This phase identifies compatibility gaps that must be resolved before Phase 4 activation.

## Live findings

### 1. Profile RLS is not yet the Phase 4 policy set

Live `profiles` has RLS enabled. Current policies are:
- SELECT: own profile or Super Admin.
- ALL: Super Admin only.

The Phase 4 student self-update policy is absent from production. This matches the earlier finding that Phase 4 migrations are not activated. Do not test the new profile editor against the assumption that this policy exists in production.

### 2. Campus membership still has legacy direct-update policy

Live `campus_members` has:
- own-row SELECT for authenticated real campus users (and Super Admin);
- legacy own-row UPDATE policy for authenticated real campus users.

The Phase 4 migration intends to revoke browser INSERT/UPDATE/DELETE privileges and route permitted edits through `update_campus_member_profile` / `ensure_campus_member`. Until that migration is safely activated, the legacy direct-update surface remains present. RLS and SQL grants are separate controls; both must be checked after migration.

### 3. Existing profile audit trigger compatibility

Live `profiles_security_audit` fires AFTER INSERT, UPDATE and DELETE and calls SECURITY DEFINER `capture_admin_security_audit()`. The function has an empty search_path and no direct EXECUTE grant to anon/authenticated. It records only role, college_id and is_active for profile changes; ordinary profile edits are intentionally not logged.

The audit function inserts into `admin_audit_log`. Production audit table:
- RLS enabled;
- authenticated INSERT denied;
- authenticated SELECT policy limited to real Super Admin;
- `actor_user_id` nullable.

**Backfill consideration:** Phase 4 backfills student profiles with INSERTs. Each inserted profile will invoke the live audit trigger. Because backfill is run as a database migration role without a user JWT, `auth.uid()` may be NULL; the live audit schema permits that. The resulting audit entries will therefore not identify a human actor. This is expected for a migration-driven backfill, but should be called out in the deployment record and verified on a staging clone before production execution.

### 4. Storage avatar dependency is not configured

Live Storage catalog contains no bucket whose name matches `avatar` or `profile`. Existing Storage policies are for Campus Board images and event posters only; no student-avatar object policy was found.

Phase 4 adds `profiles.avatar_path` validation but does not itself create an avatar bucket or its policies. The student avatar upload feature therefore cannot be considered production-ready. A separate, narrowly scoped Storage migration is required before enabling avatar uploads. It must enforce per-user object paths and approved image types/size, and decide whether avatar objects are public or delivered through signed URLs. Do not broaden the existing public Campus Board image policy to cover avatars.

### 5. Live security-definer functions

The inspected live functions use `search_path = ''`:
- `capture_admin_security_audit()`: SECURITY DEFINER; direct EXECUTE denied to anon/authenticated.
- `handle_campus_member_signup()`: SECURITY DEFINER; direct EXECUTE denied to anon/authenticated.
- `ensure_campus_member()`: SECURITY DEFINER; authenticated EXECUTE allowed, anon denied.
- `update_campus_member_profile(text,text,text)`: SECURITY DEFINER; authenticated EXECUTE allowed, anon denied.

The two exposed Campus Board RPCs were not changed. Their source bodies and caller checks remain part of the wider Campus Board security audit.

### 6. Table grants and RLS must be reconciled together

The live catalog reports broad authenticated table privileges on several legacy tables, including UPDATE/INSERT/DELETE/TRUNCATE grants, while RLS policies restrict row operations. The Phase 4 migration narrows direct write privileges on `campus_members`, but this is not yet reflected in production. Do not infer that a missing RLS policy alone removes the SQL privilege, or that RLS protects TRUNCATE.

## Activation blockers

1. Resolve migration-history provenance before applying any Phase 4 migration.
2. Confirm the exact post-migration grants and RLS policies on a disposable staging clone.
3. Verify the audit trigger's NULL-actor behavior and audit row count for the 10-row student backfill preview.
4. Add and validate a dedicated student-avatar Storage bucket/policy migration before enabling avatar upload.
5. Test profile self-update, college switch, verification reset, campus membership synchronization, and admin audit behavior under real authenticated roles.
6. Re-run catalog inspection after staging migration and compare exact policies, grants, triggers, and function ACLs.

## Production disposition

This phase used read-only catalog queries only. No SQL DDL/DML, migration ledger changes, Storage bucket changes, Auth changes, Edge Function deployment, secrets changes, or production deployment occurred.

**Phase 18 live compatibility review completed. Production activation remains blocked.**
