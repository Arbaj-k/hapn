# Phase 10 — Final Security Audit & Deployment Readiness

Status: Phase 10 is merged in `main` via PR #194; all five CI jobs passed and the Pages deployment completed. Production activation remains blocked pending the explicit gates below.

## Branching and approval boundary

- Branch: phase10-final-security-audit-mainline
- Based on Phase 9 merge commit `b6d9f10e7c3b1debb2a116a0cefe6c06a4e37b43`.
- Dependency order completed in code: Phase 7 PR #186 → Phase 8 PR #189 → Phase 9 PR #193 → Phase 10 PR #194.
- PRs #186, #189 and #193 are merged. Their production migrations and required Edge Function/Cloudflare activations remain separate and pending.
- No production migration, data write, Edge Function deployment, secret change, or Cloudflare Worker deployment was performed by Phase 10. Merging PR #194 triggered the repository's existing GitHub Pages workflow automatically; that Pages deployment completed successfully (run `46499830225`).
- No paid services or resources are introduced.

## Audit scope

1. Browser secret exposure and build-time Supabase configuration.
2. Supabase Edge Function CORS, live-session and AAL2 guards.
3. Cloudflare CSP/security headers and browser feature permissions.
4. PWA cache exclusions for authenticated and private routes.
5. GitHub Pages and Cloudflare Worker deployment gates.
6. Migration timestamp uniqueness/order and existing PostgreSQL/browser regression coverage.
7. Production migration, secrets, backup, monitoring, rollback and live smoke-test readiness.

## Findings fixed in this phase

### P1 — QR camera blocked by security headers

The QR scanner calls navigator.mediaDevices.getUserMedia(), but both the Cloudflare Worker and Netlify Permissions-Policy previously set camera=(). That policy denies camera access even after a user grants browser permission.

**Fix:** allow camera only for the same origin with camera=(self); microphone and geolocation remain denied. Cloudflare and Netlify configs are kept consistent. Regression tests now assert the scanner and header policy agree.

### P1 — manual GitHub Pages dispatch could publish a feature branch

The Pages workflow allowed any workflow_dispatch ref to enter its deploy job because the guard excluded only pull requests. A manually dispatched feature branch could therefore publish a non-main artifact.

**Fix:** the Pages deploy job now requires both a non-PR event and github.ref == 'refs/heads/main'. Feature-branch dispatches may run build checks but cannot deploy.

### P2 — Pages artifact included repository-only source and infrastructure files

The static Pages assembly copied the entire repository tree, including Supabase migrations/functions, test fixtures, audit documents, Worker source, and build/hosting configuration. The repository is public, so this was not evidence of a leaked secret, but it unnecessarily published development and infrastructure files as website paths.

**Fix:** the Pages artifact now excludes environment files, docs, tests, Supabase source, Cloudflare Worker source, and build/hosting configuration while retaining the generated site, public assets, sitemap, and static pages. CI asserts these exclusions.

## Automated audit checks added

- .env and generated js/config.js remain ignored; browser build configuration rejects Supabase secret/service-role keys.
- High-confidence private credential patterns are scanned in browser-delivered JS/HTML/CSS.
- Admin Edge Function source is checked for exact Hapn origins, AAL2 and live-session enforcement.
- Worker deployment remains manual-only and requires the explicit confirm_production_deploy=yes input.
- Pages deployment is restricted to main.
- CSP, security headers, camera policy, PWA private-route exclusions and migration version ordering are checked.
- The Phase 10 audit runs in the multi-college CI workflow on this branch.

## Production readiness gates — must be completed before activation

These are verification tasks, not assumptions. Do not mark them complete based on repository source alone.

### Supabase database

- [ ] From a trusted local checkout linked to the intended project, run supabase migration list and supabase db push --dry-run.
- [ ] Compare the complete pending migration inventory against the reviewed PRs and migration dependencies. The Phase 3–9 migrations must not be pushed until their code is merged and the exact dry-run has been reviewed.
- [ ] Reconcile legacy date-only migration filename collisions before any db push: versions 20261010, 20261020, 20261021, 20261114 and 20261119 each have multiple SQL files sharing the same 8-digit prefix. Do not rename, delete, or mark these as applied until the hosted migration history and actual schema are checked.
- [ ] Confirm no duplicate, missing, out-of-order, destructive, or unexpected migration is proposed. The automated audit checks 14-digit migration versions for uniqueness and tracks the known legacy collisions separately.
- [ ] Confirm a current backup and a tested restore procedure before any schema write.
- [ ] After separately approved activation, run the database RLS/RPC checks with anonymous, student, College Admin, staff, and Super Admin test identities; verify cross-college denial and live-session/AAL2 enforcement.

