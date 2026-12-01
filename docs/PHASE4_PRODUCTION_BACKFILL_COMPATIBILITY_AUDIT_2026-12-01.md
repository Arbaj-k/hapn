# Phase 4 production backfill compatibility audit — 1 December 2026

This is a read-only production compatibility audit of the canonical Phase 4 base migration `20261130190000_phase4_college_verification_student_profiles.sql`. It does not authorize or perform migration activation.

## Fresh production facts

Read-only queries against the connected Hapn production project returned:

- `public.profiles` still has exactly the legacy eight columns: `user_id, email, full_name, role, college_id, is_active, created_at, updated_at`.
- `profiles.user_id` is the primary key and references `auth.users(id)`; `profiles.email` is NOT NULL but is not unique (the existing index is non-unique).
- The live role check allows only `super_admin` and `college_admin`; the live college-role check requires Super Admin to have no college and College Admin to have a college.
- There are 4 existing profiles, all admin profiles. The Phase 4 preflight previously identified 1 Super Admin and 3 College Admins.
- There are 10 Campus Board member rows; all 10 link to Auth users, all 10 member emails match the Auth email case-insensitively, all 10 belong to active colleges, and no duplicate member email was found.
- All 10 Campus Board users currently lack a profile. There are no other eligible non-anonymous Auth users missing profiles in the current preview, and no pending admin-invitation matches.
- The only live Auth-user trigger is `on_auth_user_created_campus_member`, currently calling the legacy `handle_campus_member_signup()`. That legacy function attempts to create a Campus Board membership only when the primary Auth email domain maps to an active college and raises an exception for an unapproved domain. The Phase 4 replacement intentionally changes this: ordinary confirmed Hapn accounts can receive a student profile without being treated as college-verified.
- `profiles` RLS is enabled. Existing policies allow authenticated self/super-admin reads and Super Admin management; there is no existing student self-update policy.
- The existing profile audit trigger `profiles_security_audit` calls `capture_admin_security_audit()`. Its audit insert permits a NULL `actor_user_id`, so migration-time profile inserts can be recorded with no end-user actor. This is an expected audit side effect to account for, not a NOT NULL blocker.

## Backfill simulation by counts (not executed)

Given the fresh counts and exact source predicates:

1. The Campus Board backfill selects 10 rows (each member has a matching Auth user and non-null member email), inserts them as `student`, and sets their existing verified college fields from the existing membership row.
2. The general non-anonymous Auth backfill selects 0 additional users in the latest preview.
3. The four existing admin profiles are not candidates for either insert and remain untouched.
4. Both inserts use `ON CONFLICT (user_id) DO NOTHING`; the primary key on `user_id` is the correct idempotency target.
5. All ten current Campus Board rows refer to active colleges, so the initial verified-member projection is consistent with the current active-college precondition.

This is a predicate/count preview, not an actual transaction replay. Re-run it immediately before any approved activation because Auth users, invitations, memberships, profiles and college active states can change.

## Compatibility conclusions

- The current role constraint is a hard prerequisite: the canonical migration must widen the role constraint to include `student` before inserting the ten student rows.
- The canonical migration adds `phone` and the other Phase 4 fields; do not patch only `profiles.phone` manually, because that would leave the role constraint, triggers, verification model and profile flow inconsistent.
- The current legacy Auth trigger's rejection of non-college email domains is a material behavior change. Replacing it with profile-only provisioning is intentional and required for separating Hapn account creation from college verification.
- The new trigger handles both Auth-user INSERT and the first transition to `email_confirmed_at`; the legacy trigger currently handles INSERT only. Trigger replacement must be applied atomically with the function body, as in the canonical migration.
- The Campus Board membership table has no foreign-key dependents in the current catalog query, so the Phase 4 college-change reset's deletion of a user's old membership does not have a currently declared FK cascade tree to other tables. Re-check application-level references and storage paths in staging; absence of FKs does not prove absence of app-level dependencies.
- The audit trigger will record each inserted profile as a profile insert; `actor_user_id` is nullable, so the migration's transaction is not blocked by the migration session lacking an Auth user. Confirm expected audit volume/retention in the staging rehearsal.

## Remaining gates

- No migration was applied and no production data changed.
- The exact historical hosted SQL provenance mismatch remains unresolved; this audit does not authorize `apply_migration`, `db push --include-all`, `migration repair`, or manual replay.
- No disposable restore/branch exists yet; creating a Supabase branch can incur hourly charges and has not been approved.
- Before activation, run the entire Phase 4 chain against an isolated production-like restore, including the follow-on finalization, request-status/cancellation, atomic verification rate-limit and public profile UUID migrations. Run the Phase 4 PostgreSQL fixture and browser/Auth smoke tests against that exact candidate.
- Immediately before any separately approved production activation, repeat the counts and predicates above, check pending admin invitations and all active-college membership mappings, then preserve a recoverable backup and execute only the reconciled reviewed plan.

No production schema, data, Auth configuration, migration ledger, Edge Function, storage policy or branch resource was changed in this audit.
