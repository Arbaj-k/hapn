# Phase 6 Production Activation Runbook

Status: prepared for review only. **No production action has been performed.**

## Scope

This runbook activates the Phase 6 Super Admin Control Centre changes only. It does not authorize or perform production changes. Explicit user approval is required before applying migrations, deploying the updated `super-admin-api` Edge Function, or changing any live setting.

Phase 6 does not require a Cloudflare Worker deployment. The maintenance-mode setting is configuration only and does not block public traffic or change Cloudflare routing.

## Preconditions

1. Confirm the intended Supabase project is the Hapn production project and its status is healthy.
2. Run a read-only migration inventory and compare it with the repository migration directory. Never infer applied migrations from local files.
3. Review the exact pending migration list and apply migrations strictly in timestamp order. Phase 6 migration `20261130240000_phase6_super_admin_controls.sql` depends on the earlier admin audit foundation, live-session guards, and existing platform tables.
4. Confirm a tested backup/restore point and an owner-approved maintenance window.
5. Confirm the updated `super-admin-api` source has passed Edge Function typecheck and all required CI jobs are green.
6. Confirm the production Edge Function secrets are present without printing or exposing secret values.
7. Confirm a Super Admin account can complete TOTP MFA and has a current AAL2 session.

## Activation sequence (approval required for every production change)

1. Apply only the reviewed pending database migrations in timestamp order, including Phase 6 migration `20261130240000_phase6_super_admin_controls.sql`.
2. Verify the database functions `require_live_super_admin_aal2`, `get_platform_maintenance_mode`, and `set_platform_maintenance_mode` exist and are executable only by the intended authenticated role.
3. Verify `admin_audit_log` reads require active Super Admin + AAL2 + live session, and anonymous/AAL1/revoked-session access is denied.
4. Deploy the updated `super-admin-api` Edge Function only after the database migration succeeds.
5. Verify API health check returns API/database/session healthy and independently reports college, profile, event, and audit-storage probes for a current AAL2 Super Admin. Treat any unavailable dependency as degraded; do not assume an API response alone means every table is healthy.
6. Verify a controlled event update, invitation create/revoke/accept, admin reassignment, and admin status change create actor-attributed audit entries. Do not use real invitee addresses in test data.
7. Verify maintenance mode reads as disabled by default. If explicitly testing the setting, enable and disable it using the guarded RPC, then verify both audit entries. Public traffic must remain unchanged.
8. Verify a non-Super Admin, inactive Super Admin, AAL1 session, and revoked session cannot read audit history or modify feature flags/maintenance mode. Confirm 7-day and 30-day analytics are aggregate counts only and that missing counts render as unavailable.
9. Confirm the public Hapn homepage, Events, Anonchat, Campus Board, College Admin and student flows remain operational.

## Rollback and recovery

- If the updated Edge Function fails verification, restore the previously approved Edge Function version; do not change unrelated functions.
- If the maintenance setting was enabled during testing, disable it through `set_platform_maintenance_mode(false)` using a valid AAL2/live Super Admin session.
- Do not automatically drop `platform_settings`, audit triggers, or audit records as a rollback. Audit history is append-only and should be retained. Prefer a reviewed forward-fix migration.
- If audit writes fail after an admin action, the UI warns that the action completed and must not be repeated blindly. Inspect the target state and audit table before retrying.
- Stop activation if any unrelated production errors, RLS regressions, or unexpected data changes appear.

## Explicit non-goals

- No Cloudflare Worker/route/rules changes.
- No public maintenance gate or traffic blocking.
- No failed-login counters until a supported Auth log ingestion source is selected and privacy/retention are approved.
- No destructive production data cleanup.
