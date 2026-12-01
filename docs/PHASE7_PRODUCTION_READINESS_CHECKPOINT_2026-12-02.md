# Phase 7 — College Staff & Clubs / Push Compatibility Checkpoint

Date: 2026-12-02
Repository: `Arbaj-k/hapn`
Phase 7 PR: #186
Merge commit: `a4d887a3c2ca695278159d1e4f7bbc6350b061c4`
PR head: `59c2877140915ff10dbb6e58267b02e3ad91889e`

## Scope correction

The canonical repository roadmap defines Phase 7 as College Staff & Clubs, not Notifications. Push notification compatibility was also checked because the Phase 7 admin UI must preserve the existing notification workflow.

## Source implementation status

PR #186 is merged. The source includes:
- Separate `college_staff` membership model; staff are not assigned a new `profiles.role`.
- Strict delegated permission allowlist: `clubs_manage` only.
- College-scoped staff invitations, one-time token acceptance, verified-email binding, expiry, revocation and suspension/reactivation.
- College-owned Clubs and membership lifecycle with audit evidence.
- Public discovery limited to approved clubs and safe public fields.
- Join requests restricted to active students with verified college email and matching college.
- College Admin and delegated staff permission checks in database policies/RPCs; AAL2/live-session requirements for privileged staff operations.
- Existing College Admin dashboard extended rather than replaced; student Clubs discovery page added.

The merged PR adds four migrations:
1. `20261130250000_phase7_college_staff_and_clubs.sql`
2. `20261130260000_phase7_staff_invitation_management.sql`
3. `20261130270000_phase7_verified_student_club_join_requests.sql`
4. `20261130280000_phase7_club_membership_rejections.sql`

The Phase 7 implementation plan records PostgreSQL RLS/runtime, Chromium browser, static smoke and Edge Function type checks as required CI coverage. The direct commit-workflow/status lookup returned no check records for merge commit `a4d887a3c2ca695278159d1e4f7bbc6350b061c4`; this checkpoint does not independently claim fresh CI success.

## Fresh hosted production read-only checks

### Phase 7 objects

The following Phase 7 relations are absent from the hosted production schema:
- `college_staff`
- `college_staff_invitations`
- `clubs`
- `club_memberships`

The hosted migration ledger currently contains 69 rows. None of the four Phase 7 migration versions above is present. The wider migration-version/provenance mismatch documented in the Phase 4/5 reports remains unresolved; do not selectively push Phase 7 around earlier prerequisites.

The `college-staff` Edge Function is not deployed (function lookup returned NotFound).

### Notification compatibility

Production currently has:
- `fcm_device_tokens`: present, RLS enabled, 1 registered device token belonging to 1 user.
- `campus_notifications`: present, RLS enabled, 150 rows across 8 users.
- Notification policies allow authenticated users to read and mark read only their own campus notifications, gated by `is_real_campus_user()`.
- No direct browser policies were found for `fcm_device_tokens`, consistent with server-mediated token management.

Hosted Edge Functions:
- `fcm-notifications`: ACTIVE, deployed version 3, JWT verification enabled.
- `send-event-push`: ACTIVE, deployed version 11, JWT verification enabled.

The current repository source for both functions requires AAL2 and calls `is_live_auth_session` before privileged notification sends. The deployed FCM v3 implementation does **not** contain those AAL2/live-session checks. The deployed send-event-push v11 is also an older implementation without those checks (the current repository source has them). This is a production security drift: the hosted functions must not be represented as enforcing the current source-level MFA/session requirements.

The production `is_live_auth_session(uuid,uuid)` prerequisite was absent in the prior read-only schema checks. Therefore, do not deploy the current hardened notification function sources until the Phase 3 live-session migration chain is safely reconciled and activated in order.

FCM send responses indicate acceptance by Firebase, not confirmed display on a physical device. No test notification was sent during this audit. Real device popup delivery remains unverified.

## Activation blockers and safety

- Phase 3 AAL2/live-session and Phase 4 verified student profile dependencies are not active in production.
- Phase 7 schema migrations are absent from the hosted ledger and schema.
- `college-staff` Edge Function is not deployed.
- Resend sender/secrets and real invitation delivery/acceptance have not been verified.
- Active admin MFA enrollment and current AAL2 session readiness remain incomplete.
- Hosted migration provenance mismatch remains unresolved.

No production SQL/data changes, migration repairs, Edge Function deployments, secret changes, push sends, or Cloudflare changes were performed.

## Next safe sequence

1. Reconcile the full hosted migration history and exact SQL provenance.
2. Complete Phase 3 and Phase 4 prerequisites in dependency order; verify each active admin's own TOTP/AAL2 enrollment.
3. Run Phase 7 migrations and PostgreSQL fixture on a disposable restored database.
4. Verify Resend configuration by secret presence only, then controlled invitation email and acceptance in preview.
5. Only after explicit production approval, apply the complete reviewed pending migration queue and deploy `college-staff`.
6. Deploy hardened FCM and OneSignal functions only after `is_live_auth_session` and related DB dependencies are live; verify with a controlled test device and confirm visible device popup separately from provider acceptance.
