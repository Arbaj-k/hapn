# Phase 4 Edge Function and College Email Token Lifecycle Audit — 2026-12-01

## Scope and method

Read-only audit of the current `main` source for:
- `supabase/functions/college-verification/index.ts`
- `js/verify-college-email.js` and `verify-college-email/index.html`
- Phase 4 migrations `20261130190000`, `20261130200000`, and `20261130220000`
- `tests/phase4-college-verification.test.cjs`

Compared this source with the connected production project's Edge Function inventory and live PostgreSQL catalog. No production writes, deployments, or migration-ledger changes were made.

## Production activation status — BLOCKED

The connected production project currently reports these Edge Functions as active: `student-brain-ai` v3, `super-admin-api` v5, `fcm-notifications` v3, `send-event-push` v11, `send-campus-post-push` v3, and `anonymous-chat-ai` v15. **`college-verification` is not deployed.**

Read-only catalog check:
- `college_email_domains`: present
- `college_verification_tokens`: absent
- `college_verification_requests`: absent
- `issue_college_verification_token(...)`: absent
- `complete_college_email_verification(text,uuid)`: absent
- `request_manual_college_verification(...)`: absent
- `review_college_verification_request(uuid,boolean,text)`: absent
- `get_college_verification_queue()`: absent

The Phase 4 migrations remain absent from the hosted migration ledger (see the existing production migration reconciliation). Therefore the profile UI's email-verification and manual-review paths are not production-ready: the Edge Function is missing and the database objects it depends on are missing. Do not deploy the function alone; it will fail closed when its RPCs/tables are unavailable. Do not apply migrations or repair migration history until the existing provenance/history mismatch is reconciled.

## Source security review

### Positive controls found

1. **JWT/user binding:** the function rejects missing/bare anon bearer credentials and calls `auth.getUser(bearer)`; anonymous users are rejected. It uses the verified Auth user ID for both issuance and completion, not a client-supplied user ID.
2. **Server-only privilege:** the service-role key is read only from Edge Function environment variables. It is not present in the browser auth/profile source. Token issuance/completion use service-role-only database RPCs in the intended migration.
3. **Token secrecy:** 32 cryptographically random bytes are generated; the raw 64-character hex token is sent only to the college email. Only its SHA-256 hash is stored.
4. **Expiry and replay:** issuance sets a 30-minute expiry. Completion checks user binding, expiry and unconsumed state; it consumes the token in the same database transaction as profile verification and Campus Board membership upsert. Reuse/wrong-user/expired tokens fail.
5. **College-switch protection:** issuance locks and checks the current student profile/selected college. The atomic follow-up RPC rechecks the profile's college under lock before consuming the token. The base migration also installs college-change triggers to reset verification and consume outstanding tokens.
6. **Domain revalidation:** the function checks active college and approved domain before issuance; completion checks that the college and domain are still active before granting verified status.
7. **Rate limiting:** the final issuance RPC serializes per-user issuance with an advisory transaction lock, allows at most three token rows in the preceding hour, and consumes older outstanding tokens before inserting a new one.
8. **Mail failure handling:** a provider rejection causes the newly issued token to be marked consumed. This prevents an undelivered token from remaining usable.
9. **Request hardening:** allowed origins are an exact HTTPS allowlist; non-POST methods are rejected; body size is capped at 8 KiB; malformed JSON is rejected; responses set no-store, nosniff and no-referrer headers. The verification landing page also has a no-referrer meta policy and removes the token query from browser history before invoking the function.
10. **Safe return path:** only `/profile/` and `/connect/board/` are accepted as return destinations.

### Findings and operational caveats

- **Critical deployment gap:** the production function and all verification request/token RPCs are absent, as detailed above. This is an activation blocker, not evidence that the source implementation itself is insecure.
- **Rate-limit accounting on email-provider failure:** a token row is inserted before the Resend request. If Resend fails, the token is consumed, but the row still counts toward the three-per-hour issuance limit. This is defensible abuse protection but may temporarily frustrate legitimate retries during an email outage; monitor provider failures and consider a carefully designed retry policy later without weakening throttling.
- **Test coverage limitation:** `tests/phase4-college-verification.test.cjs` contains valuable source assertions for expiry, replay, wrong-user binding, college switching, cancellation and rate limiting; the PostgreSQL runtime fixture asserts the corresponding behaviors. These source/static checks are not proof of production deployment or live email delivery. A real staging run must exercise Resend delivery and the deployed Edge Function with separate student accounts.
- **Phase 3 dependency:** the manual-review queue RPC calls `is_live_aal2_admin()`. The production Phase 3 AAL2/live-session migration chain is also absent. Even after Phase 4 schema deployment, admin queue/review must remain unavailable until Phase 3 dependencies are applied in the reconciled order and all active admins have independently enrolled/verified MFA.
- **Secret/configuration readiness is unverified:** the source requires `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `RESEND_API_KEY`, and `RESEND_FROM_EMAIL`; `HAPN_SITE_URL` is optional and defaults to `https://hapn.info`. The available project inventory does not establish whether these Edge Function secrets are configured. Do not infer readiness from the source file.
- **Email-provider operational check remains:** before activation, verify the Resend sender/domain, deliverability, bounce handling, and that the configured `HAPN_SITE_URL` is exactly one of the allowlisted origins.

## Safe activation sequence after migration provenance is resolved

1. Reconcile the hosted migration ledger and exact historical SQL bodies; do not use `--include-all`, migration repair, manual replay, or direct `apply_migration` as a shortcut.
2. Apply the reviewed Phase 3 prerequisites first, only after migration history is safe and all active admins have independently completed MFA enrollment/verification.
3. Apply the reviewed Phase 4 chain in dependency order: `20261130190000`, `20261130200000`, `20261130210000`, `20261130220000`, followed by the public student-profile ID migration where appropriate.
4. Configure and verify the required Edge Function secrets and Resend sender.
5. Deploy `college-verification` with JWT verification enabled; never use `--no-verify-jwt`.
6. Run isolated staging tests for valid delivery, expired/replayed/wrong-user token, switched college, deactivated college/domain, issuance rate limit, provider failure, competing manual/email requests, and successful Campus Board membership.
7. Only then schedule production activation with a fresh preflight and rollback plan.

## Conclusion

The source design has strong token controls (hash-at-rest, 30-minute expiry, same-user binding, single-use consumption, domain revalidation, college-switch invalidation and atomic rate limiting). **Production Phase 4 verification is not active** because the Edge Function and its database dependencies are absent. No production changes were made in this audit.
