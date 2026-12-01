# Phase 26 — Phase 4 Dependency & Security Preflight

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`  
Scope: Read-only production dependency/security inspection and a reusable SQL preflight. No DDL, DML, Auth setting, storage, migration-ledger, or deployment changes were made.

## Executive decision

**Phase 4 source chain is dependency-ready for a disposable staging validation exercise, but it is not approved for production application yet.** Production is still on the legacy profile schema and legacy Auth trigger. The migration's backfill preview has a clean and explainable mapping for the current 10 Campus Board members, but this does not replace running the complete chain against an isolated test database.

Supabase staging branch creation was not performed: it can incur recurring hourly charges. No user data was copied or modified.

## Fresh live production snapshot

### Accounts and backfill preview

| Check | Live result |
|---|---:|
| Non-anonymous Auth users | 14 |
| Existing profiles | 4 |
| Missing profiles | 10 |
| Existing Campus Board members | 10 |
| Existing Super Admin profiles | 1 |
| Existing College Admin profiles | 3 |
| Active colleges | 3 |
| Active college email-domain mappings | 3 |
| Campus members with active college-domain match | 10 |
| Campus members without active domain match | 0 |
| Campus members missing active college | 0 |
| Campus member email/domain mismatches | 0 |
| Campus members already represented by a profile | 0 |
| Campus member/admin role collisions in backfill preview | 0 |
| Residual unverified Auth backfill after the Campus Member pass | 0 |
| Pending admin-invitation exclusions | 0 |

The Phase 4 core migration first creates student profiles from existing Campus Board members and marks those rows as college-email verified, using their existing member email/domain and active college mapping. The live preview shows all 10 current members match an active mapped college domain. The second Auth-user pass is then expected to add no further profiles in this snapshot. This is a preview only; no rows were inserted.

Existing 4 admin profiles are not overwritten by the migration's `ON CONFLICT (user_id) DO NOTHING` logic. Current source explicitly skips pending, unexpired admin invitations.

### Current schema and Auth flow

- `public.profiles` still has the legacy eight columns only.
- Current `profiles_role_check` allows only `super_admin` and `college_admin`; it does not yet allow `student`.
- Current `profile_college_role_check` likewise has only the two legacy role branches.
- Student profile columns such as `phone`, `roll_number`, `college_email`, `college_email_verified`, `verified_campus_badge`, `campus_verified_at`, `verification_method`, `department`, `graduation_year`, `bio`, `avatar_path`, and `account_settings` are absent.
- Only the old `on_auth_user_created_campus_member` trigger is present on `auth.users`; it calls the domain-gating `handle_campus_member_signup()`.
- The new email-confirmation trigger is absent.
- `college_verification_tokens`, `college_verification_requests`, and `public.public_profiles` are absent.
- All inspected existing dependency tables (`profiles`, `campus_members`, `campus_member_private`, `colleges`, `college_email_domains`, `admin_invitations`, `admin_audit_log`, and `campus_posts`) have RLS enabled.
- The existing `profiles_security_audit` trigger is present and calls `capture_admin_security_audit()`.
- The `profile-avatars` Storage bucket is absent in the live bucket lookup. The Phase 4/19 avatar storage work is therefore not active in production.

### Security advisor snapshot

- Supabase Security Issues returned no critical findings.
- Warning findings include 4 anon-callable SECURITY DEFINER RPCs, 15 authenticated-callable SECURITY DEFINER RPCs, anonymous-access policy warnings across 28 affected resources (including cron and public tables), and leaked-password protection disabled.
- These are project-wide warnings, not all Phase 4 defects. Do not blanket-revoke RPC execute grants or anonymous policies: some are intentional public previews/forms or authenticated business RPCs. Review each function's body, caller model, and policy before changing it.
- Current Phase 4 source uses fixed empty search paths for privileged functions, revokes direct browser access to private verification tables, and routes sensitive verification queue operations through narrowly scoped RPCs. The full live security posture must be rechecked after staging, including default function EXECUTE grants and view security mode.

## Phase 4 migration dependency assessment

| Dependency | Live status | Phase 4 expectation | Gate |
|---|---|---|---|
| `profiles` base table, PK/FK | Present | Existing row identity preserved | Pass |
| `campus_members` + user/college mapping | Present; 10 rows | Existing membership projected to student profiles | Pass for current snapshot |
| `campus_member_private` | Present | Existing private membership details retained/reset on college switch | Pass |
| `colleges` | Present; 3 active | Active college validation | Pass |
| `college_email_domains` | Present; 3 active | Revalidate student college-email domain | Pass for current snapshot |
| `admin_invitations` | Present | Preserve pending admin invitation flow | Pass |
| Profile audit trigger/function | Present | Must coexist with backfill and admin preservation | Requires staging audit attribution |
| Verification tokens/requests | Absent | Created by core migration | Expected to be created |
| Public opaque-ID view | Absent | Created by final follow-up migration | Expected to be created |
| Profile avatar bucket | Absent | Phase 4/19 storage policies | Separate activation/dependency review |
| Student role/columns | Absent | Added by core migration | Expected schema change |

## Staging validation package

A read-only SQL script has been committed at:

`docs/phase26_phase4_dependency_security_preflight_read_only.sql`

It reports:
1. Existing-member and residual Auth-user backfill preview.
2. Current profile columns, constraints, and RLS status.
3. Required dependency objects and Phase 4 verification object existence.
4. Current Auth user triggers and their function bodies.
5. Profile policies and effective grants.
6. Profile/Campus Member triggers and SECURITY DEFINER function ACL posture.
7. Avatar bucket readiness.
8. Before/after account and profile counts.

The script contains SELECT statements only. It does not apply migrations, create temp objects, or alter data.

### Required isolated staging test cases

1. Apply all five current Phase 4 migrations in timestamp order to a disposable database built from a representative schema/fixture. Do not use the incomplete production ledger as a reason to skip historical dependency resolution.
2. Confirm the migration chain is atomic and that all five migration versions complete successfully.
3. Confirm 10 existing Campus Board users receive exactly one student profile each, with mapped college email verification preserved only for the 10 validated member rows.
4. Confirm the 4 existing admin profiles retain their role, college, active state, email, and identity.
5. Confirm a fresh personal-email signup creates a student profile without requiring a college-domain match.
6. Confirm email-confirmation does not duplicate profiles.
7. Confirm a pending admin invitation is not converted into a student profile.
8. Confirm profile creation is idempotent under concurrent/retried Auth events.
9. Confirm student self-update cannot change role, active state, primary Auth email, college verification fields, or another user's profile.
10. Confirm college switching invalidates old verification tokens/requests and removes the previous Campus Board membership/private contact projection.
11. Confirm email tokens are hashed, single-use, user-bound, college-bound, rate-limited, and expire.
12. Confirm manual verification queue/review requires the expected college scope and live AAL2 session.
13. Confirm Campus Board membership is created only after verified student status and an active college.
14. Confirm the public student view exposes opaque public IDs, not Auth user UUIDs or private contact details.
15. Confirm existing profile audit trigger behavior, audit actor attribution, grants, RLS, and function EXECUTE privileges.
16. Run negative tests for anon, unverified, inactive, wrong-college, and non-admin actors.
17. Run backup/restore or rollback rehearsal on staging and compare row counts, constraints, triggers, policies, and grants.

Supabase's current deployment guidance recommends separate development/staging/production environments; its branching guide notes that preview branches are isolated and incur branch resources. See the current docs: [Deployment & Branching](https://supabase.com/docs/guides/deployment), [Branching](https://supabase.com/docs/guides/deployment/branching), [Database migration workflow](https://supabase.com/docs/guides/deployment/database-migrations), [Testing overview](https://supabase.com/docs/guides/local-development/testing/overview), [RLS guidance](https://supabase.com/docs/guides/database/postgres/row-level-security), and [Advisors](https://supabase.com/docs/guides/observability/advisors).

## Remaining blockers before production

1. Historical applied-body provenance from Phase 25 is unresolved.
2. No isolated staging environment exists; branch creation has not been authorized due possible recurring cost.
3. The full five-migration chain has not been executed in a staging database.
4. No browser/Auth end-to-end tests have yet verified fresh personal-email signup, Google OAuth, email confirmation, idempotent profile provisioning, and Campus Board gating against the migrated schema.
5. The profile avatar bucket is absent; storage activation should be separately validated rather than assumed.
6. The project-wide Supabase security warnings need targeted review; do not bulk-change them as part of the student-profile migration.

## Phase 26 decision

**Read-only preflight complete. Staging package prepared. Production activation remains blocked.**

No production migration, ledger repair, profile backfill, Auth trigger replacement, storage bucket creation, Auth setting change, or Edge Function deployment was performed.
