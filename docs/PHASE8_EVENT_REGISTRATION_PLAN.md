# Phase 8 — Public Discovery & Event Registration

Status: Phase 8 is merged into `main` via PR #189 after all required CI checks passed. The migration, student registration UI, College Admin roster, and PostgreSQL/browser regression coverage are in the repository; the production migration remains unapplied. Existing events retain external registration by default; first-party registration must be enabled per event only after production activation and acceptance testing.

## Branching and dependency
- Branch: `phase8-public-event-registration`
- Stacked on Phase 7 head `d9a647a3fdf227fbfac67ee420f67a6685c43f9f`.
- Phase 7 PR #166 remains open/draft; merge order must remain Phase 7, then Phase 8.
- No production migrations, deployments, data writes, or merge.

## Repository audit
- Existing public event discovery is in `js/events.js`; published events are read through the public Supabase client and filtered by college visibility.
- Existing event creation/editing is in `admin/add-event.html` and `js/admin.js`.
- Existing event registration is an external `registration_link` URL (commonly Google Forms); there is no first-party event registration table or student registration dashboard yet.
- Phase 4 explicitly reserved Student Dashboard / My Registrations for this phase.
- Existing events are college-scoped through RLS. Phase 8 must not weaken those policies or reveal private event/admin data.

## Intended scope
1. Preserve current external registration links and existing published event discovery.
2. Add optional first-party registration settings per event (registration mode, capacity, deadline); old events default to external/legacy behavior and remain unchanged.
3. Add authenticated, active, college-verified student registration for events where first-party registration is enabled.
4. Enforce duplicate prevention with a database unique constraint and capacity atomically in a database function/transaction; never trust client-side seat counts.
5. Enforce event publication, college visibility, active college, registration deadline, and event start/end status server-side.
6. Add a student dashboard / My Registrations view with current status and safe cancellation behavior.
7. Add College Admin event registration roster/status views only within their own college; retain existing College Admin AAL2 protections.
8. Add tests for concurrency/capacity, duplicate registration, cancellation, deadline, unpublished events, inactive/unverified students, college mismatch, and cross-college RLS isolation.
9. Preserve current Hapn UI style, mobile layout, existing records, and no-paid-service constraint.

## Design constraints to settle during implementation
- Registration stores only the student user ID, event ID, state, and timestamps unless a clearly necessary field is approved.
- No payment processing, ticket resale, QR attendance, or waitlist in this phase; QR attendance remains Phase 9.
- Event owners may choose a capacity; null capacity means unlimited.
- Registration mode defaults to external for legacy events. Internal registration is opt-in per event.
- A student may register once per event. Cancellation releases a seat atomically; re-registration follows the same deadline/capacity checks.
- Registration authorization is enforced in PostgreSQL RLS/RPC, not just frontend guards.
- Existing users, event records, Fests, clubs, and historical records must be preserved.

## Safety / activation
- Add migrations and tests only to this branch.
- No production migration, Edge Function deployment, Cloudflare change, secret change, production data modification, merge, or deployment without explicit approval.

## Implemented on the Phase 8 branch

- Additive migration adds `registration_mode` (default `external`), optional seat capacity, and an IST-aware closing timestamp. Existing events retain their external registration behavior.
- Private `event_registrations` table has one row per event/student, registered/cancelled states, RLS owner-only reads, and no direct browser writes.
- `register_for_event` validates active student status, college-email verification, active college, event publication/visibility, internal mode, deadline, and event start. It locks the event row before counting seats and allocating a registration.
- Re-registration after cancellation reuses the unique event/student row; cancellation locks the same event row and releases capacity.
- Student event detail CTA invokes the database RPC; signed-out visitors are sent to login. External event registration links remain unchanged.
- Student `/my-registrations/` page supports viewing registration state and safe cancellation; profile shortcut and account menu link added.
- College Admin edit-event page exposes internal registration settings and a roster RPC. Roster access requires a live AAL2 College Admin session and the event's own college. Student email addresses are not exposed in the roster.
- Added static security/UI checks and a PostgreSQL runtime fixture covering duplicate registration, capacity exhaustion/release, unverified students, cross-college isolation, external/unpublished events, expired deadline, and College Admin roster access.
- CI workflow now runs the Phase 8 static and PostgreSQL checks on branch pushes.

## Remaining validation before marking review-ready

- Confirm all GitHub Actions jobs pass on the final branch head, including PostgreSQL runtime and existing browser/MFA suites.
- Deployed preview email/auth flows are not part of Phase 8; no production migration, Edge Function deployment, merge, or deployment has been performed.
