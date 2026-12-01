# Phase 15 — Legacy Auth Trigger & Student Provisioning Compatibility Audit

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`

## Executive finding

**The live Auth signup trigger is still running the legacy Campus Board domain-gate implementation.** It rejects a non-anonymous Auth signup unless the primary login email domain is present in the active college-domain allowlist. This conflicts with the current Phase 4 source design, where a normal Hapn account may sign up with a personal email and complete college verification separately.

This is a concrete production compatibility blocker, not merely a missing UI field.

## Live database evidence (read-only)

The current production trigger is:

- Table: `auth.users`
- Trigger: `on_auth_user_created_campus_member`
- Timing: `AFTER INSERT`
- Function: `public.handle_campus_member_signup()`

The live function:
1. Skips anonymous accounts.
2. Skips accounts already present in `profiles` and pending admin invitations.
3. Extracts the domain from `auth.users.email`.
4. Requires a matching active row in `college_email_domains` joined to an active college.
5. Raises `This email domain is not approved for Campus Board` when no mapping exists.
6. Inserts a `campus_members` row for an accepted college-domain account.

The live trigger is insert-only; there is no live `on_auth_user_email_confirmed_campus_member` trigger in the inspected trigger result.

A fresh aggregate query returned:

| Live metric | Count |
|---|---:|
| Non-anonymous Auth users | 14 |
| Confirmed non-anonymous Auth users | 14 |
| Existing profiles | 4 |
| Campus Board members | 10 |
| Non-anonymous users without a profile | 10 |
| Phase 4 migration ledger rows (the two core Phase 4 versions) | 0 |

These counts are aggregate only; no email addresses or user identifiers are included. The 4 existing profiles are the already-known admin profile set. The 10 missing profiles correspond to the Campus Board population identified in earlier audits.

## Current source behavior

The current Phase 4 migration `20261130190000_phase4_college_verification_student_profiles.sql` replaces the same function with a profile-first, guest-safe implementation:

- Anonymous accounts are skipped.
- Missing email is skipped.
- Existing non-student/inactive profiles and pending admin invitations are preserved.
- A normal non-anonymous account receives an idempotent student profile using `ON CONFLICT (user_id) DO NOTHING`.
- A confirmed Hapn login email does not automatically confer college verification.
- College verification remains a separate approved-domain email or manual College Admin review flow.
- A second Auth trigger handles the transition when an existing user confirms their email.

The follow-up `20261130200000_phase4_finalize_student_verification.sql` closes stale verification tokens and pending manual requests after verification succeeds.

The production migration ledger currently has **zero rows** for these two core Phase 4 migrations. The live function definition also remains the old domain-gate body. Therefore the newer source has not been activated in the inspected production database.

## Risk / user impact

- Personal-email signups can fail at the database Auth trigger before the user can reach the separate college-verification journey.
- Existing 10 Campus Board members still lack centralized student profile rows.
- The profile UI expects Phase 4 columns (including `phone`, `avatar_path`, and `college_email_verified`) which are absent from the live legacy profile table, as established in Phase 12.
- Simply editing the frontend to suppress missing-column errors would conceal the schema mismatch and would not fix the Auth trigger rejection.

## Safe remediation order

1. Reconcile historical migration bodies and establish the correct production migration baseline. Do not infer safety from migration names alone.
2. Prepare a reviewed forward migration that safely replaces the live trigger function and adds the email-confirmation trigger, preserving admin invitation and existing admin profile behavior.
3. Validate all Phase 4 schema, constraints, RLS, storage and RPC dependencies against the live database before activation.
4. Only after the migration baseline is proven, apply the complete dependency chain in a controlled, approved deployment.
5. Backfill the 10 existing Campus Board members idempotently, preserving the 4 admin profiles; verify row counts and role constraints.
6. Run real signup tests with (a) a personal email, (b) an approved college email, (c) an unapproved college email followed by separate college verification, and (d) an admin invitation. Confirm Auth user creation, profile provisioning, email confirmation, and Campus Board gating.
7. Verify that college verification cannot be bypassed by changing profile fields or supplying browser-controlled identity values.

## Disposition

No production database, Auth user, trigger, function, migration ledger, profile, membership, secret, Edge Function or deployment was changed. No backfill was run. The current source migration was inspected only.

**Phase 15 audit completed.** The primary-email-domain signup blocker is now precisely identified. Production remediation remains gated by migration provenance and the missing Phase 4 schema dependencies.
