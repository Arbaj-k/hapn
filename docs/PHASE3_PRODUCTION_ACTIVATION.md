# Phase 3 production activation runbook

This document is a controlled activation checklist for the Phase 3 security work.
It does not authorize production changes by itself. Obtain explicit approval before
applying database migrations, changing hosted secrets, deploying Edge Functions, or
deploying the Cloudflare Worker.

## Current safety boundary

- Pull-request CI and isolated local/PostgreSQL fixtures are safe to run.
- Do not apply migrations to the hosted Supabase project until the complete migration
  list has been reviewed against `supabase migration list`.
- Do not deploy Supabase Edge Functions until the required secrets are present.
- Do not deploy the Cloudflare Worker from an ordinary push or merge. Use the
  manually dispatched workflow and its explicit production confirmation only after
  approval.
- Never put secret values in Git, pull-request comments, logs, HTML, or client JS.
- This runbook uses existing free-tier capabilities; do not create paid resources.

## Stage 0 — verify the release candidate

1. Confirm the reviewed Phase 3 pull requests are merged into `main`:
   - Admin MFA and live-session enforcement.
   - College Admin event-push scope and Super Admin-only global push audience.
   - College-scoped Campus Board report routing.
   - Public inbox Turnstile server-side verification.
   - Chat moderation privacy and audit protections.
   - Manual-only Cloudflare Worker deployment guard.
2. Confirm the latest `main` commit has all required CI checks green.
3. Confirm the chat moderation migration timestamp is ordered between the campus
   report-routing migration and inbox Turnstile migration:
   - `20261130160000_route_campus_reports_to_post_college.sql`
   - `20261130170000_restore_chat_moderation_security.sql`
   - `20261130180000_inbox_turnstile_server_verification.sql`
4. If any migration is absent, duplicated, or already recorded differently in the
   hosted migration history, stop and reconcile before proceeding.

## Stage 1 — Supabase preflight (read-only)

Run from a trusted local checkout using the intended Supabase project link:

```sh
supabase migration list
supabase db push --dry-run
```

Review the output before any write. Confirm:

- The linked project is Hapn's intended production project.
- The latest recorded production migration matches the expected history.
- Pending migrations are only the reviewed Phase 3 migrations and any separately
  approved prerequisites.
- No destructive, duplicate, out-of-order, or unrelated migration is proposed.
- The migration list includes the chat moderation migration only after its PR is
  merged.

If the dry run differs from the approved migration inventory, stop. Do not use
`--include-all` or manually edit migration history to force a match.

## Stage 2 — configure the Turnstile secret

The public Turnstile site key is already used by the public form. The private
Siteverify secret must be configured only as a Supabase Edge Function secret.

1. Open the Hapn production project in the Supabase Dashboard.
2. Go to Edge Functions / Secrets.
3. Add `TURNSTILE_SECRET_KEY` using the secret from the existing Cloudflare
   Turnstile widget named **Hapn Public Contact Form**.
4. Do not paste the secret into this repository, this runbook, a chat message, or
   browser-visible configuration.
5. Verify only that the secret name is present; never print or echo its value.

If the secret is unavailable, stop here. Do not deploy `submit-hapn-inbox`.

## Stage 3 — apply reviewed database migrations

Only after explicit production approval:

1. Capture the current migration list and database backup/restore readiness.
2. Re-run `supabase db push --dry-run` and inspect every proposed migration.
3. With approval, apply the pending migrations using the project's normal migration
   process (`supabase db push`).
4. Immediately run `supabase migration list` again and confirm all expected
   versions are recorded.
5. Run the read-only post-deployment checks below before deploying application
   functions.

Never run a SQL migration manually in the SQL editor if it is already tracked by the
Supabase migration system.

## Stage 4 — deploy protected Edge Functions

After database migrations are confirmed and required secrets are configured, deploy
only the reviewed functions:

```sh
supabase functions deploy super-admin-api
supabase functions deploy send-event-push
supabase functions deploy fcm-notifications
supabase functions deploy submit-hapn-inbox
```

Do not deploy other functions as part of this phase unless separately reviewed.
Check the deployed function versions and logs for startup/configuration errors.
Never log bearer tokens, service-role keys, FCM credentials, or Turnstile secrets.

## Stage 5 — Cloudflare Worker deployment

The Cloudflare Worker workflow must be on the reviewed manual-approval version.

1. Confirm the GitHub Actions repository secrets exist:
   - `CLOUDFLARE_API_TOKEN`
   - `CLOUDFLARE_ACCOUNT_ID`
2. The token must be scoped to the account containing `hapn.info`, with the minimum
   permissions needed to read the zone and deploy the Worker script.
3. First run the Worker smoke tests through normal CI.
4. Only after explicit production approval, open **Actions → Deploy Cloudflare
   Security Worker → Run workflow** and select
   `confirm_production_deploy=yes`.
5. Confirm the deployment job's zone/account preflight succeeds and the final
   production header checks pass for both `hapn.info` and `www.hapn.info`.

Do not paste the API token into workflow inputs or repository files. If the zone
preflight fails, stop and correct the token scope/account configuration; do not
weaken the validation.

## Stage 6 — live verification checklist

Use dedicated test accounts and test records. Do not use real student messages or
personal data for test submissions.

