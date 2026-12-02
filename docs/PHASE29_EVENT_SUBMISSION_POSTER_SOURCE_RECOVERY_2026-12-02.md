# Phase 29 — Event Submission and Poster-Upload Historical Source Recovery
Date: 2 December 2026

## Scope

This pass continues the read-only historical provenance work for the hosted migration-history entries:

- `20261018092215 / event_submissions_moderation`
- `20261018092242 / event_submission_poster_uploads`
- `20261019131753 / harden_event_submission_validation`
- `20261019133145 / harden_event_submission_rules_v2`
- `20261129132713 / fix_public_event_poster_upload_filename_policy`
- `20261129132746 / fix_event_submission_email_validation_constraint`

The purpose is to distinguish original SQL-body recovery from later application-code evidence, later migration sources, and live-effect observations. This document does not authorize replay or migration-ledger edits.

## Newly reviewed earliest application commits

The following Git commits were fetched and their complete patches inspected:

| Commit | Patch content | What it establishes |
|---|---|---|
| `26dd479b82ae066011151f717d5805fa97746e09` | Initial public Submit an Event HTML page | The form existed and required a poster at that stage; no SQL DDL is in this patch. |
| `ffa3c1cc28579571aa883fc8f6f9f645d0045df3` | Initial public submission JavaScript | Client expected `event-posters`, uploaded to `submissions/<uuid>.<ext>`, obtained a public URL, then inserted a pending row into `event_submissions`. This is an application contract, not proof of bucket/table provisioning SQL. |
| `4e4ca400bea71acb7f3b5b2cc9df1c264ccebeb6` | Initial admin review JavaScript | Admin client selected `event_submissions`, approved/rejected pending rows, and on approval inserted a published `events` row. No SQL is included. |
| `1ac16eee372da17d8999629bb1beeabf2c9ea64e` | Admin review HTML | Review UI existed by 18 October and already expected the backend. HTML-only patch. |

The initial client patch specifies a 5 MiB limit and JPEG/PNG/WebP client-side type check. Client-side validation is not evidence of the original database constraint or Storage bucket configuration.

## Later SQL sources recovered — not original bootstrap aliases

- PR #40 merged as `0021ae1b750fb8d3a8bfdf1a2a2a846db00cf201` adds `supabase/migrations/20261020_event_submission_rate_limit.sql`. It is a later per-email submission rate-limit trigger/index. It does not create the original table, original moderation policies, or poster bucket.
- PR #108 merge `d6cf0c8fa7f2669b60a95e740ffba72c1800efcd` adds the later Super Admin moderation-scope migration.
- PR #131 merge `adb6a8866fbb8ae21ddb8cb7349b08bca157a76a` adds optional-date behavior and corresponding client handling; it is not the original bootstrap.
- PR #133 merge `d2b1ed27c65905b3ee28906939b961cfea1f6dc5` adds college-scoped review and related UI behavior.
- PR #180 merge `0c684d0d873d5ebe09a4a0448ae8f920c5f40dc3` adds later event-submission rate-limit and admin-review MFA protections.
- Current-main follow-up migrations for filename restrictions and submitter-email validation are later corrective sources, not proof of the exact original hosted SQL bodies.

## Poster bucket provenance boundary

The earliest recovered client code confirms use of the `event-posters` bucket and the `submissions/` object prefix. The README and later source history describe public poster viewing and admin-controlled writes. The tracked `20261112_multi_college_platform.sql` follow-up replaces generic admin write policies with Super Admin and college-folder-scoped College Admin policies. The later `20261020_admin_mfa_hardening.sql` adds MFA-gated poster writes, and current Phase 3 source adds AAL2/live-session triggers.

These are later layers. They do not reconstruct the original bucket creation statement, initial Storage policies, or exact hosted SQL for `event_submission_poster_uploads`.

## Current classification

| Hosted version/name | Result of this pass |
|---|---|
| `20261018092215 event_submissions_moderation` | Original CREATE TABLE/RLS/moderation SQL body not recovered. Earliest UI/client patches establish usage only. |
| `20261018092242 event_submission_poster_uploads` | Original bucket/policy SQL body not recovered. Client establishes bucket and object-path contract only. |
| `20261019131753 harden_event_submission_validation` | Exact hosted body not recovered. PR #40 rate limiting is a later, distinct migration. |
| `20261019133145 harden_event_submission_rules_v2` | Exact hosted body not recovered. Later validation/policy source cannot be substituted. |
| `20261129132713 fix_public_event_poster_upload_filename_policy` | Later filename-policy source exists in current migration history; no evidence maps it to the earlier poster bootstrap row. |
| `20261129132746 fix_event_submission_email_validation_constraint` | Later email-constraint source exists; no evidence maps it to the earlier validation rows. |

Existing read-only catalog evidence that the current table, bucket, and scoped policies exist remains evidence of resulting effects only. It does not prove which historical hosted row created or altered them.

## Evidence needed to close the remaining gaps

For each hosted version, obtain at least one immutable artifact that ties the exact submitted SQL bytes to that hosted version: SQL Editor export/history, CLI deployment artifact, deployment log containing the SQL, migration archive, or period backup/snapshot. Hash the exact recovered bytes (SHA-256), then compare complete statements, object names, policy predicates, grants, constraints, and transaction behavior. A matching filename, feature behavior, current catalog state, or later migration is insufficient.

Do not synthesize historical SQL from the current schema. Do not replay any recovered or reconstructed SQL. Do not use `supabase db push`, `--include-all`, migration repair, SQL Editor replay, or manual migration-ledger edits to bypass provenance/order gaps.

## Safety

Documentation-only historical source review. No production SQL, migration ledger, schema, data, Auth, Storage, RLS, Edge Functions, secrets, Cloudflare settings, merge, or deployment changed.
