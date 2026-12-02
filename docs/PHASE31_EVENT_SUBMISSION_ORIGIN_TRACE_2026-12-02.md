# Phase 31 — Event Submission Origin and Moderation Trace (2026-12-02)

## Scope

Trace the earliest recoverable repository history for the event-submission feature and distinguish:
- the first client/admin references to the backend;
- later, exactly recovered SQL migrations;
- later schema and policy evolution;
- hosted migration rows whose original SQL body remains unproven.

This is repository archaeology only.

## Earliest evidence

### Admin review page — commit `1ac16eee372da17d8999629bb1beeabf2c9ea64e`

Commit:
https://github.com/Arbaj-k/hapn/commit/1ac16eee372da17d8999629bb1beeabf2c9ea64e

Title: `Add admin event submissions review page`.

The patch adds `admin/submissions.html` only. The page already queries `public.event_submissions`, lists submissions, and offers Approve & publish / Reject actions. The patch contains no CREATE TABLE, RLS, Storage bucket or validation SQL.

This proves the admin UI expected the backend table to exist by that commit; it does not recover the table's creation SQL.

### First recoverable spam-protection migration — PR #40 merge commit

Commit:
https://github.com/Arbaj-k/hapn/commit/0021ae1b750fb8d3a8bfdf1a2a2a846db00cf201

Parent feature commit:
https://github.com/Arbaj-k/hapn/commit/5c9730fc8e5e4c3c238b3bfb720850fcfbe59167

The exact tracked SQL file is `supabase/migrations/20261020_event_submission_rate_limit.sql`. It:
- creates SECURITY DEFINER trigger function `public.limit_event_submission_rate()` with empty search_path;
- counts recent submissions for the same case-insensitive submitter email within one hour;
- rejects at three prior submissions with a `P0001` exception;
- installs a BEFORE INSERT trigger on `public.event_submissions`;
- creates an expression index on lower(submitter_email) and created_at.

The same PR adds a client honeypot and minimum 2.5-second completion-time check. Those browser checks are not substitutes for server-side controls.

This SQL is an exact source for the later rate-limit feature. It is **not** the original SQL body for hosted migration `harden_event_submission_validation` unless a separate version-to-body execution record establishes that mapping. The PR's tracked filename/version is `20261020`, and the hosted historical name is a different version/name.

## Poster upload and submission client evidence

### PR #40 client

The recovered merge patch shows the public form uploading posters into `event-posters` under `submissions/<UUID>.<verified-extension>`, with extension selected from the accepted MIME type. It then inserts a pending row into `public.event_submissions`.

This is client behavior evidence. It is not Storage bucket creation or RLS policy SQL.

### Commit `adb6a8866fbb8ae21ddb8cb7349b08bca157a76a` — PR #131

Commit:
https://github.com/Arbaj-k/hapn/commit/adb6a8866fbb8ae21ddb8cb7349b08bca157a76a

Title: `Fix event submission with optional dates and posters (#131)`.

This patch updates client-side date validation, validates submitter identity before upload, retains UUID poster paths under `submissions/`, cleans up an uploaded poster if row insertion fails, and improves user-facing errors. Its only SQL migration is `20261129090000_allow_undated_event_submissions.sql`, which drops NOT NULL from `event_submissions.date`.

This is a later forward change, not the original poster-upload provisioning migration.

### College and role-scoped evolution

- Commit `6e060a0d1f075165bf7d7bcea8e8e4ce157156fc` adds the selected college ID to new event submissions in the browser client.
- Current migration `20261129000100_scope_event_submissions_to_college_admins.sql` adds college association and college/status index and replaces broad review access with college-scoped role checks.
- Current migration `20261119001600_scope_event_submission_moderation_to_super_admin.sql` restricts platform-wide moderation to active Super Admins.
- Phase 3 migration `20261201110000_phase3_event_submission_review_mfa_guard.sql` protects moderation UPDATE/DELETE with AAL2 and live-session checks. It deliberately does not block public INSERT.
- Current event-poster Storage writes receive later AAL2 and live-session triggers in Phase 3 migrations.

These sources document later evolution; they do not reconstruct the original October table/policy SQL.

## Provenance matrix

| Hosted ledger entry | Current evidence | Status |
|---|---|---|
| `20261018092215 event_submissions_moderation` | Admin review UI commit proves the table existed/was expected, but patch has no DDL or RLS | Original SQL unresolved |
| `20261018092242 event_submission_poster_uploads` | `schema.sql` manual bootstrap and README document bucket/policies; PR #40 client uses the bucket | Bootstrap and client evidence; hosted body unresolved |
| `20261019131753 harden_event_submission_validation` | PR #40's later `20261020_event_submission_rate_limit.sql` is exactly recovered, but its hosted-version mapping is not established | Candidate related feature, not exact alias |
| `20261019133145 harden_event_submission_rules_v2` | Later role-scope, validation, and moderation sources exist; no exact original patch/body mapping | Original hosted body unresolved |
| `20261129132713 fix_public_event_poster_upload_filename_policy` | Client uses UUID filenames in `submissions/`; read-only live audit recorded a dedicated path policy | Effect/client evidence; exact hosted SQL unresolved |
| `20261129132746 fix_event_submission_email_validation_constraint` | Client validates email; live audit recorded an email constraint candidate | Exact hosted SQL unresolved |

## Corrections to earlier conclusions

1. The earliest admin review page is not a schema migration; it is HTML only.
2. PR #40 provides a real, exact later server-side rate-limit migration and browser spam-friction changes. It should be recorded as a recovered source artifact, not mislabelled as the exact SQL body for the earlier hosted validation row.
3. The original table DDL and initial moderation RLS policy remain unrecovered.
4. Poster upload client behavior, manual bootstrap SQL, and hosted Storage migration provenance are three separate evidence classes.

## Closure requirements

To map any original hosted row to exact SQL, obtain an immutable SQL export/deployment artifact or execution record tied to that hosted version. Preserve raw bytes, compute SHA-256, and compare full SQL semantics. A matching table, policy name, live effect, client path or later migration is not enough.

## Safety

- Documentation-only branch and draft PR.
- No production SQL, data, RLS, Storage, Auth, migration ledger, Edge Function, secrets, Cloudflare resources or deployment changed.
- No migrations were applied, repaired, reordered or replayed.
- Do not use `supabase db push`, `--include-all`, migration repair, SQL Editor replay or manual ledger edits based on this report.
- No merge performed.
