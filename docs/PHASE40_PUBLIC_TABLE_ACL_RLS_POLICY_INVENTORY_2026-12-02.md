# Phase 40 — Public Table ACL and RLS Policy Inventory (2026-12-02)

## Scope

Read-only inventory of the live `public` schema. This is not a grant change or a migration proposal. No row contents or personal data were queried.

Project: `xeablvxtlxdwuiiawsgq`

## Catalog results

### Table baseline

- 31 ordinary/partitioned public tables were returned.
- All 31 have RLS enabled.
- None has FORCE ROW LEVEL SECURITY enabled.
- All 31 are owned by `postgres`.
- RLS being enabled is positive, but does not make broad table ACLs harmless: PostgreSQL table privileges such as TRUNCATE, REFERENCES, TRIGGER and MAINTAIN are not row-filtered by RLS.

### Authenticated role

24 of the 31 tables have broad authenticated table privileges in the live catalog, including combinations of SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER and PostgreSQL 17 MAINTAIN.

The 7 tables with visibly narrower authenticated ACLs are:

- `admin_audit_log` — SELECT
- `admins` — SELECT
- `campus_push_deliveries` — no authenticated table ACL
- `chat_match_rate_limits` — no authenticated table ACL
- `college_feature_flags` — no authenticated table ACL
- `fcm_device_tokens` — no authenticated table ACL
- `hapn_inbox` — SELECT

This is an ACL inventory, not a statement that all broad DML operations currently succeed. RLS policies still constrain row-level SELECT/INSERT/UPDATE/DELETE. The table-level TRUNCATE/REFERENCES/TRIGGER/MAINTAIN grants require separate treatment and are not made safe by those row policies.

### Anonymous role

Six tables have broad anon ACLs in the live catalog:

- `chat_rooms`
- `college_email_domains`
- `colleges`
- `event_archive`
- `event_submissions`
- `fests`

The observed policy model for these tables is substantially narrower than those grants:

- `chat_rooms`: visitor SELECT only for open rooms.
- `college_email_domains`: SELECT only for active domains; management policy is authenticated Super Admin.
- `colleges`: SELECT only for active colleges; management policy is authenticated Super Admin.
- `event_archive`: Super Admin management policy; no anon row policy was returned.
- `event_submissions`: INSERT only for pending, unreviewed submissions linked to an active college; authenticated College Admin SELECT/UPDATE own-college and Super Admin review policies.
- `fests`: SELECT only for published fests; authenticated College Admin and Super Admin management policies.

The public event form must retain its anon INSERT capability, but the extra anon table privileges are unnecessary for that flow. A missing RLS policy may still deny a DML operation, but it does not neutralize TRUNCATE or other non-row-level privileges.

### Other policy/ACL mismatch to verify

`college_feature_flags` has RLS policies for public SELECT of enabled flags and authenticated Super Admin management, but the live table ACL query returned only service_role privileges. Confirm whether browser clients are intended to read this table. Do not add grants until the intended product access is confirmed.

### Policy scope highlights

- Campus Board policies consistently use authenticated role checks plus member identity/college predicates for posts, connection requests, notifications, saves and reports.
- Anonymous chat policies are attached to the authenticated database role and inspect the JWT anonymous-session claim; this is intentional Supabase anonymous Auth behavior, not the SQL `anon` role.
- Event submission policies separate public pending INSERT from own-college admin review and Super Admin review.
- Event and Fest policies separate public published reads from College Admin and Super Admin management.
- `admin_invitations` and `profiles` have Super Admin policies; `profiles` also has self-read.
- `admin_audit_log` has Super Admin read policy only; writes are service-role only by ACL.

## Findings and recommended order

1. Treat the 6 anon over-granted tables as the first focused ACL remediation set. Preserve only the public reads that are explicitly required, and preserve anon INSERT on `event_submissions`.
2. Review the 24 authenticated broad-ACL tables against real client query call sites. Replace broad table privileges with the minimum operation each workflow needs, not a blanket grant model.
3. Revoke browser TRUNCATE, REFERENCES, TRIGGER and MAINTAIN across existing public tables and safe future-object defaults, while preserving service-role operational needs.
4. Explicitly review DELETE and UPDATE privileges per table. Some tables have no matching authenticated policy; others intentionally allow owner/admin deletion or update.
5. Resolve the `college_feature_flags` ACL/policy mismatch with product-owner intent before changing it.
6. Test the actual role/claim and RLS matrix in disposable PostgreSQL/Supabase fixtures, including anon visitor, anonymous Auth session, verified student, College Admin in own/other college, Super Admin, and service_role.
7. Reconcile hosted migration history and exact SQL provenance before any production change. The catalog snapshot is not proof that a particular source migration was applied.

## Safety boundaries

- No production grants, policies, default ACLs, table owners, role memberships, data, migration ledger, Auth, Storage, Edge Functions or Cloudflare configuration were changed.
- Do not use `db push`, `--include-all`, migration repair, SQL replay, or manual ledger edits to bypass provenance gaps.
- This inventory does not authorize production remediation. Require a separately reviewed migration and explicit user approval.
