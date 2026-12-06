# DB-04 — Event submission rate-limit remediation

**Status:** Prepared on an isolated Git branch; staging execution required.  
**Production status:** No production SQL, data, migration ledger, deployment, or Cloudflare/Firebase configuration was changed.

## Why a new forward migration is required

The connected production catalog was inspected read-only on 2026-12-06:

- `public.event_submissions` exists with 20 columns, including non-null `submitter_email` and `created_at`.
- The table currently has only its primary-key index and `event_submissions_college_status_created_idx`; the normalized-email/time expression index is absent.
- There are no user-defined triggers on `public.event_submissions`.
- `public.limit_event_submission_rate()` is absent.
- The hosted migration ledger does **not** contain version `20261201100000`, although the repository has `20261201100000_phase_event_submission_rate_limit.sql`. Do not repair or insert that historical version into the hosted ledger.
- Existing RLS policies allow public pending submissions only when linked to an active college. This remediation does not alter those policies or table grants.
- The live table already has an email-format CHECK constraint. No constraint cleanup is included.

The older tracked migration `20261020_event_submission_rate_limit.sql` uses a simple email COUNT and does not serialize concurrent requests. The unrecorded `20261201100000` source adds an advisory transaction lock, but its expected trigger/index/function are absent from the live catalog. A new timestamped forward migration is therefore used rather than replaying or repairing either historical migration.

## Intended behavior

- Maximum **3 successful submissions per normalized email in any rolling 1-hour window**; the fourth is rejected with SQLSTATE `P0001`.
- Email is trimmed and lowercased before counting and storage.
- Server assigns `created_at` at insert time so a public caller cannot backdate a submission to evade the window.
- A transaction-scoped advisory lock serializes concurrent inserts for the same normalized email.
- The function is SECURITY DEFINER with an empty search path and no direct EXECUTE grant to browser roles. It is called only by the table trigger.
- Existing rows, RLS policies, ACLs, admin review, poster storage, and approval flow are untouched.

## Migration file

`supabase/migrations/20261206193000_db04_event_submission_rate_limit.sql`

Apply only to a dedicated staging Supabase project after verifying that its `event_submissions` schema matches the reviewed contract. Do not apply to production as part of this task.

## Staging preflight

1. Confirm the staging project ref is not the production project `xeablvxtlxdwuiiawsgq`.
2. Export the staging migration ledger and schema snapshot.
3. Confirm `public.event_submissions` has `submitter_email text NOT NULL`, `created_at timestamptz NOT NULL`, and the existing active-college submission RLS policy.
4. Confirm no trigger/function with conflicting semantics exists. If one exists, stop and reconcile before applying.
5. Record staging row count and existing indexes; do not copy production PII into staging.
6. Take a staging backup/snapshot.

## Staging acceptance tests

Use a disposable active college and synthetic submitter identities. Every fixture must be removed after the test, or run in a disposable staging database.

| ID | Test | Expected result |
|---|---|---|
| DB04-01 | Three valid inserts with one email | All 3 succeed |
| DB04-02 | Fourth insert in the same rolling hour | Rejected with `P0001` |
| DB04-03 | Repeat with mixed case and surrounding whitespace | Same normalized identity; fourth total rejected |
| DB04-04 | Submit a backdated `created_at` | Stored timestamp is server time; cannot bypass limit |
| DB04-05 | Submit blank, malformed, or over-254-character email | Rejected; no row created |
| DB04-06 | Four simultaneous inserts for one email, in four independent sessions | Exactly 3 commit; 1 receives `P0001` |
| DB04-07 | Different email addresses concurrently | Limits are independent |
| DB04-08 | Wait until prior rows are outside the rolling hour | New submission succeeds |
| DB04-09 | Anonymous public insert with pending status and active college | Still succeeds within limit |
| DB04-10 | Public insert with inactive/missing college or non-pending status | Existing RLS policy continues to reject |
| DB04-11 | College Admin and Super Admin read/review workflows | Existing scoped RLS/MFA behavior unchanged |
| DB04-12 | Inspect trigger/function/index and query plan | Trigger enabled; function SECURITY DEFINER with empty search path; expression index present and eligible |

### Concurrency test procedure

Run four separate sessions using the same synthetic email and valid, distinct submission fixture data. Start all four INSERTs at the same time. Verify exactly three commits and one `P0001` rejection. Repeat at least five times with fresh synthetic email identities. A sequential-only test is not sufficient to accept the advisory-lock requirement.

### Post-test verification

- Compare schema and migration ledger before/after; only the new migration, function, trigger, and index should differ.
- Verify pre-existing rows are unchanged.
- Verify no change to RLS policies, table grants, Storage, Auth, Edge Functions, or production.
- Capture SQLSTATE and aggregate outcomes only; do not place submitter PII in logs or screenshots.
- Record PostgreSQL version and isolation level. The concurrency acceptance test must run under the staging application's normal READ COMMITTED transaction behavior.

## Rollback plan (staging only)

If acceptance fails, stop public staging submissions. In a reviewed staging-only rollback transaction, drop trigger `event_submission_rate_limit`, drop function `public.limit_event_submission_rate()`, and drop index `event_submissions_email_trimmed_created_idx`. Preserve the migration ledger history; do not delete or rewrite migration records. Restore the staging snapshot if any unexpected data/schema changes occurred. Re-run the preflight before another attempt.

## Risks and explicit boundaries

- This is an email-based quota, not a complete bot-defense solution; disposable email aliases or distributed identities are outside DB-04.
- Advisory hash collisions can serialize unrelated emails but do not weaken the per-email limit.
- The trigger applies to all INSERT paths, including trusted administrative/service inserts. Validate this behavior in staging against the real app workflows before any production approval.
- The live table has duplicate/overlapping CHECK constraints and historical migration provenance gaps. This migration deliberately does not consolidate constraints or repair historical ledger entries.
- Do not use `supabase db push --include-all`, migration repair, manual SQL Editor replay, or production deployment for this remediation.
- Production application requires a separate explicit approval after staging acceptance and review of the final diff.