### Auth, secrets and Edge Functions

- [ ] Confirm production Supabase Auth TOTP enrollment and verification settings; local CI passing is not proof of production configuration.
- [ ] Confirm required Edge Function secret names exist without displaying their values. In particular verify TURNSTILE_SECRET_KEY, ONESIGNAL_REST_API_KEY, and the required Firebase service-account configuration.
- [ ] Historical activation notes recorded a missing Turnstile secret and Cloudflare token access issue; re-check current status rather than assuming either remains missing or has been fixed.
- [ ] Confirm deployed function versions match the reviewed source and required migrations. Do not deploy functions before their database prerequisites.
- [ ] Verify function logs contain no bearer tokens, service-role keys, private keys, invite tokens, QR tokens, or Turnstile values.

### Cloudflare and hosting

- [ ] Confirm the Cloudflare zone hapn.info is active and the intended Worker routes are attached to the reviewed Worker.
- [ ] Confirm the least-privilege Cloudflare token and account ID using secret-presence and API preflight only; never print token values.
- [ ] Verify live headers on both hapn.info and www.hapn.info, including CSP, HSTS, Permissions-Policy camera access and frame/content-type protections.
- [ ] Confirm the Pages production deployment is sourced from main only.
- [ ] Confirm the generated browser config contains only the public anon/publishable key.

### Functional live smoke tests

Use dedicated test accounts and synthetic records. Do not use real student private messages for tests.

- [ ] Student sign-in, college verification, profile, event discovery and registration.
- [ ] College Admin AAL2, college-scoped event management, invitations and Clubs.
- [ ] QR camera scan on a real supported mobile browser; manual fallback; duplicate/expired token rejection.
- [ ] Student cancellation and checked-in registration restrictions.
- [ ] Super Admin MFA, audit log, system health and aggregate analytics.
- [ ] Campus Board, anonymous chat, report/moderation privacy and Inbox/Turnstile.
- [ ] Real push notification receipt on a test device; API success alone is not proof of a phone popup.
- [ ] PWA install, offline public shell, update prompt and confirmation that authenticated pages/API data are never cached.

## Rollback and stop conditions

- Stop if the production project, Cloudflare zone, or deployed branch is not the intended target.
- Stop if migration dry-run differs from the approved inventory, a required secret is missing, or a credential appears in logs.
- Stop if a role can access another college's data, private chat, staff controls, or Super Admin actions outside its allowlist.
- Stop if CSP breaks login/Turnstile, camera policy breaks QR scanning, or the service worker caches private content.
- For failed database changes, do not blindly drop tables or reverse audit history. Preserve evidence and prepare a reviewed forward-fix migration.
- For a failed Edge Function or Worker rollout, restore only a confirmed last-known-good version after explicit approval.
- Production migration, deploy, secret changes, merge and rollback remain separate actions requiring explicit user approval.

## CI validation

Latest CI for the Phase 9 base was green before this audit branch was created. Phase 10 must pass the new final-audit check plus all existing static, PostgreSQL, browser, Edge Function and Auth MFA regression jobs before its PR can be considered review-ready.


## 2026-12-01 merge and activation status

- Phase 10 PR #194 merged as `adba98170af9726d80ef80dbb32e908ae8130f88`.
- Multi-college CI run `46499220169` completed successfully across all five jobs.
- GitHub Pages deployment run `46499830225` completed successfully with the narrowed static artifact.
- Cloudflare Security Worker workflow run `46499830092` passed its source smoke tests; its `deploy` job was **skipped** because no explicit production confirmation was supplied.
- Therefore the QR camera policy is corrected in repository/Pages configuration, but the live Cloudflare Worker has not been changed.
- No production Supabase migration, data write, Edge Function deployment, secret change or Cloudflare Worker deployment was performed.
