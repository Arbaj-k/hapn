# Phase 2 — Unified Authentication Foundation Checkpoint

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Working branch: `docs/dec1-live-privilege-checkpoint`
Pull request: #228 (draft; not merged)

## Implemented in the current source branch

- One shared production Supabase client is initialized by `js/supabase.js` and exposed as `window.sb`.
- The authenticated client persists sessions in browser local storage, auto-refreshes tokens, and disables implicit URL detection so the explicit callback route owns code/hash exchange.
- A separate anonymous-only public client (`window.sbPublic`) is retained for guest/public reads; it does not persist or share the authenticated session.
- `/login/` supports email/password and Google OAuth.
- `/signup/` creates a normal Hapn account with email/password or Google OAuth; it does not assign an admin role or college verification.
- `/auth/callback/` exchanges PKCE codes (and supports the legacy token-hash callback), verifies that a session exists, and applies same-origin return-path validation.
- `/forgot-password/` sends a recovery link and handles password updates after the recovery callback.
- The signed-in student header provides logout through the same Supabase Auth session.
- Login/signup now reuse an existing saved session and continue to the requested destination instead of asking a signed-in visitor to authenticate again.
- Protected Campus Board return destinations still route through profile/college-verification checks; UI redirects do not replace server-side RLS.

## Test coverage

The existing Playwright browser smoke test now includes a regression assertion that a valid saved session bypasses the login form. The broader browser smoke covers signup, password login, Google OAuth initiation/callback, recovery request, callback session exchange, and profile redirects.

The test uses a mocked Supabase client. It is not proof of live Google OAuth, hosted email delivery, real Auth settings, or production database integration. No GitHub Actions run was returned for the latest test commit, so CI is not marked passed.

## External configuration and verification still required

The connected Supabase toolset does not expose Auth provider/site-URL/redirect-allowlist/SMTP configuration controls. Therefore the following hosted settings remain unverified:

1. Google provider enabled and correct OAuth client credentials configured.
2. Site URL and exact redirect allowlist entries for `https://hapn.info/auth/callback/` and recovery callback.
3. Email confirmation policy and recovery email templates/redirects.
4. Production password login, Google login, confirmation, recovery, refresh, and logout smoke tests.

Do not mark Phase 2 production-ready until these settings are checked in the Supabase Dashboard and real-browser smoke tests pass.

## Safety

- No production database changes, migrations, Edge Function deployments, Auth provider settings, or secrets were changed.
- No service-role key is used in browser code.
- Existing profiles, admin roles, Campus Board, chat, event and fest data were not modified.
- This checkpoint does not authorize production deployment or merging PR #228.
