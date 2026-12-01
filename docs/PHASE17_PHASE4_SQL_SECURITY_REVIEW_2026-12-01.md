# Phase 17 — Phase 4 SQL Security Review & Public Identity Leak Fix

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`

## Executive result

A source-level security review found one concrete privacy issue in the Phase 4 migration sequence:

**The core student-profile migration created `public.public_profiles` with `profiles.user_id` as the public `id`, while the later follow-up migration replaced it with the opaque `profiles.public_id`.**

If the core migration were activated before the follow-up, anonymous/public callers could read stable Auth user UUIDs through the public profile view during that interval. This was inconsistent with the later privacy design and its own comments.

### Fix committed

The core migration no longer creates or grants the public profile view. It now explicitly documents that the public projection must only be created by the later opaque-public-ID migration. The follow-up migration remains the sole owner of the public view and selects `p.public_id as id`.

Regression checks were updated in:
- `tests/phase4-college-verification.test.cjs`
- `tests/public-student-profile.test.cjs`

The tests now assert that:
1. The core Phase 4 migration does not create `public_profiles`.
2. The public-ID follow-up creates the view.
3. The view uses `public_id`, not `user_id`.
4. Internal email, phone, roll number and other private fields are not selected.

Commits:
- Migration fix: `8c16e40d1760e6746a157ef6b1c8b25b0a817287`
- Phase 4 regression test: `c9fdf59c5ace66c1898a0a8511f121060963267b`
- Public profile regression test: `caf85dd95cf495e867647dc0a560f297109f9e9b`

GitHub returned no workflow runs for these commits. Tests were updated but are **not claimed as executed or passing** in CI.

## Additional source review findings

### Auth identity binding

The Edge Function validates the bearer token with Supabase Auth `getUser(bearer)`, rejects anonymous users, and passes the authenticated user's own ID to the service-only completion RPC. The browser cannot select another user's ID through the confirmation action. The RPC is not executable by `anon` or `authenticated`.

### Token issuance and consumption

- Token material is generated using cryptographic randomness.
- Only SHA-256 token hashes are stored.
- Token issuance checks selected college, active student profile, active college and active domain.
- Issuance is serialized per student and limited to three per hour.
- Confirmation checks the authenticated user's ID, token hash, expiry, one-time state, current college and currently active domain.
- The token row and profile are locked in a consistent order in the later atomic issuance migration.

### Manual review

- Students need a confirmed Hapn login email and an active selected college.
- Manual requests are private behind RPCs; direct Data API table privileges are revoked.
- Review requires a live AAL2 session and active College Admin/Super Admin role.
- College Admin review is scoped to the admin's college.
- A successful approval sets the verification fields and creates/updates the Campus Board membership projection.
- The partial unique index limits each student to one pending request.

### Profile and membership writes

- Student self-update is constrained by row ownership and student role.
- Protected verification and role fields are guarded by a trigger.
- Campus Board membership table direct writes are revoked from browser roles.
- Membership updates use a narrowly scoped RPC after checking the verified student profile and matching college.
- College changes reset verification and expire existing tokens.

## Remaining pre-activation review items

The source review is not a production certification. Before activation, still verify:
1. The exact source body and ordering of every migration against the historical hosted deployment baseline.
2. The live policies and grants that interact with the new profile UPDATE policy.
3. The effect of the legacy `profiles_security_audit` trigger and other existing triggers during profile backfill and verification.
4. Storage bucket/policy compatibility with the existing Storage configuration and public-avatar product decision.
5. Whether manual-verification request throttling remains correct under concurrent requests; the unique pending index prevents duplicate pending rows, but the count-based 24-hour limit should be tested under concurrency.
6. The complete PostgreSQL runtime test suite, browser flow tests and Edge Function typecheck.
7. Real signup, email verification, manual approval, college switching and profile privacy E2E in a non-production environment.

## Production disposition

No production schema, view, policy, grant, trigger, function, Auth factor, user row, profile row, token, storage bucket, secret, Edge Function, migration ledger or deployment was changed. This was a GitHub source/test correction only.

**Phase 17 source security review completed.** Production activation remains blocked on migration provenance and non-production end-to-end validation.
