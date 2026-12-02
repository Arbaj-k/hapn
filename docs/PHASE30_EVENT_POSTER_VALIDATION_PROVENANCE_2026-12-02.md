# Phase 30 — Event Poster and Submission Validation Provenance
Date: 2 December 2026

## Scope

This pass narrows the remaining event-submission provenance gaps and checks whether the two later hosted repair names have exact source files in current main:

- `20261129132713 / fix_public_event_poster_upload_filename_policy`
- `20261129132746 / fix_event_submission_email_validation_constraint`

It also records the distinction between the original manual Storage bootstrap, later tracked policy hardening, and the current live-catalog evidence already captured in the 1 December read-only audit.

## Recovered original poster Storage bootstrap

Current repository file: `supabase/schema.sql`, blob SHA `bdb2a2719a8908975154542cc6fcbd9a445b0a85`.

The explicit Storage block:
- Upserts bucket `event-posters` as public.
- Sets a 5 MiB limit (`5242880` bytes).
- Allows `image/jpeg`, `image/png`, and `image/webp`.
- Creates public SELECT scoped to `bucket_id = 'event-posters'`.
- Creates authenticated INSERT/UPDATE/DELETE policies gated by `public.is_admin()`.

The README's bootstrap instructions say to run `supabase/schema.sql` and describe that file as creating the Storage bucket and policies. This supports the conclusion that the original bucket setup was part of the manual bootstrap workflow. It does **not** prove that this exact file body was submitted as hosted migration `20261018092242`.

The bootstrap script is broad and uses bucket upsert plus policy drop/create operations. It is not a forward-only migration and must not be replayed against production as a migration recovery shortcut.

## Later tracked poster policy hardening

- `20261112_multi_college_platform.sql` replaces generic admin poster writes with separate Super Admin and College Admin policies, constraining College Admin object paths to their assigned college folder.
- `20261020_admin_mfa_hardening.sql`, blob SHA `e3fdbccf59225e269e1ea0d5e0c4a462fe156838`, replaces generic event-poster upload/update/delete policies with `public.is_admin_mfa()`-gated policies.
- Phase 3 current-main source later adds AAL2 and live-session triggers for privileged event-poster writes. The activation audit says those Phase 3 database migrations are not production-applied.

These are distinct, later security layers. They do not identify the original hosted bootstrap SQL body.

## Submission validation and later fixes

### Browser-side validation evidence

- The earliest public form/client commits validate poster MIME type and size in the browser, use a UUID object name under `submissions/`, and insert a pending submission.
- Commit `9caea0442531f507dc534b82b955000fb21b5d36` adds a honeypot, minimum completion time, and client-side title/name/email checks.
- PR #131 merge `adb6a8866fbb8ae21ddb8cb7349b08bca157a76a` corrects the email regex, makes event dates/posters optional, validates submitter identity before upload, and cleans up orphaned uploaded posters on submission failure. Its migration `20261129090000_allow_undated_event_submissions.sql` only drops NOT NULL from `event_submissions.date`.

Client validation is not a substitute for database constraints and does not prove the body of either hosted validation repair row.

### Later database protections with recovered source

- `20261020_event_submission_rate_limit.sql` is the earlier tracked rate-limit migration. It limits same-email submissions to three per hour, but does not serialize concurrent requests.
- `20261201100000_phase_event_submission_rate_limit.sql` is a later hardened source: normalized/trimmed email, 254-character bound, transaction advisory lock, one-hour count, and an expression index. It remains a separate later migration source.
- `20261201110000_phase3_event_submission_review_mfa_guard.sql` adds AAL2 and live-session guards to UPDATE/DELETE moderation only; public/anonymous INSERT is deliberately unaffected. It depends on the Phase 3 helper functions.
- PR #180 is the merged lineage for these two 1 December security migrations. PR #172 was closed without merge and must not be used as the applied source.

## Exact source search result for the two hosted repair names

The current-main paths suggested by the hosted names are not present:

- `supabase/migrations/20261129132713_fix_public_event_poster_upload_filename_policy.sql` — not found.
- `supabase/migrations/20261129132746_fix_event_submission_email_validation_constraint.sql` — not found.

Current main's migration inventory and prior read-only audit contain no exact source files for these names. The live catalog snapshot records the effects currently present:
- Public poster INSERT is limited to the `submissions/` prefix, allowed image extensions, and UUID-shaped filenames.
- The event-submission table has an email-format/length constraint candidate, along with several other checks.
- Multiple overlapping constraints exist for registration links, descriptions, short descriptions, submitter names, and titles.

Those catalog facts establish current effects, not which migration introduced them, whether a repair replaced an earlier constraint, or the exact hosted SQL body. Preserve all overlapping constraints and policies; do not drop or rewrite them based on naming guesses.

## Updated provenance classification

| Hosted migration family | Classification |
|---|---|
| `event_submission_poster_uploads` | Original Storage bootstrap source recovered in repository schema.sql; README supports manual bootstrap use; exact hosted body/version attribution remains unproven. |
| `fix_public_event_poster_upload_filename_policy` | Current live effect documented; exact source SQL and hosted row attribution remain unrecovered. |
| `fix_event_submission_email_validation_constraint` | Current email constraint candidate documented; exact source SQL and hosted row attribution remain unrecovered. |
| `event_submissions_moderation` | Original table and moderation SQL body remains unrecovered. |
| `harden_event_submission_validation` / `harden_event_submission_rules_v2` | Original hosted bodies remain unrecovered; later client checks/rate limits are not substitutes. |
| PR #131 optional-date migration | Exact later source recovered; not an alias for the original validation rows. |
| PR #180 rate-limit/MFA migrations | Exact later source recovered; not aliases for the original validation rows. |

## Required evidence to close the remaining gaps

For the missing hosted SQL bodies, obtain an immutable artifact linking exact SQL bytes to the specific hosted version: SQL Editor history/export, deployment logs containing submitted SQL, the original migration directory/archive with its deployment commit, or a dated database backup/snapshot. Hash recovered bytes and compare full statements, predicates, grants, constraints, and transaction behavior.

## Safety

Documentation-only source/provenance work. No production SQL, migration ledger, schema, rows, Storage buckets/objects/policies, Auth, Edge Functions, secrets, Cloudflare settings, merge, or deployment changed. Do not replay `schema.sql`, use `db push --include-all`, repair migration history, or manually mark migrations applied.
