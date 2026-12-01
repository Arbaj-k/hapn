# Phase 8 — First-party Event Registration Production Readiness

Date: 2026-12-02
Repository: `Arbaj-k/hapn`
PR: #189 (merged)
Merge commit: `c795f2aa5bb12682da7bd2c359185442bfba8529`
PR head: `6f5a89b8ad495dd4f9f8c010f450f9f1cfc88bc7`

## Source implementation

Phase 8 adds first-party event registration while preserving the legacy external registration path:
- Existing events default to `registration_mode='external'`; existing registration links continue to work.
- Internal registration is opt-in per event and supports optional capacity and IST-aware deadline.
- `event_registrations` stores one row per event/student, with registered/cancelled status and timestamps.
- Database RPCs enforce active, college-verified student identity, active college, published event, event visibility, internal registration mode, deadline and event start.
- Event row locking serializes capacity allocation and cancellation; unique (event_id,user_id) prevents duplicates.
- Student `/my-registrations/` page supports history and cancellation.
- College Admin roster RPC is college-scoped and requires AAL2 plus a current Auth session row.
- Event deletion is restricted when registration history exists.
- No payment processing, waitlist, ticketing, or QR check-in is included in Phase 8.

PR #189 is confirmed merged to main. Its description says required CI checks passed before merge, and the merged workflow diff includes Phase 8 static, PostgreSQL fixture and Chromium browser checks. A fresh direct GitHub commit-status lookup for merge commit `c795f2a` returned no status records, so this audit does not independently certify current CI state.

## Production read-only verification

The live production schema has RLS enabled on `events`, `profiles` and `colleges`.

The following Phase 8 objects are absent:
- `public.event_registrations`
- `events.registration_mode`
- `events.registration_capacity`
- `events.internal_registration_deadline`
- `register_for_event(uuid)`
- `cancel_event_registration(uuid)`
- `my_event_registrations()`
- `college_event_registration_roster(uuid)`

The hosted migration ledger does not contain version `20261130290000`. The current live ledger snapshot contains 69 migration rows. The wider migration provenance mismatch remains unresolved and earlier Phase 3/4/7 dependencies are not active in production. This is not permission to run `--include-all`, repair migration history, or selectively replay Phase 8.

## Security observations and follow-up

- Capacity is enforced under an event-row lock in the database, not by client-side counts.
- A student sees only their own registration rows; direct browser INSERT/UPDATE policies are absent.
- Admin roster output omits student email addresses and is limited to the event's college.
- Existing external registration URLs are retained by default.
- The PostgreSQL fixture checks duplicate registration, capacity exhaustion/release, unverified and cross-college users, external/unpublished events, expired deadlines, roster access and event-history retention.
- Before production rollout, run the fixture against a disposable restored database and verify real student/admin browser flows.
- Phase 8 depends on the Phase 4 student verification schema and Phase 3 admin AAL2/session security being active. They are not currently production-ready.
- Admin roster session check uses `auth.sessions` existence plus AAL2. Validate behavior against the target Supabase Auth version and ensure revoked sessions are removed/invalidated as expected before rollout.

## Activation decision

Phase 8 source implementation is merged. Production activation is **blocked**.

No production SQL, data, migration ledger, Edge Function, Auth settings, Cloudflare configuration, or event registration records were changed. No real registration, cancellation, or admin roster request was executed against production.

Safe next sequence:
1. Complete exact migration-history reconciliation.
2. Activate Phase 3 and Phase 4 prerequisites in order, then Phase 7 dependencies as applicable.
3. Restore production-like database to a disposable environment and execute the full ordered migration queue plus Phase 8 PostgreSQL fixture.
4. Run browser tests and controlled student/College Admin end-to-end checks.
5. Repeat production preflight and obtain explicit approval before applying production migrations.
