# Phase 4 frontend/Auth compatibility audit — 1 December 2026

Read-only review of current-main `connect/`, `connect/board/`, `signup/`, `login/`, `auth/callback/`, `profile/`, `js/student-auth.js`, `js/student-profile.js`, and canonical Phase 4 SQL. No source or production changes were made.

## Flow compatibility

### Signup and email confirmation
- Password signup stores the requested local `next` destination in the callback URL and uses `auth/callback/` as `emailRedirectTo`.
- If Supabase returns a session immediately, signup continues to the requested destination; otherwise it asks the user to confirm email and sign in.
- Canonical Phase 4 Auth triggers create a student profile on Auth INSERT and on the first email-confirmation transition. This covers both immediate-confirmation and confirm-later signup modes.
- The legacy production Auth trigger currently rejects unapproved primary email domains before profile creation. The Phase 4 replacement intentionally removes that restriction from account provisioning; college verification remains separate.

### Login and OAuth
- Password login and Google OAuth preserve a same-origin `next` URL; callback rejects login/signup/forgot-password loops.
- `connect/` uses a dedicated Google callback path and then checks the authenticated user's active student profile. If college verification is incomplete, it routes to `/profile/` with the original board destination preserved.
- Supabase Auth INSERT triggers run within the Auth user creation transaction, so the Phase 4 profile row should exist before the OAuth callback's profile lookup after a successful new-user sign-in.
- Existing admin identities are not converted to students: the Phase 4 trigger exits for an existing non-student/inactive profile and for pending admin invitations.

### College verification and Campus Board
- The profile page makes the distinction explicit: selecting a college is not verification.
- Email verification invokes the `college-verification` Edge Function; manual review invokes `request_manual_college_verification`.
- The canonical `ensure_campus_member()` RPC requires an active student profile, a verified college email, a selected active college, and then upserts the membership projection. This matches the `connect/` gate before redirecting into the Board.
- Changing college updates the profile. The migration's BEFORE trigger clears verification and deletes the prior Campus Board membership/private contact projection; AFTER triggers close stale verification requests and consume outstanding email tokens.
- Profile ordinary-field edits are protected by a trigger against client changes to role, active status, primary email, roll number and verification fields. The profile page only submits ordinary fields.

## Findings and follow-ups

1. **No frontend call to `profiles.phone` is safe before Phase 4 activation.** `js/student-profile.js` selects and updates `phone`, `department`, `graduation_year`, `bio` and avatar fields. The current production schema lacks these Phase 4 columns. Do not deploy this profile UI as production-active ahead of the canonical migration chain.
2. **The legacy Auth trigger is a direct blocker for guest-friendly account provisioning.** Until the canonical Phase 4 base migration replaces it, a new password or Google Auth identity whose primary email domain is not mapped to an active college may be rejected during Auth-user creation. This is confirmed by the live function body, not just inferred from client code.
3. **Board access remains intentionally verification-gated.** A newly created student profile is not sufficient by itself; it must have `college_email_verified=true`, `verified_campus_badge=true`, and an active college before `ensure_campus_member()` succeeds.
4. **Browser smoke is not a production integration test.** The current Phase 4 browser smoke uses a mocked Supabase client and validates signup/login/recovery/callback UI navigation. It does not prove real Supabase Auth trigger timing, Google OAuth provider settings, Edge Function deployment/secrets, actual email delivery, or production RLS behavior. Those require the isolated Auth/PostgreSQL rehearsal.
5. **Manual review and email verification need end-to-end staging coverage.** Verify request creation, admin queue visibility, College Admin college isolation, AAL2 review, successful membership upsert, competing request/token closure, and college-change reset with a real local Supabase Auth session.
6. **Do not treat a successful Pages build as migration activation.** Frontend deployment and DB schema activation must be sequenced together; a Pages deployment with Phase 4 profile fields while production still has the legacy eight-column schema will reproduce the missing-column failure.

## Decision

The frontend/Auth design is consistent with the intended Phase 4 model at source level. The primary live incompatibility is the legacy Auth trigger, and the primary schema incompatibility is the missing Phase 4 profile columns. Keep Phase 4 UI activation and production migration application gated until exact hosted migration history is reconciled and the complete chain passes an isolated production-like Auth/PostgreSQL/browser rehearsal.

No production schema, data, Auth users/factors/sessions, migration ledger, Edge Function, storage policy, or application code was changed in this audit.
