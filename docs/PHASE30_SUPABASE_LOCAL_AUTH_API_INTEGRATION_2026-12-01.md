# Phase 30 — Supabase Local Stack & Real Auth API Integration

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`

## Result

**PASS — isolated Supabase local stack started successfully and the real GoTrue Auth HTTP API lifecycle tests passed.**

- Workflow: [Phase 30 Supabase local Auth API integration #46686400318](https://github.com/Arbaj-k/hapn/actions/runs/46686400318)
- Tested commit: `d868aacecea1159ab63e8b68c3fe13fb18a9c722`
- Supabase CLI: `3.1.0`
- Isolated local project ID: `hapn-phase30-auth-api`
- The workflow started local Supabase services, exercised Auth over the Kong API endpoint, then stopped the local stack.
- No hosted project credentials or secrets were used.

## Implemented

- `tests/supabase-local-auth/config.toml`: isolated local Auth configuration; signup enabled and email confirmation disabled for this API session lifecycle test.
- `tests/phase30-supabase-auth-api.sh`: real HTTP API integration test using the local anonymous API key.
- `.github/workflows/phase30-supabase-auth-api.yml`: GitHub Actions workflow that provisions the local stack and tears it down even when tests fail.

## Verified against local GoTrue API

1. Signup creates a new Auth user and returns access/refresh tokens.
2. Password login returns a valid session.
3. Authenticated `GET /user` resolves the same user ID.
4. Refresh-token exchange returns a renewed access token.
5. Logout succeeds.
6. Invalid-password login is rejected and does not create a session.

The successful workflow log records:

`Phase 30 local GoTrue API passed: signup, password login, authenticated user lookup, refresh-token exchange, logout, and invalid-password rejection.`

## Configuration compatibility correction

The first run identified that the old `[inbucket]` config section is no longer accepted by Supabase CLI v3. It was removed; the next isolated stack start and API test both passed.

## Explicit limitations

This phase validates the real local GoTrue API lifecycle, **not** the full Hapn Phase 4 provisioning path. The isolated project intentionally has no historical Hapn migrations applied, because the repository's production migration history is still under reconciliation and blindly applying all legacy migration files is unsafe. Therefore this run does not prove:
- Phase 4 Auth trigger/profile provisioning against GoTrue's real `auth.users` table;
- email-confirmation delivery and link exchange (email confirmation was disabled for this test);
- PostgREST JWT-to-RLS behavior for the Phase 4 profile and Campus Board policies;
- the production schema, migration ledger or deployed Edge Function state.

The five Phase 4 migrations and the multi-session token concurrency suite continue to have their separate PostgreSQL 16 CI pass from Phase 29.

No hosted Supabase schema, data, Auth settings, secrets, storage, or Edge Functions were changed.

## Decision

**Phase 30 GoTrue API lifecycle gate: PASS.** The next safe integration gate is a disposable Supabase local project with the exact Hapn legacy dependency fixture adapted to real Supabase-managed Auth/PostgREST schemas, then apply Phase 4 migrations and test signup → profile provisioning → college verification through the API. Production activation remains blocked pending migration-history and staging validation.
