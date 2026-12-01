# Phase 22 — Legacy Auth Trigger Replacement & Signup Compatibility

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Fresh production read-only verification

The current production `auth.users` trigger remains:
- `on_auth_user_created_campus_member` (AFTER INSERT)
- function: `public.handle_campus_member_signup()`

The live function still:
1. skips anonymous users;
2. skips users already present in `profiles` and pending admin invitations;
3. extracts the primary Auth email domain;
4. looks for an active matching `college_email_domains` row joined to an active college;
5. raises `This email domain is not approved for Campus Board` when no mapping exists;
6. inserts a `campus_members` row directly when the domain is approved.

This conflicts with the desired account model: any confirmed personal email may create a Hapn account; college verification is a separate subsequent action.

Current counts from the same read-only snapshot:
- 14 non-anonymous Auth users
- 10 without profile rows
- 4 admin profiles
- 0 student profiles
- missing `college_verification_tokens`, `college_verification_requests`, and `public_profiles`
- queried migration ledger rows include no Phase 4 core migration; the only row in the relevant timestamp family is `20261130213826 phase2_security_audit_and_feature_flags`

## Replacement migration behavior reviewed

The Phase 4 source migration replaces the same trigger function and trigger in one transaction. Its intended replacement:
- ignores anonymous users and users with no email;
- preserves pending admin-invitation handling;
- inserts a student profile idempotently with `ON CONFLICT (user_id) DO NOTHING`;
- does not query `college_email_domains`;
- does not insert a Campus Board membership before college verification;
- adds a confirmation-time trigger as a second idempotent provisioning path.

The migration also changes profile columns, role constraints, RLS, Campus Board RPC behavior, verification tables/tokens, and Storage. It is therefore not safe to extract and apply only its trigger section against the current eight-column production profile table.

## Work completed in this phase

1. Added `tests/phase22-legacy-auth-trigger-replacement.test.cjs` to assert the replacement trigger is not coupled to college-domain mapping and does not create unverified Campus Board membership.
2. Added `docs/phase22_legacy_auth_trigger_read_only_preflight.sql`, a SELECT-only inspection covering live trigger/function definitions, profile columns/constraints, user/profile counts, dependencies, domain mapping counts, and migration ledger evidence.
3. Reconfirmed the live production trigger and counts using read-only SQL.

## Verification and boundaries

- The new regression test is committed but has not been executed in a runtime; no passing-test claim is made.
- Files are committed and re-fetched from GitHub main.
- No Auth users, triggers, profiles, database schema, migration ledger, Edge Functions, Storage, secrets, or deployment were changed.
- No workflow run was returned for the report commit.
- Do not apply Phase 4 selectively, replace the trigger manually, or run migration repair until historical migration provenance is reconciled and the complete chain passes staging validation.

## Exit criteria for production activation

- Recover historical SQL/body provenance and reconcile the hosted migration ledger.
- Validate the full Phase 4 chain on a disposable staging clone with the legacy trigger present.
- Verify ordinary personal-email signup, Google OAuth signup, email confirmation, idempotent profile provisioning, pending admin invitation preservation, and preservation of all 4 admin profiles and 10 existing Campus Board memberships.
- Verify the new trigger never creates a campus membership before separate college verification.
- Schedule production activation only after the staging run and explicit production change approval.

**Phase 22 source-level compatibility and preflight work completed. The production legacy trigger remains active, so personal-email signup is not yet guaranteed to work for unmapped domains.**
