# Club account workflow — setup and release checklist

This workflow is implemented separately from College Staff and does not use student club memberships, President/Secretary roles, or member rosters.

## Intended flow

1. A College Admin creates a club and marks it approved.
2. The College Admin sends an invitation to any syntactically valid email address. A college-domain email is not required.
3. The invitee creates a Hapn account or signs in with the invited email, verifies the email, and accepts the one-time invitation.
4. The account receives a scoped assignment in `public.club_accounts`; it does not need a student profile, college email, College Admin role, or College Staff privileges.
5. The club account can create and edit events only for its assigned club. New and edited events are unpublished and pending.
6. The College Admin approves or rejects each pending event. Only approved events are published.

One Auth account can manage multiple clubs only when separately invited to each club. No student membership request is part of this flow.

## Required hosted configuration

Before enabling the workflow in production:

- Add `https://hapn.info/club/accept-invite.html` to Supabase Auth's allowed redirect URLs. Add the `www` URL only if the site uses it as a canonical origin.
- Configure Edge Function secrets `RESEND_API_KEY`, `RESEND_FROM_EMAIL`, and `HAPN_SITE_URL=https://hapn.info`. Never put secret values in source control or browser code.
- Ensure the Edge Function runtime has its standard `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` values.
- Deploy the separate `club-account` Edge Function only after the migration is applied and verified.

The College Staff invitation function remains independent and is not used by club invitations.

## Required verification before production activation

- Reconcile the hosted Supabase migration ledger with repository migrations first. Hapn has a known migration-history divergence; do not use `db push --include-all`, migration repair, or a blind production push.
- Verify the hosted `on_auth_user_created_campus_member` trigger uses the Phase 4 handler that permits any confirmed login-email domain. The older legacy handler rejects email domains that are not mapped to a college; if it is still active, personal-email club-account signup will fail. Do not enable club invitations until this prerequisite is confirmed.
- Apply the new migration only after a trusted staging dry run and review of the exact SQL plan.
- Verify a non-college email invitation, email verification, one-time acceptance, expiry, resend/revocation behavior, and delivery-failure cleanup.
- Verify Club A cannot read, update, or upload posters for Club B, including clubs in another college.
- Verify an edited approved event returns to pending and is hidden until College Admin approval.
- Verify College Staff invitations still work and do not grant club-account assignments.
- Run the PostgreSQL runtime, browser, static, and Edge Function type-check suites.

## Current release state

The migration and Edge Function are source changes on a draft pull request only. No production migration has been applied, no Edge Function has been deployed, and no production secrets or Auth redirect settings have been changed.