### Admin authentication and session revocation

- [ ] Super Admin login requires authenticator MFA and reaches AAL2.
- [ ] College Admin cannot access Super Admin-only API actions.
- [ ] Deactivated College Admin cannot perform protected actions.
- [ ] Revoked/deleted admin session is rejected by protected Edge Functions.
- [ ] A stale JWT with a revoked session cannot perform sensitive database writes.

### College-scoped push notifications

- [ ] College Admin can send an event notification only for their own college.
- [ ] College Admin cannot target the global `all` audience.
- [ ] Super Admin can use the intended global audience.
- [ ] Verify delivery on a real test device; API success alone is not proof of a
  phone notification pop-up.

### Campus Board and moderation inbox

- [ ] Campus Board reports route to the reported post's college.
- [ ] Reporter identity is preserved for authorized moderators.
- [ ] Cross-college reports are accepted only where the post is globally visible.
- [ ] College Admin sees only their college's moderation inbox items.
- [ ] Super Admin can see the global moderation inbox.
- [ ] Raw private-chat history and raw report tables are not exposed to moderators.
- [ ] Private conversation and message reads remain participant-only.
- [ ] Chat moderation actions create append-only audit entries.

### Public Send a Message form

- [ ] Valid Turnstile token is accepted.
- [ ] Missing, invalid, expired, replayed, or wrong-hostname token is rejected.
- [ ] Oversized request bodies are rejected, including chunked bodies without
  `Content-Length`.
- [ ] Anonymous and authenticated rate limits still apply.
- [ ] Inbox items are routed to the correct college.
- [ ] No direct anon/authenticated execution of the protected inbox RPC is possible.

### Cloudflare security headers

- [ ] `Strict-Transport-Security`
- [ ] `X-Content-Type-Options: nosniff`
- [ ] `X-Frame-Options: DENY`
- [ ] `Referrer-Policy: strict-origin-when-cross-origin`
- [ ] Content Security Policy permits the Turnstile widget and blocks unapproved
  sources.

## Stop / rollback conditions

Stop the rollout if any of these occur:

- The linked Supabase project or Cloudflare zone is not the expected production
  account.
- Migration dry-run output contains unexpected changes.
- Any required secret is missing or appears in logs.
- Admin access is broader than the approved role/college scope.
- Private chat history becomes visible outside conversation participants.
- Inbox reports route to the wrong college or reveal reporter details to an
  unauthorized admin.
- Turnstile validation fails open.
- Production security headers are missing or break the form.

For a failed database migration, do not blindly reverse schema changes. Preserve the
error output without secrets, assess whether the migration transaction rolled back,
and prepare a forward-only corrective migration for review. For a failed Edge
Function or Worker rollout, restore the last known-good deployed version only after
confirming the rollback target and receiving explicit approval.

## Current production checkpoint — 1 December 2026

The following items were checked read-only against the linked production project:

- The Phase 3 database functions `require_admin_aal2_for_sensitive_writes`,
  `require_live_admin_session_for_sensitive_writes`, and
  `is_live_auth_session` are not present yet. No Phase 3 migration has been
  applied.
- Production currently has four active admin profiles (three College Admins and
  one Super Admin). A read-only aggregate of `auth.mfa_factors` found zero
  verified factors for all four accounts. **Do not apply the AAL2 write guards
  until each of the four admins has enrolled and tested an authenticator factor.**
- The existing enrollment/challenge UI is `/admin/mfa.html`. Each admin must
  sign in with their own account, complete authenticator enrollment, sign out and
  back in, and confirm the session reaches AAL2. Verify all four accounts again
  before migration activation. Do not ask an admin to share their six-digit code
  or recovery secret.
- The `submit-hapn-inbox` Edge Function is not among the six currently deployed
  production functions. Its required Turnstile secret must be confirmed present
  by name in Supabase Edge Function secrets before deployment; do not display or
  copy its value into logs or chat. The secret's presence has not been verified
  in this read-only checkpoint.
- Cloudflare zone `hapn.info` is active, and both apex and `www` routes point
  to `college-event-site`. The deployed Worker source contains the public-event
  social-preview handler, public-only event filter, private cache policy, and
  current security headers. The Worker deployment workflow's smoke-test job
  passes; push/merge events intentionally skip the production deploy job. A
  separate manual workflow dispatch with `confirm_production_deploy=yes` is
  still the approved deployment mechanism. Direct live crawler HTTP verification
  was not completed from this inspection environment.
- The latest Pages workflow completed successfully. This does not activate any
  pending Supabase schema or Edge Function.

Before any Phase 3 activation, reconcile the current 68-row hosted migration
ledger against the 83 local SQL files using the production reconciliation report
and the read-only preflight at
`supabase/preflight/phase2-4-production-readiness.sql`. The preflight is not a
migration dry-run and does not authorize production writes.

## Current remaining blockers

- All four active admins must enroll and verify MFA before Phase 3 AAL2 triggers.
- Migration filename/history reconciliation and a trusted local
  `supabase db push --dry-run` remain pending.
- Verify backup/restore readiness and the required Turnstile secret before
  deploying the inbox Edge Function.
- Real-device push pop-up delivery requires a live device test; CI cannot establish
  that end-to-end behavior.
