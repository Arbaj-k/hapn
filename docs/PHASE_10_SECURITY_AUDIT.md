# Phase 10 — Production Security Audit

Audit date: 2026-12-04  
Supabase project: `xeablvxtlxdwuiiawsgq`  
GitHub revision audited: `37b97f7d43da`

## Runtime verification

The following GitHub Actions checks completed successfully on the audited revision:

- Student Profile and College Verification Browser E2E
- Multi-college platform smoke checks
- PostgreSQL MFA runtime
- Admin MFA browser runtime
- Supabase Auth MFA runtime
- Edge Function type-check
- GitHub Pages deployment

## Database function review

Live catalog checks returned 53 `SECURITY DEFINER` functions in the exposed `public` schema:

- All 53 have an explicit fixed `search_path` setting.
- 26 are internal-only (neither `anon` nor `authenticated` can execute them).
- 25 are callable by `authenticated`; each reviewed function references `auth.uid()`. Admin-only queue/review functions additionally check the active campus identity and live AAL2 admin state.
- Exactly 4 are callable by `anon`: `get_public_campus_board_colleges()`, `get_public_campus_board_posts(uuid)`, `get_sharencare_home_preview(uuid)`, and `submit_hapn_inbox(...)`. These are intentional public APIs. They return curated public content or accept validated, length-limited, rate-limited inbox submissions.

The Supabase linter's SECURITY DEFINER warnings are therefore retained as review warnings, not blindly suppressed by removing required RPC permissions.

## Anonymous table-policy review

The linter reports 32 anonymous-access findings. Live catalog checks of the affected sensitive tables showed:

- RLS enabled on all 18 inspected public tables.
- No `anon` SELECT, INSERT, UPDATE, or DELETE table privileges on those tables.
- Their policies are scoped to `authenticated` only.
- The two `cron` policies are extension-managed and constrain access to rows where `username = CURRENT_USER`; they were not modified.

Separate anonymous policies on public-facing data (published events/fests, active college metadata, public previews, public images, and event submissions) are intentional product functionality and remain narrowly scoped.

Because the linter's affected list does not match the live privilege/policy catalog for the sensitive tables, rerun the Supabase Security Advisor from the dashboard to refresh its result before treating that count as a confirmed exposure.

## Remaining plan-gated Auth setting

The Supabase organization is on the **Free** plan. Supabase documents leaked-password protection (HaveIBeenPwned check) as available on Pro and above. This cannot be enabled on the current plan, and it is not a SQL migration. No application-side password check is represented as an equivalent substitute.

When the project is upgraded, enable it at **Authentication → Sign In / Providers → Email → Prevent use of leaked passwords**, save, and rerun the Auth/Security Advisor.

## Sign-off

Automated runtime checks and the database privilege/function review passed. The only confirmed unresolved warning is the plan-gated leaked-password protection setting. The anonymous-policy warning needs an advisor refresh because the live catalog checks show no anonymous table privileges on the sensitive tables inspected.
