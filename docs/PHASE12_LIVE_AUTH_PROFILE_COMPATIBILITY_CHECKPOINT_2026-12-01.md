# Phase 12 — Live Authentication & Profile Compatibility Checkpoint

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`
Scope: read-only review of recent Auth/PostgREST logs and current-main student account code. No production mutation.

## Executive summary

Recent production logs show that the Auth API is accepting requests, but they do **not** establish that the complete student onboarding flow works. During the returned log window:

| Auth endpoint / event | HTTP result | Count |
|---|---:|---:|
| `/signup` | 200 | 1 |
| `/token` | 200 | 18 |
| `/user` | 200 | 56 |
| `/recover` | 200 | 1 |
| `/token` refresh with missing/invalid refresh token | 400 | 2 |
| MFA factor verification with invalid TOTP | 422 | 2 |
| MFA factor enrollment with duplicate friendly name | 422 | 2 |

Counts are log-event counts, not unique users or a comprehensive availability/SLO measurement. No credentials, tokens, email addresses or user IDs are included here.

## Confirmed profile schema incompatibilities

Recent Postgres logs returned these missing-column errors:

| Missing column | Occurrences |
|---|---:|
| `profiles.avatar_path` | 18 |
| `profiles.college_email_verified` | 7 |
| `profiles.phone` | 4 |

The current-main `js/student-profile.js` selects these fields together with Phase 4 student profile attributes, then writes `phone`, `department`, `graduation_year`, `bio`, `avatar_path` and college selection. The live schema checkpoint still records only the eight legacy `profiles` columns. This mismatch explains why successful Auth requests can be followed by profile-load or profile-save failures.

The frontend should not silently suppress these errors or pretend that unsupported profile updates succeeded. The correct repair is to activate the verified Phase 4 schema and Auth trigger chain after migration provenance has been reconciled.

## Confirmed source-level flow

Current-main `js/student-auth.js`:
- Supports email/password signup and login.
- Supports Google OAuth through the PKCE callback.
- Preserves a same-origin `next` destination.
- Supports password recovery and callback session establishment.
- Routes Campus Board destinations through a student-profile and verification gate.

Current-main `js/student-profile.js`:
- Requires an authenticated, active student profile.
- Reads Phase 4 columns before rendering the profile.
- Provides college selection, college-email verification, manual review, profile editing and avatar upload.

These code paths require the Phase 4 database schema, verification RPCs, storage bucket/policies and `college-verification` Edge Function. Source presence alone does not mean those production dependencies are deployed.

## Interpretation and safe next actions

1. Treat the observed successful Auth HTTP responses as evidence that some Auth operations are functioning, not as end-to-end signup/profile success.
2. Resolve the legacy Auth signup trigger that still enforces college email domains at account-creation time. Account creation and campus verification must remain separate.
3. Recover exact hosted migration SQL provenance and reconcile the ledger before applying the Phase 4 migration chain.
4. Rehearse signup with both immediate-session and email-confirmation modes, password login, Google OAuth, recovery, profile provisioning, college verification and Campus Board access in an isolated production-like environment.
5. Recheck the missing-column error counts after schema activation; verify profile read/write and avatar flows with test accounts.
6. Investigate the two refresh-token errors as stale/invalid client sessions; do not revoke or modify unrelated sessions.
7. Make MFA enrollment idempotent in the UI by detecting an existing factor before attempting to enroll another factor with the same friendly name. Do not delete or replace existing authenticators as part of this audit.

## Safety

This was a read-only log/source audit. No Auth user, password, MFA factor, session, profile row, migration ledger, schema, grant, RLS policy, secret, Edge Function or production deployment was changed.

**Phase 12 status:** live Auth endpoint and profile-schema diagnostics completed. Student onboarding remains not end-to-end verified; Phase 11 migration provenance remains the production activation blocker.
