# Phase 33 — College Verification Edge Function E2E

Date: 2026-12-01

## Result

**PASS** — GitHub Actions run [#46695527971](https://github.com/Arbaj-k/hapn/actions/runs/46695527971).

The workflow started an isolated Supabase Local Stack with Edge Runtime, applied the disposable legacy fixture and the exact five Phase 4 migrations, served the repository's `college-verification` Edge Function locally, and used a disposable mock Resend HTTP endpoint. All workflow steps completed successfully, including cleanup.

## Coverage

- Allowed Hapn origin CORS preflight returns 204.
- Untrusted origin is rejected (403).
- Missing user authentication is rejected (401).
- Personal Hapn account signup produces a student profile; student selects College A.
- Approved college email domain passes validation and the Edge Function calls the atomic token-issuance RPC.
- The verification email is delivered to the mock Resend endpoint; the generated one-time raw token is extracted from the email body.
- Valid token confirmation succeeds through the Edge Function.
- Student profile becomes college-email verified, receives the verified campus badge, and records `email_domain` as the verification method.
- Campus Board membership is created for the selected college.
- Replaying the same verification token is rejected.
- An unapproved domain returns 422.
- A college ID that differs from the student's selected college returns 409.
- The first three requests in the hourly window succeed; the fourth returns 429.
- A token whose expiry is forced into the past in the disposable test database is rejected (400).

## Defect found and fixed

The Edge Function queried `college_email_domains` using `select("id")`, but the actual table is keyed by `(college_id, domain)` and has no `id` column. This made approved-domain lookups fail with a PostgREST error. The function now selects the existing `college_id` column. The Phase 33 E2E workflow reproduces and verifies this path.

The function also accepts a server-configured `RESEND_API_URL` override, defaulting to the official Resend endpoint. This allows local integration testing with a fake provider without sending real emails. The endpoint is controlled only by server environment configuration, not by request input.

## Safety and scope

- All tests ran against a disposable local Supabase project and synthetic users/colleges.
- The mock provider did not send real email.
- No hosted database migration, production data, Auth settings, secrets, Edge Function deployment, or production email provider was changed.
- Production remains dependent on resolving the hosted Phase 4 migration-history gap and then applying the approved migrations through a separately reviewed process.
- This test validates the real local Edge Runtime and database path; it does not prove the hosted function has been deployed or that production Resend credentials are configured.
