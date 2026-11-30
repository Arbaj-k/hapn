# Phase 8 — Public Discovery & Event Registration

Status: implementation planning and repository audit started on an isolated stacked branch. No schema or application behavior has been changed yet.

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
