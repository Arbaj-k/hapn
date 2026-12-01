# Phase 21 — Signup-to-Campus Integration Audit

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Live read-only findings

The latest production query confirms:
- 14 non-anonymous Auth users; all 14 have confirmed login email.
- 4 profile rows, all admin profiles; 10 Auth users have no profile.
- Only 3 active college email-domain mappings across 3 active colleges.
- The `auth.users` AFTER INSERT trigger still invokes the legacy `public.handle_campus_member_signup()`.
- That live function rejects a non-anonymous Auth signup if the user's primary login email domain is not in `college_email_domains`, unless a profile or pending admin invitation already exists. Its exception is `This email domain is not approved for Campus Board`.
- Production still has no `college_verification_tokens`, `college_verification_requests`, or `public_profiles`.

## Critical signup finding

The current signup UI allows a user to sign up with an ordinary personal email, and the intended Phase 4 design explicitly separates Hapn account creation from college verification. However, the legacy production Auth trigger still requires an approved college domain during Auth user insertion. This is a transaction-time compatibility conflict: the frontend may show signup as generally available, while the database trigger can reject signup for an unmapped primary email domain.

The Phase 4 migration source replaces that trigger with profile-first provisioning and does not require the primary Hapn login email to be a college email. But the migration is not active in production. Do not change the live trigger manually or run a selective migration while migration provenance remains unresolved.

## End-to-end flow review

1. **Signup:** `js/student-auth.js` calls Supabase Auth signup and asks the user to confirm their login email. It does not create a student profile in browser code.
2. **Profile provisioning:** the Phase 4 migration owns idempotent profile provisioning. Existing production users still lack their student profile rows.
3. **College selection:** the profile's `college_id` is intended to be the account-level selection. The shared local college preference is only a device preference; it is not authoritative proof of campus affiliation.
4. **College verification:** the Edge Function checks the authenticated user, selected college, active domain mapping, and server-issued token. Production tables/RPCs and the function activation are still missing.
5. **Campus Board:** `/connect/` requires an active student profile, a selected college and verified college email, then calls `ensure_campus_member()`. The Board also ensures membership before loading the member context. Production cannot satisfy the new Phase 4 path until its database prerequisites are activated.

## Source corrections included

A re-check found the earlier Phase 20 compatibility edit had not fully changed the profile save handler. Corrected `js/student-profile.js` in commit `bcec4363b7da5771a76f6d2088ef0477ae965902`:
- legacy mode now sends only the supported `full_name` field;
- optional profile fields are not silently sent against the eight-column legacy table;
- avatar upload is explicitly blocked in legacy mode;
- the page explains that additional fields and college verification are waiting for database activation.

Added `tests/phase21-auth-to-campus-integration.test.cjs` to assert the intended signup, profile provisioning, college verification and Campus Board gates, plus the Phase 4 trigger replacement behavior.

## Verification and boundaries

- Production checks were SELECT-only.
- No Auth user, trigger, profile, college mapping, migration ledger, Storage object, Edge Function, secret, or deployment was changed.
- Source/test/report files are committed and fetched back from GitHub main.
- No CI workflow run was returned for the report commit; the new test is not claimed passing.
- No full browser E2E signup was run.

## Required activation sequence

1. Recover and reconcile historical migration SQL/body provenance against the hosted ledger.
2. Validate the complete Phase 4 migration chain on a disposable staging clone, including legacy-trigger replacement and preservation of 4 admin profiles and 10 existing Campus Board members.
3. Test ordinary personal-email signup, email confirmation, idempotent profile creation, college selection changes, verification email/manual review, and Campus Board gating.
4. Only then schedule the production database and Edge Function activation with explicit production change approval.

**Phase 21 audit and safe source correction completed. Production signup-to-campus onboarding is not yet fully operational because the legacy Auth trigger and Phase 4 schema remain incompatible.**
