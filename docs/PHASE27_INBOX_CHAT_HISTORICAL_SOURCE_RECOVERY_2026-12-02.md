# Phase 27 — Inbox and Anonymous Chat Historical Source Recovery

Date: 2026-12-02  
Repository: `Arbaj-k/hapn`  
Scope: Git history/source comparison for selected hosted migration rows. No Supabase production mutation.

## Executive result

Phase 27 recovered a historical public Hapn Inbox rate-limit SQL body from Git history and compared it with the later current-main implementation.

The recovered commit is:

- Commit: `f26d2ab7a8b77d2b8d807c289a6bd74df01d9d46`
- Title: `Rate limit public Hapn Inbox submissions`
- URL: https://github.com/Arbaj-k/hapn/commit/f26d2ab7a8b77d2b8d807c289a6bd74df01d9d46
- Diff: adds a 24-line SQL definition of `public.submit_hapn_inbox(...)`.
- Candidate hosted ledger row: `20261126112345 rate_limit_public_hapn_inbox_submissions`.

This is a **historical source candidate**, not proof that the exact body was executed for that hosted version. The commit-to-hosted-version deployment link and an immutable applied-body checksum are not available in the evidence reviewed.

## 1. Recovered Inbox rate-limit source

The recovered SQL adds a per-email throttle to the public Inbox submission RPC:

- Counts submissions from the normalized email address during the preceding hour.
- Rejects the next submission once the count reaches five.
- Keeps the RPC SECURITY DEFINER with an empty search_path.
- Validates first/last name, email, optional phone, message length, allowed source types, and active college.
- Keeps execution available to anon and authenticated callers while revoking default PUBLIC execution.
- Inserts into the Inbox only after validation and throttle checks.

The hosted ledger contains the candidate row `20261126112345 rate_limit_public_hapn_inbox_submissions`. Its name and SQL purpose align with the recovered commit, but no deployment log, SQL Editor export, or hosted body hash ties this exact commit to that version.

## 2. Comparison with current-main Inbox source

Current main contains:

- Base Inbox table and college-scoped moderation: `supabase/migrations/20261126000400_hapn_inbox.sql`.
- Current-main per-email throttle: `supabase/migrations/20261126000600_hapn_inbox_rate_limit.sql`.
- Later inbox/anonymous-chat abuse hardening is also documented in the migration inventory and Phase 11 checkpoint.

The current-main rate-limit migration retains the five-per-email-per-hour behavior and validation shape, but it is not byte-identical to the historical commit diff. In particular, the email and phone regular-expression spellings differ. Do not silently normalize these SQL string/regex differences or claim exact body equivalence without running a PostgreSQL semantic comparison under the relevant string-literal settings.

The current-main migration is timestamped `20261126000600`; the hosted candidate row is `20261126112345`. This is a plausible alias/re-timestamp relationship, not a proven applied-body match.

The original base Inbox table/RLS/moderation SQL is not recovered by this pass. Current-main base source does not prove the hosted bootstrap body.

## 3. Anonymous chat bootstrap and policy migrations

The following hosted rows remain unresolved at the original SQL-body level:

- `20261026113915 create_anonymous_chat_tables`
- `20261026114553 enable_realtime_for_anonymous_chat_messages`
- `20261026115406 restrict_chat_policies_to_anonymous_sessions`
- `20261026115754 add_admin_moderation_policies_for_chat`
- `20261026120912 chat_admin_read_messages_policy`
- `20261028122724 hapn_random_private_chat`
- `20261028122758 hapn_private_chat_realtime`
- `20261028123005 hapn_private_chat_reports`
- `20261028123115 hapn_random_chat_queue_stability`
- `20261028145405 hapn_chat_community_and_expiry`
- `20261029182131 add_group_chat_message_replies`

Current source and later migrations document the evolved chat schema, RLS, realtime publication, matching, reports, retention and abuse protections. Those later bodies are not substitutes for the original bootstrap/policy SQL. The historical setup note points to a separate `College-Event-site` development branch, but it does not provide a verified deployed SQL artifact for these hosted versions.

Do not infer that the old anonymous-only client contract is interchangeable with the newer unified Hapn-auth identity model. The later unified identity migration is a behavior-changing forward migration and requires its own staging/runtime validation.

## 4. Event moderation / poster-upload bootstrap rows

The original SQL bodies remain unrecovered for:

- `20261018092215 event_submissions_moderation`
- `20261018092242 event_submission_poster_uploads`

Later event moderation, poster storage, validation, college scoping and MFA guard migrations exist in current main. These show how the feature evolved, but do not establish the original DDL, initial bucket configuration, initial policies, or exact hosted bodies for the two October versions.

Do not use later migrations to reconstruct the original historical SQL by assumption.

## 5. Provenance classification

| Candidate | Result | Classification |
|---|---|---|
| `20261126112345 rate_limit_public_hapn_inbox_submissions` | Historical 24-line SQL commit recovered; current-main variant differs in regex spelling | Source candidate recovered; hosted body attribution unresolved |
| Inbox base/moderation bootstrap | Current-main source exists; original hosted bootstrap body not tied to ledger row | Historical body unresolved |
| Anonymous chat bootstrap / early policies | Later feature migrations and current schema sources exist; original bootstrap SQL not established | Historical body unresolved |
| Event moderation bootstrap | Later follow-on SQL exists; original October DDL not established | Historical body unresolved |
| Event poster upload bootstrap | Later poster policies exist; original bucket/policy SQL not established | Historical body unresolved |

A Git commit proves repository content at that commit, not what Supabase executed. The hosted migration ledger records version/name metadata and does not retain the SQL body.

## 6. Evidence required to close these rows

For each hosted version, obtain one or more of:

1. Original production deployment artifact with commit SHA and exact migration file bytes.
2. Supabase CLI deployment/debug log that ties the hosted version to the exact source path and commit.
3. SQL Editor history/export containing the full SQL body.
4. Historical backup/schema snapshot plus operator deployment record.
5. A trusted archived migration directory from the original production deploy.

Record SHA-256 of the exact recovered bytes, compare full SQL semantics (including transaction boundaries, grants, RLS policies, indexes, triggers, function definitions and regex behavior), and assign a version-level disposition. Keep candidate mappings separate from verified applied-body matches.

## 7. Safety decision

- No production migration was applied, replayed, repaired, renamed, deleted or marked applied.
- No hosted migration ledger row was changed.
- No Supabase database, Auth, Storage, Edge Function, secret or deployment setting was changed.
- No staging branch was created.
- Do not run `supabase db push`, `migration repair`, `--include-all`, or manual SQL replay to bypass unresolved provenance.

**Phase 27 status:** one Inbox rate-limit historical source candidate recovered; exact hosted-body attribution remains unresolved; anonymous chat and event moderation bootstrap SQL remain missing. Production activation remains blocked.