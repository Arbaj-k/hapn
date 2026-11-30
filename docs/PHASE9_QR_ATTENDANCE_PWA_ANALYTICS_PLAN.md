# Phase 9 — QR Attendance, PWA & Analytics

Status: core implementation committed on an isolated stacked branch; CI validation is in progress. No production schema, data, or deployment changes.

## Branching and dependency
- Branch: `phase9-qr-attendance-pwa-analytics`
- Stacked on Phase 8 head `396a93c2822cb10b04f8b1205ee144219b5fc177`.
- Phase 7 PR #166 and Phase 8 PR #167 remain open; merge order must be Phase 7, Phase 8, then Phase 9.
- Phase 8 latest workflow run `46473050862` completed successfully.
- No production migrations, deployments, data writes, or merges.

## Repository audit
- Existing PWA shell is `manifest.webmanifest` and `sw.js` (cache shell v4); service worker currently caches navigation and static assets but has no install/update UX or explicit safe offline policy for dynamic pages.
- Event creation/editing is `admin/add-event.html` and `js/admin.js`; Phase 8 adds first-party student registration and the private `event_registrations` table.
- No existing QR attendance or attendance records were found.
- Super Admin analytics already uses aggregate-only counts in `js/super-admin.js`; extend with database-computed aggregate attendance metrics without loading student-level records.
- Existing College Admin authorization requires active profile, assigned active college, live session, and AAL2. Do not add unapproved staff permissions; attendance management stays College Admin only for this phase.

## Intended scope

### 1. Secure QR attendance
- Attendance is available only for published events using first-party Hapn registration; a student must have an active registration.
- College Admin can open/close an attendance session only for an event owned by their college, with existing live-session and AAL2 requirements.
- QR payload is a short-lived random bearer challenge. Store only a cryptographic digest in the database; do not put student identifiers, event private data, or long-lived credentials in the QR.
- Rotate challenges frequently (target 30–60 seconds), expire old challenges, and make validation server-side.
- A check-in RPC validates challenge expiry/event/session, active verified student profile, college/event visibility, and active event registration; a unique registration constraint prevents duplicate check-ins.
- Attendance rows are immutable to students. Students can view only their own attendance state; no self-check-in by altering client-supplied event/user IDs.
- College Admin can see an event-scoped attendance roster and aggregate checked-in / registered counts. No cross-college access or student email exposure.
- No manual overrides, bulk CSV imports, geolocation tracking, or attendance edits in this phase unless later explicitly approved.

### 2. PWA reliability
- Preserve the existing manifest, icons, brand colors, and install behavior.
- Add a compact install prompt that respects browser installability and user dismissal; never repeatedly nag.
- Add an explicit service-worker update flow and versioned cache cleanup.
- Cache only safe public app-shell/static assets. Never cache Supabase API responses, authenticated pages, admin pages, private registration/attendance data, or personalized HTML.
- Keep network-first navigation and a useful offline fallback; show a clear offline state instead of stale authenticated content.
- Do not add paid services or background sync of private data.

### 3. Aggregate analytics
- Add server-computed attendance totals/rates by event and college; separate registered, checked-in, and not-yet-checked-in counts.
- Super Admin gets platform aggregates; College Admin gets only their own college/event aggregates with AAL2.
- Do not expose student names, emails, registration IDs, or raw attendance rows in analytics APIs.
- Avoid misleading denominators; only active registrations count in the attendance-rate denominator.
- Show unavailable metrics as unavailable, not zero; display last refresh time.

## Security and data design constraints
- PostgreSQL RLS/RPC is the authority; browser checks are usability only.
- Use database constraints for one check-in per registration and one active session per event.
- Use cryptographically secure random challenge generation and store only a digest; avoid logging tokens.
- Reuse existing auth, profile, college, event, and Phase 8 registration models. No parallel roles or login system.
- Keep all schema changes additive and preserve historical attendance evidence; no cascade deletion of attendance history.
- Keep the old Hapn UI style, responsive mobile layout, and existing public event flow.

## Tests required
- PostgreSQL runtime: unauthorized/non-AAL2 admin, cross-college event access, inactive college/profile, unverified student, non-registered student, expired/replayed QR challenge, duplicate check-in, event session close, registration cancellation, and attendance history retention.
- Browser: admin session controls and QR display; student scan/check-in flow (plus manual fallback where camera APIs unavailable); responsive layout; install prompt dismissal/update flow; offline shell and no private caching.
- Static checks: RLS grants, token digest only, no private data in QR payload, CSP/library pinning, service-worker cache exclusions, aggregate-only analytics.
- CI runs static, PostgreSQL runtime, and browser tests.

## Explicit exclusions
- No QR attendance for external-link-only events.
- No payments, waitlist, ticket resale, geolocation, face recognition, manual attendance editing, or paid services.
- No staff attendance permissions until separately approved.

## Activation boundary
- Implementation and tests only on this branch.
- No production migration, Edge Function deployment, secrets/Cloudflare changes, production data modification, merge, or deployment without explicit approval.

## Implemented on the Phase 9 branch

- Added short-lived 256-bit QR challenges; only SHA-256 digests are persisted and each challenge expires after 45 seconds.
- Added event-scoped attendance sessions with one open session per event, College Admin AAL2/live-session enforcement, and college ownership checks.
- Added server-side student check-in validation for active verified student accounts, active college, event visibility, current session/challenge, check-in time window, and active Phase 8 registration.
- Added a unique attendance record per registration/event; students can read only their own attendance. Checked-in registrations cannot be cancelled. Event attendance evidence survives student account deletion in anonymized form, and event history is retained.
- Attendance sessions can only be opened during the event's check-in window (2 hours before start through 12 hours after end); check-in is independently enforced against the same window.
- Added College Admin event roster and attendance aggregates plus Super Admin global and per-college aggregate analytics; analytics do not return student emails or raw student rows.
- Added the /attendance/ student check-in page with native QR camera scanning where supported and a manual token fallback. Added student menu/profile shortcuts and check-in status on My Registrations.
- Added rotating QR display, session open/close controls, and event-scoped roster/summary to the existing College Admin event editor. No staff attendance permission was added.
- Hardened the service worker: only a small allowlist of public navigation pages can be cached; profile, registration, attendance, admin, auth and other private routes are excluded. Cache cleanup only removes Hapn-owned caches.
- Added service-worker update prompt and centralized public-page PWA install/update script loading.
- Added static security tests, PostgreSQL QR attendance runtime tests, and Chromium PWA/student check-in browser tests; CI workflow includes Phase 9.

## Remaining validation before review-ready

- Confirm the latest Phase 9 CI head is green, including the existing Supabase Auth MFA regression job.
- PostgreSQL runtime, static security, PWA browser, student check-in browser, and College Admin QR controls browser checks have passed on the latest validated commit.
- No production migration, Edge Function deployment, secrets/Cloudflare changes, merge, or deployment has been performed.
