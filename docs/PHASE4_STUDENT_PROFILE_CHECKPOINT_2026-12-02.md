# Phase 4 — Student Profile and Campus Identity Checkpoint

Date: 2026-12-02
Repository: `Arbaj-k/hapn`
Branch: `docs/dec1-live-privilege-checkpoint`
PR: #228 (open; not merged)

## Scope reviewed

Reviewed the Phase 4 profile provisioning migration, verification finalization/cancellation/rate-limit follow-ups, opaque public student ID migration, profile UI, verification browser flow, static tests and PostgreSQL fixture.

## Existing implementation

- One profile per Auth UUID, idempotent backfill via `ON CONFLICT (user_id) DO NOTHING`.
- Existing admin roles are preserved; the student role is added separately.
- Existing Campus Board members are backfilled with their previously verified college identity.
- Normal non-anonymous Auth accounts can receive ordinary student profiles without automatic college verification.
- Protected profile fields (role, active status, login email, college verification, roll number and opaque public ID) are guarded against student self-update.
- College changes clear verification, consume outstanding tokens, cancel pending manual-review requests and remove old Campus Board membership/private contact rows.
- Student profile UI supports private profile editing, avatar upload, college selection, email verification and manual review status.
- Public profile projection uses an opaque `public_id`; Campus Board post projection uses that opaque ID rather than the Auth UUID.
- Avatar bucket is public-read, while upload/update/delete are restricted to the authenticated owner's UUID folder and supported image types/size.

## Security issue found and fixed in source

The base profile migration originally created and granted the public profile view using `profiles.user_id` as its public ID. The later follow-up migration replaced that ID with opaque `public_id`, but a partial rollout between those migrations could expose internal Auth UUIDs to anonymous readers.

The base migration now deliberately defers creating/granting `public_profiles` until the follow-up migration has added opaque public IDs. The static test now asserts that the base migration does not create the view and checks the safe projection in the opaque-ID migration.

Commits:
- `59fd25cfda18444fd2cb22649fbc1fe106174e56` — defer public profile view
- `59cbfdac9c118aed8d7764e3ee6265e83ad8f8a3` — regression assertion

## Production state and blockers

- Production profile table remains on its legacy eight-column schema; Phase 4 profile columns are not installed.
- Verification token/request tables and required RPCs are absent in production.
- Hosted migration ledger provenance mismatch remains unresolved. Do not push, repair, replay or mark migrations applied until exact hosted SQL provenance is reconciled.
- No production migration, data, Auth setting, storage policy or Edge Function was changed.
- The browser smoke tests use mocked Supabase; no CI result was available for these commits, and the PostgreSQL fixture has not been run against a disposable production-like database.
- No staging branch was created; Supabase branch creation may incur cost and has not been approved.

## Activation decision

Phase 4 source and profile-security work is substantially implemented, but Phase 4 is **not production-complete**. Before activation, reconcile migration history, run the complete ordered chain on an isolated restore, run PostgreSQL and real Auth/browser tests, repeat the backfill preflight, and obtain explicit production deployment approval.
