# Phase 6 — Super Admin Control Centre: Production Readiness Checkpoint

Date: 2026-12-02
Repository: `Arbaj-k/hapn`
Merged implementation: PR #165, merge commit `84e68da18ce08a2bbb1d0ac8d26a09c87cf4084b`
Application/test commit: `c18eeb2d267e38c796ba4524d938b01257e70f54`

## Source implementation status

Phase 6 is already merged into the repository default branch. It extends the existing Super Admin dashboard (no replacement dashboard) with:

- Audit History, Security Centre and System Health views.
- Guarded maintenance-mode configuration (informational only; does not block public traffic or change Cloudflare routing).
- Actor-attributed audit writes for Super Admin Edge Function actions.
- Event and invitation lifecycle audit triggers with allowlisted before/after fields.
- AAL2/live-session restrictions in the Phase 6 migration for audit history, feature flags and maintenance setting RPCs.
- Accessible College Admin reassignment, suspend/reactivate, and typed confirmation for permanent deletion.
- Aggregate-only student counts and event time-window analytics; no student profile rows loaded for counts.
- Protected health probes for API/database/session and independent college/profile/event/audit dependencies.
- No fabricated failed-login/suspicious-login telemetry; those remain unavailable until a supported Auth log source is integrated.

## Test evidence

The Phase 6 implementation plan records these checks as passed on application commit `c18eeb2d267e38c796ba4524d938b01257e70f54`:
- Browser runtime / Chromium dashboard smoke.
- Supabase Auth TOTP runtime.
- PostgreSQL MFA/RLS runtime.
- Static smoke checks.
- Edge Function typecheck.
- GitHub Pages build (deployment job skipped for the draft branch).

GitHub Actions lookup currently confirms successful completed runs for:
- Multi-college platform smoke checks (run 560).
- Deploy Hapn to GitHub Pages workflow (run 1303; workflow success does not by itself prove production database/Edge Function activation).

## Fresh production read-only verification

Project: Hapn production Supabase project.

### Existing objects
- `admin_audit_log` exists and RLS is enabled.
- `college_feature_flags` exists and RLS is enabled.
- Existing helper functions `is_real_campus_user()` and `is_super_admin()` exist.
- Current audit SELECT policy is named `Super admins read admin audit log`.

### Phase 6 objects absent
- `platform_settings`
- `require_live_super_admin_aal2()`
- `get_platform_maintenance_mode()`
- `set_platform_maintenance_mode(boolean)`
- Phase 6 event/invitation/maintenance audit triggers.

The live audit SELECT policy currently checks `is_real_campus_user()` and `is_super_admin()`, but does **not** include the Phase 6 AAL2/live-session function guard. Do not treat the current production policy as having Phase 6 assurance.

### Admin MFA readiness
Read-only aggregate query found 4 active admins:
- 1 active Super Admin; 1 has a verified TOTP factor.
- 3 active College Admins; 1 has a verified TOTP factor.
Only 2 of 4 active admins have verified TOTP. Do not enroll factors or alter another admin's account. Require each administrator to complete their own MFA enrollment before any rollout that enforces AAL2 for their workflows.

### Migration ledger
The hosted ledger currently reports 69 migration entries. Phase 2 audit foundation migration `20261130213826` is present; Phase 6 migration `20261130240000` is absent. Earlier Phase 3 AAL2/live-session migrations are also absent from the previously verified hosted ledger snapshot. The broader version/provenance mismatch remains unresolved; absence by filename alone is not permission to push or repair history.

## Safety and activation decision

- No production SQL, data, Auth factor, Edge Function, secret, Cloudflare setting, or platform setting was changed.
- No migration repair, `--include-all`, manual ledger edit, or PR merge was performed in this checkpoint.
- Phase 6 source implementation is complete and merged; Phase 6 production activation is **blocked** by missing Phase 3 prerequisites, absent Phase 6 schema/functions, incomplete admin MFA enrollment, and unresolved migration provenance.
- Do not deploy the new `super-admin-api` ahead of its database/session-validation dependencies.

## Next safe sequence

1. Recover exact hosted SQL migration provenance and establish the full ordered Phase 3 → Phase 6 dependency chain.
2. Have the remaining admins independently enroll and verify TOTP.
3. Run the complete migration chain and Phase 6 PostgreSQL fixtures on a disposable restored database.
4. Verify all API actions, audit writes, health probes, maintenance default/round-trip and denial cases.
5. Repeat production read-only preflight and request explicit approval before any production migration or Edge Function deployment.
