# Phase 10 — Live Production Security Audit Checkpoint

Date: 2026-12-02
Project: Hapn.info
Supabase project: `xeablvxtlxdwuiiawsgq`
Repository: `Arbaj-k/hapn`
Phase 10 source PR #194 merged as `adba98170af9726d80ef80dbb32e908ae8130f88`.

## Executive result

Phase 10 repository security audit is merged. The production audit is **not a clean pass**. The live database still has material least-privilege gaps, later Phase 3–9 migrations are absent, deployed privileged Edge Functions are behind the reviewed source guards, and production activation remains blocked.

No production schema/data, migration ledger, Edge Function, secret, Cloudflare Worker, DNS, or Auth configuration was changed during this audit.

## Verified CI and hosting

- Multi-college CI run `46499220169`: all five jobs passed (smoke, Supabase Auth MFA runtime, PostgreSQL MFA runtime, Edge Function typecheck, Chromium browser runtime).
- GitHub Pages deployment `46499830225`: build and deploy jobs succeeded from `main`, commit `adba98170af9726d80ef80dbb32e908ae8130f88`.
- Cloudflare security Worker workflow `46499830092`: source smoke-test job succeeded; production deploy job was **skipped** because the workflow requires explicit `confirm_production_deploy=yes`.
- CI and Pages success do not prove live database migration, live Auth settings, Edge Function activation, or live Worker configuration.

## Supabase live findings

### Migration drift

- Hosted migration ledger contains 69 rows.
- Latest hosted migration is `20261130213826`.
- Hosted ledger contains none of the Phase 3–9 migration versions discussed in the preceding readiness checkpoints.
- Phase 3 verification tables/RPCs, Phase 4 student identity additions, Phase 7 staff/club objects, Phase 8 `event_registrations`, and Phase 9 attendance objects/helpers remain absent.
- The historical filename/version/provenance mismatch remains unresolved. Do not use `--include-all`, migration repair, manual ledger edits, or selective forward replay.

### Browser table privileges and default ACLs

A read-only privilege catalog query found:
- 43 table-level grants to `anon` on public tables, including broad legacy DML-style grants on `event_submissions`, `fests`, `chat_rooms`, `colleges`, `event_archive`, and `college_email_domains`.
- `anon` still has TRUNCATE on six public tables: `event_submissions`, `fests`, `chat_rooms`, `colleges`, `event_archive`, `college_email_domains`.
- `authenticated` still has TRUNCATE on 23 public tables, including `profiles`, `colleges`, Campus Board, chat, and admin-invitation tables.
- Broad default ACLs still exist for both `postgres` and `supabase_admin` owners: default public table ACLs include browser DML/TRUNCATE; function ACLs include browser EXECUTE; sequence ACLs include browser use.
- The source migrations `20261201120000_revoke_browser_truncate_public.sql` and `20261202000200_enforce_anon_least_privilege_defaults.sql` are present in the repository but are not in the hosted ledger.
- The latter migration explicitly does not alter `supabase_admin` default ACLs because the migration role is not a member of that role. This requires a separately reviewed owner/privilege strategy; do not assume the postgres-only migration closes every future-object default.

### RLS and function lint

- 31 public tables have RLS enabled.
- Three RLS-enabled tables have no policies and also no `anon`/`authenticated` table grants: `chat_match_rate_limits`, `campus_push_deliveries`, `fcm_device_tokens`. This appears intentional service-mediated isolation, not a reason to add browser policies.
- Supabase security advisor reports four anon-callable SECURITY DEFINER RPCs: public Campus Board college preview, public Campus Board post preview, Share & Care home preview, and public Hapn Inbox submission. These are intentional public entry points in current design, but require continued input/rate-limit and output-scope review; blanket revoke would break guest functionality.
- Advisor reports 15 authenticated-callable SECURITY DEFINER RPCs. Most are application RPCs and should be reviewed against explicit caller/role checks; do not blanket revoke EXECUTE without dependency analysis.
- Supabase Auth advisor reports leaked-password protection is disabled. This is an Auth configuration item, not something fixed by SQL migration.
- Health advisor returned no issues in the queried check set. This does not cancel the security findings above.

## Deployed Edge Function drift

Live function inventory shows active deployed versions with JWT verification enabled, but the retrieved deployed source for these functions does not contain the newer AAL2 or live-session guard:
- `fcm-notifications`: version 3
- `send-event-push`: version 11
- `send-campus-post-push`: active deployed source also lacks AAL2/live-session enforcement
- `super-admin-api`: version 5; retrieved source checks a valid user and Super Admin profile for protected actions, but no AAL2/live-session enforcement was found. Its admin invitation activation action is also present.

The repository contains later hardened source for push functions and Phase 6 privileged RPC guards, but the required database helpers and migrations are absent in production. Do not deploy the hardened functions until their database dependencies are safely active and the migration ledger is reconciled.

Secret values were not read or displayed. Secret presence and sender/delivery behavior remain unverified. No push was sent.

## Cloudflare live findings

- Zone `hapn.info` is active and not paused.
- SSL mode is `Full`; certificate status is active.
- Current Worker routes are:
  - `hapn.info/*` → `college-event-site`
  - `www.hapn.info/*` → `college-event-site`
- The separate `hapn-event-preview` Worker exists but is not the Worker attached to those two routes.
- Retrieved `college-event-site` uploaded bundle contains the compiled security-header/social-preview implementation (including nonce CSP and same-origin camera policy). Its Cloudflare script name is inconsistent with the repository's documented production Worker naming, so retain this as a deployment/configuration ambiguity, not proof of an outage.
- The Worker deploy workflow is manual-only and requires explicit production confirmation; the latest workflow run's deploy job was skipped. Therefore the current repository Worker source has not been proven deployed to Cloudflare.
- No route, Worker version, SSL setting, or DNS record was changed.

## Priority remediation order

1. Reconcile the entire hosted migration history and provenance; create a reviewed, exact migration plan before any production DDL.
2. Activate the reviewed least-privilege migrations in dependency order, including TRUNCATE revocation and anon table grants. Separately solve `supabase_admin` default ACL ownership rather than assuming postgres default ACL changes are sufficient.
3. Enable leaked-password protection through the supported Supabase Auth configuration after checking current sign-in compatibility.
4. Reconcile deployed Edge Function versions with reviewed AAL2/live-session source, only after required helper migrations are active.
5. Confirm secret presence by names only, then run controlled push delivery with a dedicated test device; API submission is not proof of a phone popup.
6. Confirm Cloudflare route-to-Worker intent and compare the live Worker version/source with `cloudflare/production-headers-worker.js`. Deploy only through the explicit production gate after approval.
7. Run dedicated student, College Admin, staff and Super Admin live smoke tests after safe activation, including cross-college denial, revoked-session denial, QR expiry/duplicate rejection, and private-cache checks.

## Stop conditions

Stop all production writes if the migration dry-run differs from the reviewed inventory, any historical migration cannot be attributed, a required database helper is missing, a deployed function depends on an unapplied migration, or an unexpected role can mutate another college's/private data.

**Final status:** Phase 10 repository implementation and CI are complete. Production security remediation and live end-to-end verification are pending. This checkpoint is not a production security certification.
