# Phase 32 — Supabase Email Confirmation Lifecycle

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`

## Result

**PASS — real GoTrue email confirmation lifecycle completed against an isolated Supabase Local Stack.**

- GitHub Actions: [Run #46694926019](https://github.com/Arbaj-k/hapn/actions/runs/46694926019)
- Tested commit: `b3fee84d238584ddffbd232267f2cc44d8e99fbd`
- Supabase CLI: `3.1.0`
- Mailpit: local disposable email catcher
- PostgreSQL/Auth/PostgREST: isolated CI containers
- No production Supabase credentials or live email provider were used.

## Verified flow

1. Local GoTrue signup creates a user with email confirmation enabled.
2. Signup does not return an authenticated session before confirmation.
3. GoTrue sends the confirmation email through the local SMTP transport.
4. Mailpit captures the actual confirmation email.
5. The test extracts the exact confirmation URL from the captured email, without logging its credential.
6. The test performs the same GET request a user browser makes when opening that link.
7. GoTrue redirects with an authenticated access token.
8. The issued token successfully reads the newly provisioned student profile through PostgREST.
9. The profile role is `student`, while `college_email_verified` remains false. This confirms Hapn account email confirmation does not silently grant college verification.
10. Reopening the same confirmation link is rejected; no second session is granted.

The successful workflow log reports all steps completed successfully, including clean local Supabase shutdown.

## CI implementation

- `tests/supabase-phase32-email/config.toml` — isolated confirmation-enabled Auth and local Mailpit SMTP settings.
- `tests/phase32-email-confirmation.sh` — actual GoTrue email capture, confirmation-link, session, profile, and replay checks.
- `.github/workflows/phase32-email-confirmation.yml` — disposable local stack lifecycle and migration application.

## What this proves

The test now exercises the real GoTrue confirmation email path rather than simulating an Auth row update or manually marking a user confirmed. It also verifies the Phase 4 Auth trigger provisions a student profile that is accessible with the post-confirmation JWT.

## Explicit remaining work

The college-verification Edge Function is **not yet end-to-end tested** in this phase. Its Resend delivery request is still hard-coded to the Resend API, so a separate safe local provider adapter/mock and Edge Runtime integration test is needed. This report does not claim that a real college verification email was sent or that the Edge Function is production-ready.

Production Phase 4 migrations, hosted migration ledger reconciliation, production backfill, Auth configuration, secrets, Storage, and Edge Function deployments remain untouched.

## Decision

**Phase 32 Auth email-confirmation lifecycle: PASS.**  
Next safe step: Phase 33 — College Verification Edge Function integration against the isolated Supabase Auth/PostgREST stack and a deterministic local Resend-compatible mail provider.
