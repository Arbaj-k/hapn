# Phase 4 — College Verification & Student Profile

## Scope

This phase adds a single student profile row per Supabase Auth user, college email verification, a manual College Admin fallback, public/private profile separation, avatar uploads, and the profile dropdown. Existing College Admin and Super Admin profiles are preserved.

## What is included in this branch

- Adds the `student` profile role without changing existing admin role assignments.
- Backfills existing non-anonymous Auth users into `profiles`; existing `campus_members` are retained and their verified state is copied.
- Allows ordinary Hapn accounts to use any confirmed email. A college email is verified separately.
- Creates a private verification-request queue, scoped to the student's college.
- Adds a single-use, 30-minute email verification token flow. Only a SHA-256 token hash is stored.
- Adds a manual verification request and an AAL2-protected College Admin / Super Admin review page.
- Adds a public profile projection containing only name, avatar path, college, department, bio and verified badge.
- Adds a public-read avatar bucket with per-user upload/update/delete folder policies and a 2 MB image limit.
- Resets campus verification and removes the active campus membership/private contact row when a student changes college.
- Updates Campus Board entry to use the unified Hapn account and the verified profile, including manually verified students.

## Email delivery prerequisite

The college email flow sends mail through Resend. The Edge Function expects these server-side secrets:

- `RESEND_API_KEY`
- `RESEND_FROM_EMAIL` — a sender address/domain verified with Resend
- `HAPN_SITE_URL` — optional; defaults to `https://hapn.info`

The existing Supabase Auth confirmation email remains responsible for confirming the user's primary Hapn login email. The Resend message is only for the separate college email.

If no email sender is configured, the email verification action returns a clear setup error and the student can still submit a manual verification request. Do not put any of these secrets in frontend JavaScript or commit them to Git.

## Supabase Auth settings to verify before activation

1. Keep email confirmation enabled for the primary Hapn account.
2. Add the following exact redirect URLs to the Auth redirect allowlist:
   - `https://hapn.info/auth/callback/?*`
   - `https://www.hapn.info/auth/callback/?*`
   - `https://hapn.info/verify-college-email/`
   - `https://www.hapn.info/verify-college-email/`
3. Keep the existing Google OAuth provider configuration. The new login page uses the same Supabase Auth identity.
4. Because the callback preserves a safe `next` or `flow` query parameter, use the query-aware callback patterns above. Supabase matches redirect URLs against the configured allowlist; an exact path without the query pattern may fall back to the Site URL.
5. If custom confirmation/recovery email templates construct redirect links themselves, ensure they use `{{ .RedirectTo }}` where appropriate rather than hard-coding `{{ .SiteURL }}`.
4. Ensure the `public` schema is enabled in the Data API. The `public_profiles` view is a deliberate public projection; do not grant public access to the base `profiles` table.

## Activation order (not performed by this PR)

1. Resolve the existing Phase 3 migration-history mismatch and confirm all prerequisite migrations are present/applied in order.
2. Review the Phase 4 SQL migration on a disposable local PostgreSQL/Supabase stack.
3. Add the Resend secrets in Supabase Edge Function secrets (only if the email-link path is desired).
4. Apply the Phase 4 migration only after explicit production approval.
5. Deploy `college-verification` with JWT verification enabled.
6. Run the signup, primary email confirmation, profile edit, college switch, domain verification, manual approval, Campus Board access and PII-isolation tests.
7. Verify the profile avatar bucket policies and the public profile projection.

## Important safety notes

- No production migration has been applied by this branch.
- No Edge Function has been deployed by this branch.
- No Supabase secret has been added or changed.
- No Cloudflare Worker or Pages deployment has been triggered.
- No existing student, Campus Board post, chat, event or admin data is deleted.
- Existing Campus Board posts remain associated with their original college if a student changes colleges; the old campus membership and private contact row are removed.
- The `Student Dashboard` and `My Registrations` routes remain part of the later event-registration phase; this branch does not create fake placeholder destinations.
