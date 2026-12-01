# Phase 9 — QR Attendance, PWA & Analytics Production Readiness

Date: 2026-12-02
Repository: `Arbaj-k/hapn`
PR: #193 (merged)
Merge commit: `b6d9f10e7c3b1debb2a116a0cefe6c06a4e37b43`
PR head: `7c5274dca002d348321a4ad70aa34b092cc195e2`
Migration: `20261130300000_phase9_qr_attendance.sql`

## Source implementation and CI

Phase 9 is merged into `main` after Phase 8. The implementation includes:
- 256-bit random QR challenge values; only SHA-256 digests are persisted. Challenges expire after 45 seconds and rotate on issuance.
- One open attendance session per event; College Admin open/close/QR operations require matching college, active role, current Auth session and AAL2.
- Check-in requires an active verified student, active college, event visibility, active Phase 8 registration, an open event session, a fresh QR challenge and the event check-in window.
- Unique constraints prevent duplicate attendance per registration and per event/user.
- Checked-in registrations cannot be cancelled; event/attendance evidence is retained.
- Student attendance page supports camera scanning where available and manual token entry.
- College Admin gets only event-scoped roster and summary; Super Admin analytics are aggregate-only and require live AAL2.
- Service worker caches only allowlisted public navigation and static same-origin assets; auth, profile, registration, attendance, admin, chat and other private navigation routes are excluded. It does not cache Supabase API responses.
- No delegated staff attendance permission, payments, geolocation, facial recognition or manual attendance overrides.

GitHub Actions run `46498703272` completed successfully on Phase 9 head `7c5274d` (2026-11-30). All five jobs passed:
1. PostgreSQL MFA runtime
2. Supabase Auth MFA runtime
3. Static/security smoke checks, including Phase 9 QR attendance and PWA checks
4. Supabase Edge Function typecheck
5. Chromium browser runtime, including PWA install/update, student QR check-in, College Admin QR controls and responsive Anonchat regression

This CI run uses isolated test infrastructure; it does not apply production migrations or prove live Supabase behavior.

## Production read-only verification

The live project `xeablvxtlxdwuiiawsgq` currently has RLS enabled on `events`, `profiles` and `colleges`.

Absent in production:
- `event_registrations` (Phase 8 prerequisite)
- `event_attendance_sessions`
- `event_attendance_challenges`
- `event_attendance`
- Phase 9 RPCs: `open_event_attendance`, `close_event_attendance`, `issue_event_attendance_qr`, `check_in_event_with_qr`, `my_event_attendance`, `college_event_attendance_roster`, `college_event_attendance_summary`, `super_admin_attendance_analytics`, `super_admin_attendance_by_college`
- Phase 9 migration version `20261130300000` in the hosted migration ledger

The production read-only catalog query returned only the existing `events`, `profiles` and `colleges` among the Phase 8/9 attendance tables queried. The hosted migration provenance mismatch remains unresolved; do not use migration repair, `--include-all`, manual ledger edits, or selective replay to activate Phase 9.

## Activation blockers and checks

1. Resolve the complete hosted migration history and inspect the exact ordered dry-run queue. Phase 9 must not be selectively pushed around earlier missing migrations.
2. Activate and validate Phase 3 live AAL2/session helpers and Phase 4 verified student profile fields first.
3. Activate Phase 7 and Phase 8 dependencies in the documented order. Phase 8 `event_registrations` is absent in production, so QR attendance cannot operate yet.
4. Confirm extension policy/ownership for `pgcrypto` in schema `extensions` before migration.
5. Restore a production-like database in disposable infrastructure and run the complete migration chain plus Phase 8/9 PostgreSQL fixtures. The test fixture is useful regression evidence but not a full concurrency, browser-camera-on-real-device or hosted Auth test.
6. Test actual QR rotation/expiry and camera/manual check-in with controlled student/admin accounts only after approved activation.
7. Verify the public PWA shell offline and confirm no private HTML/API data is cached on a real browser/device.
8. Repeat cross-college, inactive/unverified account, session revocation, cancellation-after-check-in, event-unpublish and history-retention tests.

## Activation decision

Phase 9 source implementation is merged and its recorded CI run passed. Production activation is **blocked** by the unresolved migration provenance and absent Phase 3/4/8 dependencies.

No production SQL, data, migration ledger, Edge Function, Auth settings, secrets, Cloudflare configuration, or event attendance records were changed. No real QR was issued and no real check-in was performed against production. This report is a readiness checkpoint, not production approval.
