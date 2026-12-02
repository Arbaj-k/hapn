# Hapn Phase 4 / Phase 8 dependency and RLS audit — 2026-12-02

## Scope and safety

Read-only inspection of the production Supabase catalog for project `xeablvxtlxdwuiiawsgq`, plus review of the Phase 4 and Phase 8 migration SQL in `main`.

No production DDL, DML, migration-ledger changes, storage writes, or policy changes were executed.

## Production facts verified

- `public.profiles` currently contains 4 admin rows: 3 `college_admin` rows with a college and 1 `super_admin` row without a college. No student profile rows exist yet.
- `public.campus_members` contains 10 rows; 0 currently have a matching `public.profiles` row.
- Existing `profiles`, `campus_members`, `campus_member_private`, and `events` tables have RLS enabled.
- Existing profile policies include self/super-admin read and super-admin management. Existing event policies restrict college-admin writes to their college and require AAL2; super-admin event writes also require AAL2.
- Existing Campus Board policies include own-member read, own-private-contact management, and approved-connection contact reads.
- Required Phase 4 dependencies were found: `campus_members` columns used by the migration, `campus_member_private` columns, `college_email_domains` columns, `admin_invitations` fields, and Auth user/session fields including `email_confirmed_at`, `is_anonymous`, `raw_user_meta_data`, `sessions.aal`, and `sessions.not_after`.
- The `profile-avatars` Storage bucket is currently absent; Phase 4 migration creates/configures it.
- Target Phase 4/8 objects remain absent at the time of the read-only check: `college_verification_requests`, `college_verification_tokens`, `event_registrations`, and `public_profiles`.

## Migration review

### Phase 4

Reviewed:
- `20261130213827_phase4_college_verification_student_profiles.sql`
- `20261130213828_phase4_finalize_student_verification.sql`
- `20261130213829_phase4_verification_request_cancellation_status.sql`
- `20261130220000_phase4_atomic_email_verification_rate_limit.sql`

Compatibility points:
- The role constraints are deliberately replaced to admit `student` while preserving the super-admin/college-admin role and college-ID rules.
- The Campus Board backfill uses `ON CONFLICT (user_id) DO NOTHING`, so existing admin profile rows are not overwritten.
- Existing Campus Board members are backfilled as verified students, consistent with their existing membership rows.
- Direct client writes to `campus_members` are revoked by the migration; the documented SECURITY DEFINER RPCs maintain membership and private-contact data.
- Manual verification review checks a live AAL2 session and scopes college admins to their own college.
- Verification token issuance is restricted to `service_role`; token completion is also restricted to `service_role`.
- The follow-up cancellation migration changes automatic closure from `rejected` to `cancelled`, distinguishing system closure from an admin decision.
- The final atomic token migration locks the user/profile before token issuance and rechecks the token/profile during completion.

### Phase 8

Reviewed:
- `20261130290000_phase8_event_registration.sql`

Compatibility points:
- Existing events default to `registration_mode='external'`, preserving organiser-link registration until explicitly changed.
- Internal registration checks active, verified student status, active college, event visibility, published status, event start, and optional deadline.
- Event row locking serializes seat allocation; unique `(event_id,user_id)` prevents duplicate history rows.
- Registration history is protected from event deletion with `ON DELETE RESTRICT`.
- Student reads are scoped to their own registration rows; the college roster RPC requires a live AAL2 College Admin session and matching college.

## Runtime test status

The Phase 8 PostgreSQL runtime test was expanded in commit `bf4718ba0a4f7f1a70eab7c882406e773d2defdc` to cover:
- `my_event_registrations()` own-record visibility;
- rejection when a student attempts to cancel another student's registration;
- re-registration after cancellation;
- already-started events and events missing a start date.

The workflow is present, but no matching GitHub Actions run was returned for this commit. These additions are committed, not yet runtime-verified.

## Remaining gates

1. Run the Phase 8 PostgreSQL runtime workflow and inspect its job logs.
2. Complete a disposable PostgreSQL runtime test for Phase 4 (including migration order, existing admin preservation, Campus Board member backfill, profile guards, AAL2 review scoping, and token lifecycle).
3. Reconcile the hosted migration ledger against the repository migration files before any production migration push.
4. Obtain and verify a full production backup/restore path before activation. CSV exports are not a full database backup.

**Decision: production activation remains BLOCKED.** The read-only dependency review found the referenced Phase 4 prerequisites, but it is not a substitute for the Phase 4 runtime test, migration-history reconciliation, or verified full backup/restore.
