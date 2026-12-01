# Phase 3 — College Email Verification Checkpoint

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Branch: `docs/dec1-live-privilege-checkpoint`
PR: #228 (open draft; not merged)

## Source implementation present

The Phase 3 college-verification implementation is present in the branch as the Phase 4 student identity foundation (the repository's internal migration names use Phase 4):

- Approved `college_email_domains` mapping is checked server-side against the selected active college.
- Normal Hapn signup remains independent of college verification; an ordinary personal email does not receive campus verification.
- Verification requires a confirmed primary Hapn account and a real authenticated, non-anonymous Supabase user.
- The `college-verification` Edge Function accepts POST only, checks an exact Hapn origin allowlist, limits request bodies to 8 KiB, and uses no-store, nosniff and no-referrer response headers.
- Issued tokens are 256-bit random values; only SHA-256 hashes are persisted. Raw tokens are sent to the submitted college email, expire after 30 minutes, are user-bound and single-use.
- Issuance uses a service-role-only RPC with a per-user database advisory lock and a three-issuance-per-hour limit.
- Completion is delegated to a service-role-only atomic RPC; college/domain/profile state is revalidated before badge and Campus Board membership activation.
- Email-provider failures consume the just-issued token so an undelivered link cannot remain usable.
- College changes reset verification, close stale manual requests and remove stale Campus Board membership through database triggers.
- Manual verification requests and College Admin review/queue RPCs are present; the admin review path requires the Phase 3 AAL2/live-admin-session guard.
- Frontend profile flow offers email verification and manual-review fallback. The verification token is moved to tab-scoped session storage and removed from the URL before authenticated confirmation; it is restored after sign-in and cleared on success, definitive failure or sign-out.
- Static source assertions, PostgreSQL runtime fixtures and browser smoke coverage exist in the repository for token lifecycle, rate limits, college isolation, verification bypass resistance, manual review and return-flow behavior.

## Fresh production checks (read-only)

- `college_email_domains` exists.
- `college_verification_tokens` is absent.
- `college_verification_requests` is absent.
- The six required verification RPCs are absent:
  - `issue_college_verification_token`
  - `complete_college_email_verification`
  - `request_manual_college_verification`
  - `review_college_verification_request`
  - `get_college_verification_queue`
  - `get_my_college_verification_request`
- Supabase reports the `college-verification` Edge Function is not deployed.

## Production activation blockers

1. The hosted migration ledger and branch migration versions are still unreconciled (latest inventory: 69 hosted rows, 70 timestamped branch files, zero exact version matches). Do not apply or repair migrations until historical SQL provenance is reconciled.
2. The profile foundation columns and verification tables/RPCs are not present in production.
3. The `college-verification` Edge Function needs deployment only after its database dependencies are installed and validated.
4. Edge Function secrets `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `RESEND_API_KEY`, and `RESEND_FROM_EMAIL` must be checked in the hosted environment. Secret values must never be committed or printed.
5. Resend sender-domain verification/deliverability must be confirmed.
6. Manual admin review requires the Phase 3 AAL2/live-session migrations and all active College Admin reviewers to have enrolled and verified MFA. Production readiness previously showed only 2 of 4 active admins with verified TOTP.
7. Run the PostgreSQL fixture in an isolated database and real end-to-end email verification/manual-review tests before production activation. Existing browser tests use a mocked Supabase client and are not production integration evidence.

## Safety decision

Phase 3 application/source work is present, but production activation is **blocked**, not complete. No production migration, Edge Function, secret, Auth setting, or data was changed in this checkpoint. Do not deploy the Edge Function by itself, and do not use `db push --include-all`, migration repair, manual replay or ledger edits while migration provenance remains unresolved.
