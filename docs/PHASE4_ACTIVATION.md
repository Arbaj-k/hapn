# Phase 4 — College verification and student profiles

This runbook covers the Phase 4 implementation merged into `main` via PRs #160–#162. Its migrations and `college-verification` Edge Function have not been activated in hosted production. Production activation remains blocked until Phase 3 migration history and admin MFA prerequisites are resolved.

## Included in Phase 4

- One Hapn Auth identity for email/password and Google sign-in, password recovery, and callback handling.
- Student profile fields and avatar upload.
- Separate college-email verification; a personal Hapn login email does not grant campus verification.
- Single-use, 30-minute email tokens with SHA-256 hashes stored in Postgres.
- Atomic per-student email-token issuance with a three-per-hour limit, serialized against college switching and verification completion.
- Manual College Admin review for colleges without an approved email-domain mapping.
- College-scoped review queue and server-side live AAL2 checks.
- College switching clears the previous badge, campus membership, private campus contact, pending manual request, and outstanding verification tokens. Automatically closed manual requests are recorded as `cancelled`, distinct from an actual admin `rejected` decision.
- Completing either email-domain verification or manual College Admin approval consumes outstanding email tokens and cancels any competing pending manual request.
- Campus Board membership is created only after email verification or manual approval.
- Privacy-safe public student IDs and Campus Board profile references, without exposing Auth user UUIDs through public profile/post projections.

## Production activation prerequisites

1. **Resolve migration history first.** The Phase 3 migration history mismatch must be reconciled against the hosted project's actual migration history. Phase 4's first three execution filenames have been re-sequenced to immediately follow the current hosted ledger version `20261130213826`; this does not resolve the separate Phase 3 history/MFA prerequisites. Do not run `migration repair` or push a migration merely to silence a mismatch.
2. Clone the repository (do not use a ZIP-only project folder) and inspect the linked migration list:
   ```sh
   npx -y supabase@latest migration list --linked
   npx -y supabase@latest db push --dry-run
   ```
3. Confirm that every pending migration is expected and ordered. Phase 3 migrations dated `20261130160000`, `20261130170000`, and `20261130180000` precede these five Phase 4 migrations in this exact order:
   - `20261130213827_phase4_college_verification_student_profiles.sql`
   - `20261130213828_phase4_finalize_student_verification.sql`
   - `20261130213829_phase4_verification_request_cancellation_status.sql`
   - `20261130220000_phase4_atomic_email_verification_rate_limit.sql`
   - `20261201180000_phase4_public_student_profile_ids.sql`

   The fifth migration adds opaque public student IDs, the privacy-safe `public_profiles` projection, and public profile references for Campus Board posts. Stop if any additional, missing, or unexpected migration appears.
4. Confirm that `college_email_domains` contains only approved, lowercase domains mapped to the correct active colleges. Do not infer or bulk-add domains.
5. In Supabase Auth URL Configuration, allow the production callback route for both canonical hosts:
   - `https://hapn.info/auth/callback/`
   - `https://www.hapn.info/auth/callback/`
   Keep the site's existing Site URL and other redirect entries intact.
6. Configure Edge Function secrets in Supabase (never in browser code or Git):
   - `RESEND_API_KEY`
   - `RESEND_FROM_EMAIL` (a sender/domain verified with Resend)
   - `HAPN_SITE_URL=https://hapn.info` (optional; this is the default)
   Supabase supplies `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` to Edge Functions. Never paste secret values into chat or commit them.
7. Verify the configured Resend sender and test delivery to a controlled college mailbox before opening the feature to students.

## Approved activation sequence

Only after explicit production approval:

1. Apply the reviewed migrations in order, using the repository's documented migration process. Do not use `--include-all` to bypass an unexplained history mismatch.
2. Deploy `college-verification` with JWT verification enabled (do not use `--no-verify-jwt`).
3. Confirm the `profile-avatars` bucket and its 2 MB JPEG/PNG/WebP restrictions are present.
4. Test the full checklist below with controlled student, College Admin, and Super Admin accounts.
5. Enable links/navigation to the new student profile experience only after verification succeeds.

## Acceptance checklist

- [ ] Email/password signup creates a normal student profile without granting a campus badge.
- [ ] Google OAuth returns through `/auth/callback/` and preserves only safe same-origin destinations.
- [ ] Login, logout, password-recovery request, and password update work.
- [ ] A confirmed personal email alone never grants Campus Board access.
- [ ] An approved college-domain email receives a verification link; wrong-domain, expired, reused, and wrong-user tokens are rejected.
- [ ] The verification link requires the same signed-in Hapn account that requested it.
- [ ] Manual requests are visible only through the assigned College Admin / Super Admin queue; approval requires a live AAL2 session.
- [ ] A College Admin cannot review another college's request; an inactive admin cannot review any request.
- [ ] Switching colleges removes the old campus membership and invalidates previous verification state/tokens.
- [ ] Students can update only their own ordinary profile fields and avatar; verification, role, active state, and roll number remain protected.
- [ ] Public profile projection contains only intended public fields; email, phone, roll number, and college email are not exposed.
- [ ] Public profile IDs and Campus Board public profile references do not expose Auth user UUIDs.
- [ ] Avatar uploads reject oversized or unsupported file types and paths outside the signed-in user's folder.
- [ ] Existing Campus Board members retain verified status after the backfill.
- [ ] Existing admin profiles and admin login/MFA remain unaffected.
- [ ] Mobile layout, empty/loading/error states, and keyboard navigation are checked on the actual hosted site.

## Rollback / containment

- If email delivery fails, remove/disable the Resend secrets or disable the Edge Function; manual admin review remains a separate path only if the RPC/migration is active and tested.
- If a frontend regression appears, revert the frontend entry points while retaining the additive profile and verification data.
- Do not drop `profiles`, delete backfilled identities, or reverse college membership data as an emergency rollback. Use a reviewed forward migration for any schema correction.
- Keep the feature closed until the issue is corrected and the acceptance checklist is rerun.

## Current status

This document describes activation; it does not authorize it. No hosted migration, Supabase secret, Edge Function, Cloudflare Worker, Pages deployment, or production data change is performed by this PR.
