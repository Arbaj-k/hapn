# Phase 4 Verification Return-Flow and Public Profile Privacy Follow-up — 2026-12-01

## Scope

Read-only review of:
- verify-college-email/index.html
- js/verify-college-email.js
- js/student-auth.js
- supabase/migrations/20261130210000_phase4_verification_request_cancellation_status.sql
- supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql
- tests/phase4-college-verification-postgres-runtime.sql
- tests/phase4-student-browser-smoke.cjs

No source, production database, Edge Function, secrets, or deployment was changed.

## Positive findings

1. **Request lifecycle:** the follow-up migration distinguishes automatic cancellation from admin rejection. A college switch cancels only the student's pending requests; successful email verification consumes outstanding tokens and cancels pending manual requests.
2. **Opaque public identity:** the public profile view exposes a random public_id, not the Auth UUID. The projection omits email, phone, roll number, college email and verification timestamps. Campus Board post records are synchronized to the opaque profile ID.
3. **Protected identity fields:** the public-ID migration extends the profile update guard to prevent a student changing their public ID, verification state, role, email or roll number. Avatar paths are constrained to the user's own UUID folder and a narrow image extension allowlist.
4. **Public preview scope:** the replacement public Campus Board RPC returns the opaque profile ID and public avatar path while retaining active-college, public-visibility, active-status, expiry and report-exclusion filters.
5. **Return-path validation:** the verification Edge Function only accepts /profile/ or /connect/board/ as return paths. The student-auth continuation separately checks the authenticated student's verification status before allowing the Campus Board route.
6. **PostgreSQL fixture coverage:** the Phase 4 runtime fixture applies the base, finalization, request-lifecycle, rate-limit and public-ID migrations in sequence. It asserts service-role-only token issuance, hourly throttling, existing member backfill, unapproved primary-domain signup, opaque public identifiers and privacy-safe public projection.

## Finding: verification token is reintroduced into the login URL

The verification landing page immediately removes the token from its own URL using history.replaceState. However, if the visitor is not signed in, it redirects to:

/login/?next=/verify-college-email/?token=<raw-token>

The login page's student-auth.js preserves same-origin next paths and query strings through password and Google sign-in. Consequently, the raw single-use verification token appears in the login page's address bar and can remain in browser history during the authentication round trip. Both pages set Referrer-Policy: no-referrer, which reduces referrer leakage, but does not remove the token from browser history, address-bar exposure, or any request logging that records query strings.

**Severity: medium hardening issue.** The token is short-lived, single-use, user-bound and hash-stored server-side, so this does not bypass the server-side controls. Nevertheless, the raw token should not be carried through the login URL.

**Recommended source fix before production activation:**
- On the verification page, copy the token into a narrowly named sessionStorage entry, then immediately remove it from the URL.
- If no session exists, redirect to /login/?next=/verify-college-email/ without the token.
- After successful sign-in/OAuth callback, return to the clean verification page. Read the token from sessionStorage, remove it only after successful confirmation (or after a definitive invalid/expired response), and invoke the Edge Function.
- Clear the entry on sign-out and avoid logging the token. Keep the server-side expiry, user binding and single-use checks unchanged.
- Add browser tests for signed-out password login and Google OAuth return, asserting the raw token never appears in the login URL/history and confirmation runs only after a valid session exists.

Do not weaken the next allowlist or move the raw token into localStorage. sessionStorage is tab-scoped and preferable for this short-lived handoff.

## Test coverage gap

The browser smoke test covers signup, manual request submission, password login, password recovery request, callback session exchange and unauthenticated profile redirect. It uses a mocked Supabase client and does not visit /verify-college-email/, simulate the no-session token handoff, invoke the actual deployed Edge Function, or exercise real email delivery. The PostgreSQL fixture exercises database semantics but does not test browser URL/history behavior or Resend.

Therefore, source assertions and the database fixture are useful regression coverage, but the end-to-end email verification journey remains unproven until the browser test is extended and a real isolated staging environment is available.

## Activation decision

- Keep Phase 4 production activation blocked: the production verification Edge Function and its database dependencies were absent in the prior live inventory.
- Keep the Phase 3 AAL2/live-session dependency gate for admin review.
- Fix the token-in-login-URL handoff and add regression tests before deploying the verification page/function.
- Reconcile hosted migration history and exact SQL provenance before applying any migration. Do not use migration repair, --include-all, or manual replay as a shortcut.

No production changes were made during this follow-up.
