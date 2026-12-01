# Phase 4 Verification Return-Flow and Public Profile Privacy Follow-up — 2026-12-01

## Scope

Reviewed the verification landing page, student authentication/callback flow, Phase 4 request lifecycle and public-profile migrations, PostgreSQL fixture, and browser smoke test.

## Positive findings

1. Verification request lifecycle distinguishes automatic cancellation from admin rejection. College switching cancels the student's pending requests; successful email verification consumes outstanding tokens and cancels pending manual requests.
2. Public student profiles expose an opaque random public_id rather than the Auth UUID. The projection omits email, phone, roll number, college email and verification timestamps.
3. Profile update guards protect public ID, verification state, role, email and roll number. Avatar paths are constrained to the user's own UUID folder and an image extension allowlist.
4. Public Campus Board preview applies active-college, public-visibility, active-status, expiry and report-exclusion filters.
5. Verification return paths are restricted to /profile/ and /connect/board/. Student-auth checks verification before continuing to Campus Board.
6. PostgreSQL fixtures cover token issuance privileges, hourly throttling, existing-member backfill, opaque public IDs and privacy-safe public projections.

## Finding and implemented correction: raw verification token in login URL

The original flow removed the token from the verification URL but then reintroduced it inside the login page's next query parameter. That exposed the raw token in the login address bar and browser history during password/OAuth sign-in.

**Source correction committed on the PR branch:**
- The verification page copies the token into tab-scoped sessionStorage under hapn-college-verification-token.
- It immediately replaces the URL with the clean verification path.
- Signed-out visitors are redirected to /login/?next=/verify-college-email/ with no token in the URL.
- After password login or the OAuth callback, the clean verification page resumes using the tab-scoped token.
- The token is cleared after successful confirmation, a definitive invalid/expired response, or a Supabase SIGNED_OUT event (registered by the shared client bootstrap).
- Existing server-side expiry, user binding and single-use checks remain unchanged. No token is moved into localStorage.

## Regression coverage added

The browser smoke test now includes:
- Signed-out verification link -> clean login URL -> password sign-in -> verification confirmation.
- OAuth login initiation -> callback return to the clean verification path -> verification confirmation.
- Assertions that the raw token is absent from the page URL, the sessionStorage token is cleared after successful confirmation, and sign-out clears any pending token.

The test uses a mocked Supabase client and simulated OAuth callback. It is regression coverage, not proof of real Google OAuth, deployed Edge Function behavior, database integration or email delivery. GitHub returned no workflow run for the latest test commit, so execution is not yet verified.

## Activation decision and remaining blockers

- Phase 4 production activation remains blocked: the production verification Edge Function and its required database dependencies were absent in the last live inventory.
- Admin review still depends on the Phase 3 AAL2/live-session chain and verified admin MFA.
- Reconcile hosted migration history and exact SQL provenance before applying migrations. Do not use migration repair, --include-all or manual replay as a shortcut.
- Run the extended browser test and isolated end-to-end staging checks when a staging environment is available; no staging branch has been created and no production changes were made.

## Change references

- Token handoff source fix: 28043cdc
- Password/OAuth regression coverage: 564dc388
- Sign-out cleanup and regression coverage: 7d3ab9c3 / 4ab99696
