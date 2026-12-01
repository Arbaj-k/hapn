# Phase 19 — Student Avatar Storage Implementation

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Delivered source changes

### Storage migration

Added `supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql`.

It provisions the `profile-avatars` bucket as **public-read** because existing Hapn public student profiles and Campus Board cards use `getPublicUrl()` to display avatars. The bucket is limited to:
- 2 MiB maximum object size;
- JPEG, PNG and WebP MIME types.

Public read means anyone who has an avatar URL can view that image. It does not grant public upload, listing, update or delete access.

Write policies are restricted to authenticated users with an active `student` profile and a first path segment equal to their Auth user UUID. Filenames must be UUIDs with an allowed image extension. Update and delete additionally require Storage `owner_id` to match the current Auth user. The policies use separate INSERT, UPDATE and DELETE operations; there is no broad ALL policy and no public SELECT policy is added.

### Existing client upload contract

Reviewed `js/student-profile.js`:
- accepts JPEG/PNG/WebP;
- enforces 2 MiB client-side;
- generates a UUID filename under the user's UUID folder;
- uploads with `upsert: false`;
- updates `profiles.avatar_path`;
- removes the newly uploaded object if the profile update fails;
- attempts to remove the previous avatar after successful replacement;
- resolves the public URL using the existing bucket name.

The database-side bucket limits and RLS policies are the security boundary; browser validation is only user experience.

### Regression test

Added `tests/phase19-profile-avatar-storage.test.cjs` to assert bucket restrictions, student-only owner-scoped write policies and the client upload contract.

## Verification status

- Migration and test source files were fetched back from GitHub main after commit.
- Production read-only recheck confirms `profile-avatars` bucket and matching policies are still absent. This phase did not mutate production.
- GitHub workflow lookup returned no runs and combined status returned no statuses for the test commit. The test is committed but **not claimed as executed or passing**.
- The connected tools do not expose a local Supabase CLI shell, so the required `supabase migration new` generator step could not be run. The migration file was authored through the repository file API using the existing migration naming convention. Re-run the standard CLI migration validation in the repository CI/local environment before applying.
- No migration was applied, no Storage bucket was created in production, and no production file or profile row was changed.

## Deployment prerequisites

1. Reconcile the hosted migration ledger against historical SQL bodies before any production migration.
2. Validate this migration on a disposable staging clone, including owner A uploading, owner B attempting upload/update/delete, non-student rejection, oversized file rejection, MIME rejection, and public URL reads.
3. Confirm the public-avatar consent and moderation expectations: a public bucket makes every stored avatar retrievable by URL.
4. Apply only after the staging test and migration provenance checks pass.

**Phase 19 source implementation completed. Production activation and end-to-end Storage verification remain pending.**
