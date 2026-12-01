# Phase 20 — Student Profile End-to-End Compatibility

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Live production snapshot

Read-only catalog inspection found:
- `profiles` contains only the legacy eight columns: `user_id,email,full_name,role,college_id,is_active,created_at,updated_at`.
- Four profile rows exist; all four are admins. There are zero student profile rows.
- Ten non-anonymous Auth users currently have no profile row.
- Phase 4 verification tables and public profile view are absent.
- The ledger contains only one row matching the queried Phase 4 timestamp families: `20261130213826 phase2_security_audit_and_feature_flags`. No Phase 4 core migration rows are present.

These results mean the full student onboarding path cannot complete in production yet. The existing student profile page previously selected optional Phase 4 columns in one query, so a legacy schema returned a missing-column error before it could explain the actual provisioning gap.

## Source changes

Updated `js/student-profile.js`:
1. Load core profile fields separately from Phase 4 optional fields.
2. If the optional-field query returns PostgreSQL undefined-column error `42703`, render a controlled legacy-schema state rather than failing the entire profile page.
3. Explicitly identify a missing profile row as `PROFILE_PROVISIONING_PENDING`; do not attempt client-side profile creation or role assignment.
4. In legacy-schema mode, disable college verification, avatar upload and fields whose columns are absent.
5. Permit only the basic full-name update payload in the legacy fallback. Other fields are not silently discarded; the UI explains they are unavailable until the database update is activated.
6. Keep the full Phase 4 behavior when all expected columns exist.

Added `tests/phase20-student-profile-legacy-schema.test.cjs` to cover the split core/optional queries, explicit missing-profile state, undefined-column fallback, safe limited update payload, and disabled unavailable features.

## Safety and verification

- No production database writes, migrations, Auth changes, Storage changes, or deployments were performed.
- Student profiles are not created from browser code. Provisioning remains server/migration-owned to preserve admin role separation and idempotency.
- Source and test files were committed and fetched back from GitHub main.
- GitHub workflow execution has not been verified; tests are not claimed passing.
- The legacy production schema still has no student rows and no Phase 4 verification tables. Therefore this phase is a compatibility improvement, not a claim that student signup/verification is now fully working in production.

## Remaining blockers

1. Reconcile historical migration SQL and hosted ledger provenance.
2. Validate Phase 4 migrations on a disposable staging clone.
3. Confirm 10-user profile backfill preserves the 4 admin profiles and the 10 existing Campus Board memberships.
4. Test email-confirmation trigger, student profile update RLS, college switching/reset, email verification, manual review, and Campus Board activation end-to-end.
5. Activate the reconciled database migrations and Edge Function only after staging validation and explicit production change approval.

**Phase 20 source compatibility work completed; production end-to-end onboarding remains blocked by unapplied Phase 4 database prerequisites.**
