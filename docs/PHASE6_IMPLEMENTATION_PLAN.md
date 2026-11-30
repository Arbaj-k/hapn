# Phase 6 — Super Admin Control Centre

Status: implementation and required CI complete; awaiting review/approval in draft PR #165. Production activation is not performed.

Implementation includes Audit History, Security Centre, System Health, guarded maintenance-mode configuration, actor-attributed Super Admin API audit writes, event/invitation audit triggers, AAL2/live-session restrictions on audit and feature-flag access, accessible admin reassignment, typed deletion confirmation, privacy-safe aggregate metrics, and expanded dependency probes. The implementation code at `c18eeb2d267e38c796ba4524d938b01257e70f54` passed all required CI jobs: browser runtime, Supabase Auth MFA runtime, PostgreSQL MFA runtime, smoke tests, and Edge Function typecheck. The latest documentation-only follow-up does not change tested application code. The draft PR is ready for review. It has not been merged or production-activated.
Production database, Edge Functions, Cloudflare, secrets, and live settings are not changed by this phase branch.

## Goal

Strengthen the existing `/admin/super-admin.html` Control Centre. Do not create a second dashboard or replace the established Hapn UI. Preserve current college, event, inbox, verification, and notification workflows while adding auditable platform controls.

## Existing implementation audit

### Already present

- Super Admin login checks the `profiles` role and active state.
- Super Admin pages route users through TOTP MFA and require AAL2.
- The privileged `super-admin-api` Edge Function validates the JWT, live Auth session, AAL2 claim, and active Super Admin profile before privileged actions.
- Admin session revocation and live-session database guards exist in the Phase 3 migrations.
- The Phase 2 `admin_audit_log` is RLS protected and append-only at the application-role layer.
- Existing audit triggers capture security-relevant profile role/college/active changes, college name/active changes, and Hapn Inbox reply/status changes.
- College feature flags already have a Super Admin-only setter RPC.
- Existing dashboard has overview, colleges, College Admins/invitations, all events, basic counts, and events-by-college display.

### Gaps confirmed in source

1. `admin_audit_log` does not currently audit event creation/updates/deletions or admin invitation lifecycle. Chat moderation uses a separate audit table.
2. Several college and event changes are made directly from the browser Supabase client. RLS and database guards remain important, but action-level audit context and consistent server-side validation are incomplete.
3. College Admin reassignment uses `window.prompt()`, not an accessible form/dialog.
4. Permanent College Admin removal deletes the Auth user. The safer default control should be suspend/reactivate with session revocation; irreversible deletion should be separated and strongly confirmed, if retained.
5. The dashboard does not currently expose an administrative action history, security event feed, maintenance-mode control, or system-health view.
6. Current analytics are limited to colleges, College Admins, and events. There is no verified event source for failed-login or suspicious-authentication telemetry in this application code. Do not display fabricated security metrics; failed-login monitoring requires a supported Auth log ingestion source and explicit retention/privacy design.

## Phase 6 work packages

### 6.1 Audit and action history
- [x] Extend audit coverage for event and invitation lifecycle changes.
- [x] Preserve minimal, allowlisted before/after fields; invitation email addresses are excluded.
- [x] Record actor identity for Super Admin Edge Function/service-role lifecycle actions explicitly; do not rely on `auth.uid()` inside a service-role request.
- [x] Keep the log append-only, inaccessible to anon, and readable only by active Super Admins with AAL2/live-session enforcement.
- [x] Add filters for action, target type, actor, and target ID (recent bounded history).

### 6.2 College Admin lifecycle
- [x] Accessible reassignment dialog with a validated active-college selector.
- [x] Suspend/reactivate actions with immediate refresh-session revocation on suspension.
- [x] Keep permanent account deletion separate from routine status controls; require typed confirmation in both browser and API.
- [x] Audit invitation creation, acceptance, revocation, and status/expiry transitions when the invitation row changes, without storing invite tokens.

### 6.3 Security centre
- [x] Surface current MFA/session state and auditable privileged actions.
- [x] Add an audit feed sourced only from trustworthy database/server events.
- Failed-login and suspicious-login indicators remain unavailable until an approved, supported Auth log source is integrated. No guessed counters or browser-only telemetry.

### 6.4 Maintenance and health
- [x] Add a guarded maintenance-mode setting with a clear preview/status and an audited change history.
- [x] Keep the maintenance flag informational/configurable; do not automatically block public traffic or change Cloudflare routing in this phase.
- [x] Add a protected read-only health check for the Super Admin API, database connectivity, and live session.
- [x] Probe core college/profile/event tables and audit storage independently; report unavailable dependencies rather than hiding partial degradation.

### 6.5 Platform overview and analytics
- [x] Add an aggregate student-profile count using a head/count query; no student profile rows or personal fields are loaded for this metric.
- [x] Add active-student aggregate and 7-day / 30-day event-creation counts using head/count queries only.
- [x] Distinguish current totals from time-window metrics; show refresh time and unavailable metrics without fabricating values.
- [x] Avoid querying private chat content or exposing student-level personal data in aggregate analytics.

## Security invariants

- Super Admin privileged actions require an active `super_admin` profile, AAL2, and a live Auth session. College Admin invitation activation is a narrowly scoped exception to AAL2: it still requires a valid live session and a matching, unexpired pending invitation.
- Browser UI checks are convenience only; authorization is enforced by RLS, database functions/triggers, or the privileged Edge Function.
- Never expose the service-role key to browser code.
- No production migration push, Edge Function deployment, Worker deployment, secret change, or production setting change without explicit approval.
- No merge without explicit approval.
- Preserve existing user data and the current Hapn design language.

## Final verification snapshot\n\n- Application code commit: `c18eeb2d267e38c796ba4524d938b01257e70f54`.\n- Browser runtime (including Phase 6 dashboard): passed.\n- Supabase Auth TOTP runtime: passed.\n- PostgreSQL MFA/RLS runtime: passed.\n- Static smoke checks: passed.\n- Edge Function typecheck: passed.\n- GitHub Pages build: passed; the workflow deploy job was skipped for this draft branch.\n- `college-event-site` Worker build check: passed.\n- No merge, production migration, Edge Function deployment, Cloudflare change, or secret change was performed.\n\n## Acceptance tests

- Anonymous, student, College Admin, inactive Super Admin, AAL1, and revoked-session callers are denied privileged actions.
- Active AAL2 Super Admin can perform only allowlisted actions.
- Audit rows are written for event and invitation lifecycle operations, identify the actor, omit sensitive payloads, and cannot be updated/deleted/truncated by application roles.
- Admin suspension revokes active sessions; reactivation does not silently restore old sessions.
- Reassignment dialog is keyboard accessible and rejects inactive/nonexistent colleges.
- Maintenance mode is audited and does not alter public traffic routing in this phase.
- Security/health UI shows unavailable/unknown rather than inventing missing telemetry.
- Chromium browser tests cover dashboard navigation, dialogs, action confirmations, loading/error/empty states, and mobile layout.
- PostgreSQL runtime tests cover RLS, function grants, audit immutability, and live-session/AAL2 guards.

## Sequencing

1. Complete the schema and authorization review.
2. Implement audit coverage and server-side action contracts.
3. Add accessible Admin lifecycle controls.
4. Add audit/security/maintenance/health UI.
5. Add regression and browser tests.
6. Run CI and review the complete diff.
7. Keep the work in a draft PR until the user explicitly approves any merge or production activation.
