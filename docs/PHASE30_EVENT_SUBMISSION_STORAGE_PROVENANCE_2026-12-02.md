# Phase 30 — Event Submission and Poster Storage Provenance (2026-12-02)

## Scope

Read-only repository archaeology for the historical event-submission and poster-storage migrations:

- `20261018092215 event_submissions_moderation`
- `20261018092242 event_submission_poster_uploads`
- `20261019131753 harden_event_submission_validation`
- `20261019133145 harden_event_submission_rules_v2`
- `20261129132713 fix_public_event_poster_upload_filename_policy`
- `20261129132746 fix_event_submission_email_validation_constraint`

This report distinguishes repository bootstrap SQL, later migration source, UI/client evidence, and proof of the exact SQL body recorded in hosted migration history.

## New source evidence: original repository bootstrap

### `supabase/schema.sql`

Current-main file:
https://github.com/Arbaj-k/hapn/blob/main/supabase/schema.sql

Fetched blob SHA: `bdb2a2719a8908975154542cc6fcbd9a445b0a85`.

The file explicitly instructs the operator to run the complete script manually in Supabase Dashboard → SQL Editor. Its event-submission-related scope is not the same thing as a dedicated hosted migration body. The file contains:

- `public.events` and `public.admins` bootstrap DDL;
- `public.is_admin()`, grants, RLS and event/admin policies;
- `event-posters` Storage bucket upsert;
- public-read policy for poster objects;
- initial authenticated-admin insert, update and delete policies.

The bucket is configured public, with a 5 MiB size limit and MIME allowlist `image/jpeg`, `image/png`, `image/webp`. The initial object policies scope writes to `public.is_admin()`.

This is positive evidence that the repository's initial application setup provided a manual bootstrap route for the event-posters bucket and initial access policies. It is **not** an exact SQL-body attribution for hosted migration `20261018092242`; no evidence currently binds this file's exact bytes to that ledger version.

### README setup instructions

Current-main file:
https://github.com/Arbaj-k/hapn/blob/main/README.md

Fetched blob SHA: `f2406ca653dd59fbe9ea488a6f0e8b64753ef8d8`.

The README tells an operator to run `supabase/schema.sql` manually and says that this creates the tables, RLS policies and poster bucket. It separately documents the public bucket, 5 MB limit, JPG/PNG/WebP restrictions and admin-only upload/replace/delete behavior.

This corroborates the manual-bootstrap interpretation. It does not prove which SQL bytes, if any, were used for the hosted migration ledger row.

## Later source: policy evolution, not original bootstrap

### Multi-college platform migration

`supabase/migrations/20261112_multi_college_platform.sql`

Current-main blob SHA: `30f4dfc46cf8334c3615c3968a25c1fbbc4ec375`.

The recovered excerpt replaces poster write policies with role/college-scoped rules, including Super Admin access and College Admin access restricted to the admin's assigned college folder. This is later policy evolution; it is not the initial bucket-creation source and cannot be substituted for the October hosted migration bodies.

### Admin MFA hardening

`supabase/migrations/20261020_admin_mfa_hardening.sql`

The recovered source contains poster Storage policies gated by `public.is_admin_mfa()`. This is another later security layer, not evidence of the initial October migration body.

### Phase 3 forward hardening

Current Phase 3 migrations install AAL2 and live-session checks for event-poster Storage writes. These are later forward-only guards and depend on the Phase 3 helper-function chain. They must not be replayed or treated as historical aliases for the initial bucket migration.

## Hosted migration source status

| Hosted version/name | Evidence found | Classification |
|---|---|---|
| `20261018092215 event_submissions_moderation` | Early admin review UI/client usage; no exact original CREATE TABLE/policy SQL body recovered | Unresolved |
| `20261018092242 event_submission_poster_uploads` | Manual bootstrap SQL in `schema.sql` and README; no version-to-body binding | Bootstrap evidence found; hosted body unresolved |
| `20261019131753 harden_event_submission_validation` | PR #40 documents a later email rate-limit migration; client honeypot/time/name checks are not proof of this hosted body | Unresolved |
| `20261019133145 harden_event_submission_rules_v2` | Later policy/validation evolution found, but no exact hosted patch/body | Unresolved |
| `20261129132713 fix_public_event_poster_upload_filename_policy` | Later live-policy description says dedicated `submissions/` path and UUID filenames; exact source file/body not found | Effect-level evidence only |
| `20261129132746 fix_event_submission_email_validation_constraint` | A live email-format constraint candidate was previously observed; exact source/body and whether it created or repaired the check remain unproven | Effect-level evidence only |

## What this changes

The prior statement “no initial bucket/policy SQL was recovered” should be refined:

- Initial **repository bootstrap SQL** is now recovered in `supabase/schema.sql`.
- The README independently confirms that the file was intended to be run manually.
- The exact **hosted migration body** and its provenance remain unresolved.
- The original moderation table/policy DDL and original validation bodies remain unresolved.

This distinction avoids overstating what the new source proves.

## Required evidence to close the remaining gaps

For exact hosted-body attribution, obtain one of:

1. An immutable deployment artifact or CI artifact tied to the hosted migration version;
2. A SQL Editor export or operator archive containing the exact executed bytes and timestamp;
3. A database backup/log record that binds the migration version to its SQL body;
4. A commit/PR patch that explicitly records the hosted version and exact body, corroborated by an execution record.

For any candidate SQL body, preserve the raw bytes, compute SHA-256, and compare full SQL semantics—not only object names or resulting live effects.

## Safety decision

- Documentation-only branch and draft PR.
- No production SQL, schema, RLS, Storage, data, Auth, migration ledger, Edge Function, secret, Cloudflare resource or deployment changed.
- No migration was applied, repaired, reordered or replayed.
- Do not run `supabase db push`, `--include-all`, migration repair, SQL Editor replay or manual ledger edits based on this report.
- Existing constraints and policies must remain untouched until a reviewed forward migration is supported by complete provenance and explicit approval.
