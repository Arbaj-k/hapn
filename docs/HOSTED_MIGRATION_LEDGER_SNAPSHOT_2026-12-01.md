# Hosted migration ledger reconciliation snapshot — 2026-12-01

This snapshot was generated from a fresh read of the Supabase hosted migration ledger and the current `main` migration directory on 2026-12-01. It is a source-inventory comparison only; it does not establish SQL-body equivalence and does not authorize any production migration operation.

## Inventory

- Current `main` SQL migration files: **87**
- Hosted migration ledger rows: **69**
- Distinct hosted migration names: **68**
- Duplicate hosted name: `remove_fest_activity_limit`, recorded at versions `20261020212123` and `20261020212316`
- Hosted rows whose name has a current-main filename candidate: **27 rows / 26 distinct names**
- Exact version-plus-filename match: **1** (`20261130213826_phase2_security_audit_and_feature_flags.sql`)
- Hosted rows with no same-name file in current `main`: **42**
- Current-main files with no same-name hosted ledger entry: **61**

A same-name candidate is only a filename relationship. It is not proof that the SQL body matches the SQL that was applied to production. The 26 same-name candidates with different versions also require provenance and body comparison.

## Hosted ledger names without a same-name current-main file

These 42 rows require historical source recovery or an explicit documented determination that they are superseded/obsolete and cannot be replayed:

- `restrict_security_definer_function_execution`
- `move_admin_helper_to_private_schema`
- `event_submissions_moderation`
- `event_submission_poster_uploads`
- `harden_event_submission_validation`
- `harden_event_submission_rules_v2`
- `create_anonymous_chat_tables`
- `enable_realtime_for_anonymous_chat_messages`
- `restrict_chat_policies_to_anonymous_sessions`
- `add_admin_moderation_policies_for_chat`
- `chat_admin_read_messages_policy`
- `hapn_random_private_chat`
- `hapn_private_chat_realtime`
- `hapn_private_chat_reports`
- `hapn_random_chat_queue_stability`
- `hapn_chat_community_and_expiry`
- `add_group_chat_message_replies`
- `fix_ensure_campus_member_user_id_ambiguity`
- `campus_board_post_image_storage`
- `campus_connect_security_fixes`
- `allow_anonymous_chat_signup_without_campus_email`
- `campus_board_college_scoped_push_deliveries`
- `correct_campus_rpc_nullif_coalesce_calls`
- `safe_public_campus_board_feed`
- `share_n_care_college_scoped_public_feed`
- `create_hapn_inbox_and_college_scoped_moderation`
- `route_campus_post_reports_to_hapn_inbox`
- `rate_limit_public_hapn_inbox_submissions`
- `tighten_hapn_inbox_validation_and_admin_updates`
- `enforce_event_report_college_routing`
- `complete_hapn_central_report_routing`
- `fix_campus_member_profile_trim_function`
- `fix_public_event_poster_upload_filename_policy`
- `fix_event_submission_email_validation_constraint`
- `create_fcm_device_tokens`
- `harden_security_definer_trigger_search_paths`
- `restrict_push_delivery_tables_to_service_role`
- `restrict_public_campus_posts_to_public_visibility`
- `strengthen_hapn_inbox_abuse_limits`
- `harden_anonymous_chat_matching_rate_limits`
- `remove_unneeded_anon_table_privileges`
- `preserve_next_chat_flow_with_abuse_limits`

## Current-main migration names absent from the hosted ledger

The 61 current-main files without same-name ledger entries are not evidence that production is missing all their effects. Some are later migrations, replacement names, feature branches, or changes intentionally not deployed. They must be classified by dependency and live catalog inspection before considering deployment. In particular, this list includes the full Phase 3, Phase 4, Phase 5, Phase 6, Phase 7, Phase 8, and Phase 9 migration series, as well as later hardening migrations.

## Recovered-source classifications retained from prior audit work

- `privacy_hardening_campus_board`: candidate source recovered from PR #79; live function/policy effects are strongly consistent, but byte-for-byte hosted SQL identity is not proven.
- `allow_anonymous_chat_signup_without_campus_email`: candidate source recovered from PR #83; live function behavior is strongly consistent, but byte-for-byte identity is not proven.
- Inbox source candidates in the local migration history map to several hosted names, but hosted rate limiting is stronger than the earlier local candidate. Treat effect mapping as partial, not exact source equivalence.
- `restrict_security_definer_function_execution` and `move_admin_helper_to_private_schema`: live privilege/function effects were inspected; original SQL bodies remain unrecovered.
- Early event-submission and anonymous-chat hosted migrations: resulting live objects/policies were inspected, but exact historical SQL bodies remain unrecovered. Development-only drafts are not safe replay sources.
- `campus_board_post_image_storage`: exact standalone SQL source remains unrecovered; do not infer its body from the current image URL column or current storage policy effects.

## Duplicate fest migration: additional Git history evidence (1 December)

GitHub commit history was searched for `remove_fest_activity_limit`, and both same-message commits were fetched and their diffs inspected:

- Commit `7b63eccf3066decd833d097f5d7402e1690c81f8` adds `supabase/migrations/20261021_remove_fest_activity_limit.sql` with the exact one-statement body:
  ```sql
  alter table public.fests drop constraint if exists fests_activities_array_max_20;
  ```
- Commit `dd5e6c0fbd653fccced867e094b7473ab9ce76a0` changes `js/admin-fest-activities.js` to remove the UI's 20-activity cap; it contains no SQL migration file.

This recovers the original migration file body and distinguishes the adjacent UI commit from the migration commit. It does **not** establish why the hosted ledger contains two records with the same name at versions `20261020212123` and `20261020212316`, nor prove which deployment event created each record. The available Git history shows one migration-file addition, not two independently versioned SQL bodies. Classify the SQL source as **recovered once; duplicate ledger-row provenance unresolved**. Do not map the same source to both ledger versions without deployment logs or a historical migration backup, and do not delete, rename, repair, or replay either row.

Evidence:
- [SQL migration commit](https://github.com/Arbaj-k/hapn/commit/7b63eccf3066decd833d097f5d7402e1690c81f8)
- [Adjacent UI commit](https://github.com/Arbaj-k/hapn/commit/dd5e6c0fbd653fccced867e094b7473ab9ce76a0)

## Safety decision

**No production changes are authorized by this inventory.** Do not run `db push --include-all`, `apply_migration`, manual SQL replay, or migration-ledger edits based on names, timestamps, or matching live effects alone.

Before any production change:
1. Recover the exact historical SQL body or establish a reviewed replacement migration with an explicit no-replay decision for each unmatched hosted row.
2. Resolve the duplicate `remove_fest_activity_limit` entry using deployment provenance and exact SQL source, not by deleting or renaming ledger rows speculatively.
3. Classify all 61 current-main-only migrations by dependency, production applicability, and live catalog state.
4. Test the complete ordered plan against a production-like restored database.
5. Produce a reviewed, transaction-aware apply/rollback plan and verify backup/restore readiness.

The Phase 4 production schema gap remains real: production `public.profiles` is still the legacy eight-column table, so `profiles.phone` is absent. The canonical Phase 4 chain must not be activated until the reconciliation work above is complete.


## Follow-up event-submission bootstrap source search — 1 December 2026

A further Git-history pass searched commit messages and fetched the earliest relevant source commits. It adds timeline evidence but does **not** recover the original hosted bootstrap SQL bodies.

### Confirmed repository chronology

- Commit [`1ac16ee`](https://github.com/Arbaj-k/hapn/commit/1ac16eee372da17d8999629bb1beeabf2c9ea64e), dated 18 October 2026, adds `admin/submissions.html`. Its patch is an admin review-page HTML file only; it already expects the `event_submissions` backend to exist. It contains no CREATE TABLE, RLS, storage bucket, or validation SQL.
- Commit [`0021ae1`](https://github.com/Arbaj-k/hapn/commit/0021ae1b750fb8d3a8bfdf1a2a2a846db00cf201), merging PR #40 on 20 October 2026, adds `supabase/migrations/20261020_event_submission_rate_limit.sql`. Its exact SQL is a later email-based rate-limit trigger and index. The commit patch does not contain the original table/bootstrap or poster-bucket provisioning SQL.
- Commit [`47ebd7d`](https://github.com/Arbaj-k/hapn/commit/47ebd7cc381e5cae3a21dda0e463e6defcf69cc5) is the later reviewed-submission deletion workflow, not evidence of the original table creation.
- Later PRs #108, #131 and #133 provide exact source for subsequent moderation-role scope, optional dates/poster handling, and college-scoped review. They do not reconstruct the earlier hosted bootstrap statements.

### Recovery classification

| Hosted migration | New evidence | Classification |
|---|---|---|
| `event_submissions_moderation` | Admin review UI existed by 18 Oct; no initial DDL in fetched patch | Original SQL body still unrecovered |
| `event_submission_poster_uploads` | Later source confirms `event-posters` usage; no initial bucket/policy SQL in fetched bootstrap-era patches | Original SQL body still unrecovered |
| `harden_event_submission_validation` | PR #40 rate limit and later client checks are separate later changes | Original hosted body still unrecovered |
| `harden_event_submission_rules_v2` | Later policy/validation changes found, but no exact hosted patch/body | Original hosted body still unrecovered |

The commit search also returned no independent original SQL commit for these hosted names. The history now establishes that the admin page and feature usage predate the recovered rate-limit migration, but does not show who created the initial database objects or the exact statements used.

**Decision:** do not synthesize a historical migration from the current catalog or later source. The only safe remaining recovery sources for these exact bodies are historical SQL Editor exports, deployment logs containing submitted SQL, migration archives, or a database backup/snapshot from the relevant period. Preserve the existing live-effect evidence separately from SQL-body provenance.


## Follow-up anonymous-chat and Campus Board source recovery — 1 December 2026

### Anonymous chat: distinguish development drafts from production provenance

The current-main repository contains `dev/anonymous-chat-schema.sql` and `dev/anonymous-chat-random-match-migration.sql`. Both are explicitly labeled development-only/draft material. They cannot be retroactively treated as the exact SQL bodies of the hosted bootstrap rows.

The companion `dev/anonymous-chat-setup.md` states that the original public chat tables, RLS, rate-limit trigger and Realtime publication were applied to the existing Hapn project, and that the random private-chat objects/RPCs and private reports were subsequently applied there. It also says the source feature branch was isolated and that browser end-to-end tests had not been completed. This is useful deployment-history testimony, not an SQL deployment artifact or byte-for-byte proof.

Therefore:
- Hosted `create_anonymous_chat_tables`, `hapn_random_private_chat`, and the early chat policy/Realtime rows remain **original SQL body unrecovered**.
- The development drafts are evidence of intended design only. They must not be replayed against production or used to mark hosted history rows as exact matches.
- The setup note's assertion of live application is retained as historical context, but fresh production catalog checks—not the note—remain authoritative for current object state.

### Recovered later chat-report migration

Current-main file `supabase/migrations/20261126000900_centralize_chat_reports_and_protect_private_chats.sql` was fetched and its full SQL inspected. This is an exact repository source for the **later** central report-routing step, including:
- trigger-based routing for group-chat and private-chat reports into `hapn_inbox`;
- limiting private-chat report display to the explicitly reported message;
- participant-only private conversation/message reads;
- synchronization of inbox status changes back to the relevant report.

This later migration is not a substitute for the original chat table, private chat bootstrap, or early RLS migration bodies. Do not use it to infer their SQL.

### Campus Board: no new original migration body recovered

Searches of current repository commit messages and code for the hosted aliases `campus_board_post_image_storage`, `campus_connect_security_fixes`, and `fix_ensure_campus_member_user_id_ambiguity` did not produce an independent original SQL deployment artifact. Previously mapped same-name/current-main candidates and live-effect checks remain semantic candidates only. The standalone storage migration body and the exact historical bodies for the remaining aliases are still unrecovered.

### Updated recovery matrix

| Hosted source family | Result of this pass | Status |
|---|---|---|
| Original public anonymous chat tables/RLS/rate limit/Realtime | Only development draft and setup-history note found | Exact hosted SQL unrecovered |
| Random private chat queue/conversation/message/RPC bootstrap | Development draft found; not exact production artifact | Exact hosted SQL unrecovered |
| Early chat policy/Realtime/admin read policy | Setup note records application; no exact hosted SQL export found | Exact hosted SQL unrecovered |
| Central chat report routing | Full later migration source fetched from current main | Later source recovered; does not replace bootstrap |
| Campus Board post-image storage | No standalone original migration source found | Exact hosted SQL unrecovered |
| Campus Board security/Connect/function-fix aliases | Prior candidate/effect evidence only; no new exact source | Exact hosted SQL not proven |

**Next viable source-recovery path:** obtain the historical SQL Editor execution exports, Supabase deployment/audit logs, CI artifacts containing the original SQL, or a dated backup containing the migration source archive. Current GitHub development drafts and present-day database effects are not enough to reconstruct exact historical bodies safely.

**Safety:** no production schema, data, migration ledger, Auth configuration, storage policy, or Edge Function was changed during this source-recovery pass.


## Fresh production dependency recheck — 1 December 2026

A new read-only catalog query was run against the connected Hapn production project after the source-recovery pass. It reconfirms the following activation blockers:

| Area | Fresh live result | Decision |
|---|---|---|
| `public.profiles` | Only legacy columns: `user_id, email, full_name, role, college_id, is_active, created_at, updated_at` | Phase 4 profile chain remains unapplied; `profiles.phone` remains absent |
| Phase 4 verification tables | `student_verification_requests`, `student_verification_tokens`, and `student_profile_public_ids` not found | Do not deploy Phase 4 UI/Edge dependencies as active production features |
| Phase 5 block/audit tables | `chat_user_blocks` and `chat_moderation_audit` not found | Block controls and retained moderation-audit chain remain unapplied |
| Phase 3 sensitive-write/session functions | `is_live_auth_session`, `require_admin_aal2_for_sensitive_writes`, `require_live_admin_session_for_sensitive_writes`, and `limit_event_submission_rate` not found | Phase 3 and event-submission guarded review remain unapplied |
| Phase 5 abuse/report functions | `enforce_chat_community_rate_limit`, `hapn_guard_private_chat_report_insert` not found; `chat_match_start` exists | Existing matchmaking RPC is not evidence that the later abuse/report guard migration is active |
| Event submission triggers | No non-internal triggers on `public.event_submissions` | Rate-limit and sensitive-review trigger protections remain inactive |

This is a catalog snapshot, not a migration simulation. It does not prove absence of every equivalent protection implemented outside these named objects, but it does confirm that the canonical Phase 3–5 migration dependencies described above are not present under their expected names.

### Updated execution gate

1. Continue historical source recovery and dependency classification.
2. Prepare a disposable/staging restore and validate the canonical migration sequence there.
3. Re-run the production preflight immediately before any approved activation.
4. Keep production ledger/schema untouched until exact history reconciliation and staging validation are complete.

No production migration, data update, policy change, Auth setting, storage change, or Edge Function deployment was performed by this recheck.


## Follow-up Hapn Inbox and report-routing source classification — 1 December 2026

### Recovered repository SQL sources

Fetched and inspected the current-main migration files:
- `20261126000400_hapn_inbox.sql`: creates the central inbox, indexes, RLS and initial `submit_hapn_inbox` RPC.
- `20261126000500_route_campus_reports_to_inbox.sql`: routes Campus Board post reports into the inbox.
- `20261126000600_hapn_inbox_rate_limit.sql`: adds a per-email/hour throttle and input validation to the public RPC.
- `20261126000700_hapn_inbox_column_permissions.sql`: restricts moderator updates to status/reply metadata columns.
- `20261126000800_enforce_event_report_routing.sql`: derives event-report college from the event row and rejects invalid source types.
- `20261126000900_centralize_chat_reports_and_protect_private_chats.sql`: centralizes group/private chat reports and limits private-chat report evidence.

Historical commit `f26d2ab7a8b77d2b8d807c289a6bd74df01d9d46` independently contains the full 24-line rate-limit migration patch for `20261126000600_hapn_inbox_rate_limit.sql`. The current-main file has subsequently normalized the email/phone regex expressions. The commit is an exact source for its added migration at that point in Git history.

### Hosted alias mapping: candidate, not exact deployment identity

The hosted ledger includes these aliases:
- `create_hapn_inbox_and_college_scoped_moderation`
- `route_campus_post_reports_to_hapn_inbox`
- `rate_limit_public_hapn_inbox_submissions`
- `tighten_hapn_inbox_validation_and_admin_updates`
- `enforce_event_report_college_routing`
- `complete_hapn_central_report_routing`

The current-main files above provide strong functional/source candidates for these aliases. In particular, commit `f26d2ab` is linked to the rate-limit source. But the hosted version numbers and alias names differ from the current-main filenames, and no SQL Editor export or deployment artifact was recovered in this pass. Therefore these are classified as **source candidate recovered / hosted version provenance unresolved**, not byte-identical hosted SQL proof. The later chat-report routing source also does not prove the earlier inbox bootstrap body.

### Important historical rate-limit discrepancy

The historical commit's email regex and phone regex are escaped differently from the normalized current-main file fetched today. Do not assume the hosted body equals either current file without the exact applied SQL artifact. This is a further reason not to replay or ledger-repair by filename.

### Production and execution status

No migrations were applied. The fresh production catalog check in the preceding section still shows no event-submission triggers and no Phase 3/5 guard functions. Existing live Hapn Inbox tables/RPCs and policies are not evidence that every later hardening step is active. Keep the Turnstile replacement and later report-routing/permission guards separately gated until their live state is independently checked.


## Event poster, event visibility, event-submission and FCM follow-up — 1 December 2026

### Historical source and live-effect findings

- The hosted alias `event_visibility_scope` maps to current-main `20261124000100_event_visibility_scope.sql`; hosted ledger version is `20261124131649`. The live `public.events.visibility_scope` column exists. Treat this as a strong source/effect mapping, not byte-identical proof absent the original hosted SQL export.
- The older hosted aliases `event_submissions_moderation`, `event_submission_poster_uploads`, `harden_event_submission_validation`, and `harden_event_submission_rules_v2` remain without exact source-body mapping. Live effects are present in part: `event_submissions.poster_url`, college/status fields, scoped review policies, and the event poster storage policies. Those effects do not prove the original SQL bodies.
- The hosted alias `restrict_push_delivery_tables_to_service_role` has a strong live-effect match for `fcm_device_tokens`: RLS enabled, no browser-role table grants/policies, and only service_role table grants observed. The exact hosted SQL source remains unverified.
- Live `events` and `event_submissions` both have RLS enabled. Event submissions policies currently allow anon/authenticated INSERT only for pending, unreviewed submissions tied to an active college; authenticated College Admin SELECT/UPDATE are scoped to their college; Super Admin has ALL. Events policies separately scope College Admin writes to their college and public anon SELECT to published events.
- The live event poster storage policies include public read, public submission upload restricted to the `submissions` folder and UUID image filenames/extensions, College Admin uploads/updates/deletes scoped by college folder, and Super Admin management.
- Live `fcm_device_tokens` is RLS-enabled; `anon` and `authenticated` have no table grants returned; service_role has the expected operational grants.

### Newly noted privilege hygiene item

The live information_schema role-grant view reports broad table-level grants (including DELETE/UPDATE/TRUNCATE) to anon and authenticated on `event_submissions`, while RLS policies currently expose only INSERT to anon and scoped SELECT/UPDATE to authenticated. RLS blocks the disallowed row operations under the observed policy set, but these excess grants are unnecessary privilege surface. Do not revoke them ad hoc: first confirm the complete app/Edge Function access paths and canonical migration history, then include a narrowly scoped grant correction in the reconciled least-privilege migration chain.

### Event submission guard remains inactive

The fresh production checks still find no `limit_event_submission_rate()` function and no user-defined trigger on `event_submissions`. The Phase 3 AAL2/live-session helper functions are also absent. Therefore the newer 3/hour rate-limit trigger and MFA/live-session UPDATE/DELETE guard migrations are not production-active, notwithstanding their presence on current main. Apply only after Phase 3 dependencies, admin MFA enrollment, staging validation and migration-ledger reconciliation are complete.

No production schema, data, grants, storage policies, Auth settings, or Edge Functions were changed by this follow-up.


## Phase 6–9 and unified-chat identity dependency review — 1 December 2026

Reviewed current-main SQL for Phase 6, Phase 7 staff/Clubs, Phase 8 event registration, Phase 9 QR attendance, and the 2 December unified-chat identity migration. This is source-level dependency analysis only; no migration was run.

### Dependency chain and gates

1. **Phase 2 foundation → Phase 6 Super Admin controls.** The Phase 6 preflight explicitly requires `public.admin_audit_log`, `public.profiles`, and `auth.sessions`. It then adds maintenance-mode configuration and AAL2/live-session Super Admin controls, plus audit triggers on events and admin invitations. Do not run it against a database missing the Phase 2 audit foundation.
2. **Phase 4 student profile provisioning → Phase 7 staff/Clubs and verified-student join requests.** Phase 7 uses active profiles, college membership, and AAL2/live-session checks for College Admin operations. Invitation acceptance also requires a signed-in, verified-email account and an active Hapn profile. Student join-request logic is tied to profiles and approved clubs. Validate Phase 4 backfill and role/college invariants before Phase 7.
3. **Phase 8 event registration → Phase 9 QR attendance.** Phase 8 requires active, college-verified student profiles, active colleges, and published event/visibility state. Phase 9 depends on event registrations, attendance sessions/challenges, and the same verified-student/college boundary; QR check-in rejects users without an active verified student profile and valid event registration.
4. **Unified chat identity migration (2 Dec) depends on the existing chat feature schema.** It creates/uses `chat_user_blocks` and `chat_user_identities`, and rewrites policies/triggers/RPCs across group and private chat tables. It must be validated against the Phase 5 block controls and actual deployed chat schema; it is not a substitute for the earlier Phase 5 migration chain.

### Production readiness decision

- Phase 4 remains absent in production: legacy `profiles` schema and no verification tables were confirmed in the preceding live catalog check. Therefore Phase 7 verified-student flows, Phase 8 registration, and Phase 9 attendance are **not ready for production activation**.
- Phase 5 `chat_user_blocks` was absent in the preceding live check. The unified-chat migration contains a create-if-missing path for the block table, but that alone does not establish that its complete Phase 5 policies, matchmaking semantics, report guards, and audit dependencies are installed. Keep it gated until the entire chat migration sequence is simulated and tested.
- Phase 6 must independently verify the Phase 2 audit foundation and live Auth session relation in staging before activation.
- Phase 8/9 should be validated as one feature chain, including event visibility, capacity locking, registration cancellation, attendance window, QR expiry/replay resistance, college isolation, and AAL2 organizer checks.

### Safe execution order for staging

1. Reconcile the historical hosted migration ledger and obtain a disposable restore.
2. Apply and test the Phase 2 audit foundation, then Phase 3 MFA/live-session guards.
3. Validate Phase 4 provisioning/backfill and college-verification separation.
4. Validate Phase 5 chat block, abuse, report, and retention migrations.
5. Apply Phase 6 controls only after Phase 2/3 dependencies pass.
6. Apply Phase 7 staff/Clubs sequence and verify all role/college scoping.
7. Apply Phase 8 event registration, then Phase 9 QR attendance and run end-to-end checks.
8. Validate the unified-chat identity migration against the resulting deployed chat schema and current client compatibility.

The staging order above is a proposed dependency-aware sequence, not an authorization to apply production migrations. No production schema, data, migration ledger, Auth settings, storage policies, or Edge Functions were changed.


## Phase 4–5 source and test-coverage preflight — 1 December 2026

Inspected the Phase 4 and Phase 5 migration sources, their static tests, PostgreSQL runtime fixtures, browser smoke tests, and workflow wiring.

### Phase 4 student provisioning and verification

Source-level safeguards confirmed:
- Profile role constraint is widened to include `student`; existing admin roles remain represented.
- Backfill and Auth signup/email-confirmation triggers use `ON CONFLICT (user_id) DO NOTHING` to avoid duplicate profiles.
- College verification is distinct from ordinary profile edits. Protected verification fields are guarded by a SECURITY DEFINER trigger with an empty search path.
- Manual verification requests require a signed-in student profile, active college and approved domain; duplicate pending requests and repeated requests within 24 hours are rejected.
- Email verification uses random tokens, SHA-256 hashes, service-role-only completion RPC, row/advisory locks, token consumption, college/domain revalidation, and cancellation of competing manual requests.
- Verification request/token tables are not directly exposed to browser roles.
- Public profile projection omits email, phone, roll number, college email and verification timestamps; public identity uses a separate immutable UUID.
- Campus Board membership provisioning remains separate and is invoked only after the student profile/college verification checks.

Coverage present:
- Static migration/UI/Edge Function checks: `tests/phase4-college-verification.test.cjs`.
- PostgreSQL runtime fixture: `tests/phase4-college-verification-postgres-runtime.sql`, including legacy admin schema, backfill, role boundaries, college isolation, protected fields, token ownership/consumption and college-switch reset.
- Browser smoke: `tests/phase4-student-browser-smoke.cjs`.
- These are wired into `.github/workflows/multi-college-smoke.yml`. PR #229's recorded multi-college workflow run #1004 and Pages run #1698 both completed successfully. This verifies repository CI for that PR, not production deployment or live hosted migration activation.

### Phase 5 anonymous chat and abuse controls

Source-level safeguards confirmed:
- Block records are private to the blocker; browser access is restricted to authenticated users and own-row RLS.
- Only anonymous Auth identities can use anonymous matchmaking/blocking in the pre-unification flow.
- Blocking validates the other participant, serializes block/queue mutations with advisory lock `784221`, ends active private conversations, and removes affected queue rows.
- Matchmaking uses the same advisory lock, bidirectional block exclusion, row locking/skip-locked selection, 15-second cooldown, and 8 attempts per 10-minute window; waiting polls do not consume new attempts.
- Community post/comment/message rate limits use advisory locks and server-side timestamps; private report inserts verify the reporter is a conversation participant and the message belongs to an active conversation.
- Unified-chat identity migration later converts the client model to authenticated Hapn identities and reworks policies/triggers accordingly. It must be validated as a forward migration, not mixed with the older anonymous-only client behavior.

Coverage present:
- Block-control static checks: `tests/phase5-chat-block-controls.test.cjs`.
- Block-control PostgreSQL fixture: `tests/phase5-chat-block-controls-postgres-runtime.sql`.
- Matchmaking static checks: `tests/phase5-matchmaking-rate-limits.test.cjs`.
- Dedicated PostgreSQL 16 transactional/concurrency workflow: `.github/workflows/phase5-matchmaking-postgres.yml`, executing `phase5-matchmaking-postgres-runtime.sql` and `phase5-matchmaking-concurrency-postgres.sql`.
- Community abuse/private-report static checks: `tests/chat-community-abuse-and-private-report-guard.test.cjs`; PostgreSQL fixture: `tests/chat-community-abuse-and-private-report-guard-postgres-runtime.sql`.
- Unified identity static and PostgreSQL fixtures: `tests/unified-chat-auth-identity.test.cjs` and `tests/unified-chat-auth-identity-postgres-runtime.sql`.
- Multi-college workflow wires the Phase 4/5 static and PostgreSQL fixtures, plus Edge Function typecheck and browser smoke jobs.

### Remaining test/activation qualifications

- Source review and the existence of tests do not mean each latest Phase 5 migration commit has a successful recorded workflow run. GitHub workflow-run lookup for the relevant Phase 5 migration commits returned no runs in this audit; do not label those commits CI-passed on that evidence.
- The Phase 5 matchmaking PostgreSQL workflow is explicitly path-triggered and has a manual dispatch option. Verify a successful run on the exact final migration head before treating concurrency runtime validation as complete.
- None of these test fixtures runs against the production database. Production still lacks the Phase 4/5 objects identified in the live catalog checks above.
- Before production activation, run the complete migration chain against a disposable production restore, then run the exact PostgreSQL fixtures and browser smoke suite on the final candidate commit. Re-run the read-only production preflight immediately before any authorized activation.

No source migrations, test fixtures, workflow definitions, production schema/data, migration ledger, Auth settings, or Edge Functions were changed in this pass; only this audit document is updated.


## Hosted Phase 2–5 migration-order reconciliation — 1 December 2026

A fresh read-only `list_migrations` of the hosted production project was compared with the current `main` migration directory. The hosted ledger currently contains `20261130213826_phase2_security_audit_and_feature_flags`, but none of the following candidate Phase 3–5 migrations:
- Phase 3: `20261130000200`, `20261130000300`, `20261130000400`, `20261130000500`.
- Phase 4: `20261130190000`, `20261130200000`, `20261130210000`, `20261130220000`, `20261201180000`.
- Phase 5: `20261130230000`, `20261130245000`, `20261201160000`, `20261201170000`, `20261202000100`.
- Event submission follow-on guards: `20261201100000` and `20261201110000`.

### Ordering implications

- The Phase 3 filenames sort before the already-recorded Phase 2 migration version. Phase numbering is therefore not the same as migration timestamp order. Phase 2 is already recorded remotely and must not be replayed just to make a numbered sequence.
- Phase 3 migrations are a dependency chain: AAL2 guard -> inactive-admin guard -> live-session/revocation guard -> service-role live-session RPC.
- Phase 4 provisioning base must precede its finalization, request-status/cancellation, and atomic email-verification rate-limit migrations. The public student-profile UUID migration follows the profile foundation.
- Phase 5 block controls must precede matchmaking restoration, which explicitly preflights `chat_user_blocks`, `chat_match_rate_limits`, `chat_match_queue`, and `chat_private_conversations`.
- Phase 5 report-retention hardening explicitly preflights the chat report/message/conversation/audit tables and aborts on stale queue conversation references; inspect and resolve those references in a disposable restore before it is run.
- Community abuse/private-report guard requires the existing chat community/private-chat tables.
- Unified chat identity is a behavior-changing forward migration from anonymous-only chat to authenticated Hapn identities; run it after the legacy Phase 5 fixtures and validate the final authenticated client flows.
- Event submission rate limiting precedes its review MFA guard; the latter explicitly requires the Phase 3 AAL2 and live-session guard functions.

### Rehearsal status and safety

- Hosted migration ledger and Supabase branch list were read only. No development branches currently exist.
- A Supabase development branch was not created: branch creation can incur hourly charges and requires explicit cost approval. No cost-bearing environment was provisioned.
- This is therefore a source/ledger ordering reconciliation, **not** a completed disposable-restore rehearsal.
- Production migration history remains incomplete relative to current main. Do not run `db push --include-all`, `migration repair`, manual replay, or `apply_migration` on production. Do not infer that a migration is safe to apply merely because its version is absent.
- Next safe validation requires an approved disposable restore/branch or a separately provisioned staging database, exact hosted SQL provenance for unmatched historical migrations, full chain execution with `ON_ERROR_STOP`, and all PostgreSQL/browser/Auth tests against that isolated environment.

No production schema, data, Auth configuration, Edge Functions, migration ledger, or branch resources were changed in this pass.


## Phase 3 MFA/live-session guard source and runtime coverage review — 1 December 2026

Reviewed the current-main Phase 3 migrations and their actual test wiring.

### Source chain

1. `20261130000200_phase3_admin_mfa_enforcement.sql`: installs SECURITY DEFINER AAL2 trigger guard on colleges, events, admin invitations, college email domains, Hapn Inbox, profiles and event-poster storage writes.
2. `20261130000300_phase3_inactive_admin_mfa_guard.sql`: closes legacy-admin fallback for any account that already has a profile; inactive privileged profiles are rejected even if an old `public.admins` row remains.
3. `20261130000400_phase3_admin_session_revocation.sql`: adds live `auth.sessions` validation to privileged writes, attaches earlier-named `aaa_...` triggers so stale sessions reject before the AAL2 guard, and deletes College Admin refresh sessions on deactivation.
4. `20261130000500_phase3_edge_live_session_guard.sql`: exposes `is_live_auth_session(uuid,uuid)` only to service_role for trusted Edge Function validation.

All four helper functions use SECURITY DEFINER with an empty search_path and revoke browser EXECUTE. The Phase 3 triggers intentionally allow calls with no `auth.uid()` to pass the trigger so trusted service-role/anonymous product paths are not broken; those paths must continue to be constrained by their own Edge Function validation and table RLS/policies. Do not treat the trigger layer alone as a service-role authorization boundary.

### Coverage actually wired

- `tests/admin-mfa-enforcement.test.cjs`: TOTP enrollment UI, AAL2 dashboard checks, Edge Function JWT/AAL2 checks, trigger presence, inactive-admin fallback.
- `tests/admin-mfa-postgres-runtime.sql`: applies Phase 3 migrations in order, then Phase 6; checks AAL1 denial/AAL2 acceptance, inactive admin rejection, live-session RPC behavior and service-role-only grants, plus session revocation and audit behavior.
- `tests/admin-mfa-auth-runtime.cjs`: local Supabase Auth TOTP enrollment, sign-out, repeat password login, fresh AAL1 and repeat challenge to AAL2.
- `tests/admin-mfa-browser-smoke.cjs`: browser-level admin MFA UI paths.
- `tests/event-submission-admin-mfa.test.cjs` and `tests/event-submission-admin-mfa-postgres-runtime.sql`: ensure public event submission INSERT remains unaffected while review UPDATE/DELETE require AAL2 and a live session.
- `.github/workflows/multi-college-smoke.yml` wires static checks, PostgreSQL 17 runtime fixtures, and separate local Supabase Auth/browser jobs. The event-submission MFA fixture runs in its own database.

### Findings / remaining gaps

- Phase 3 source dependency order is coherent; its timestamps sort before Phase 2's hosted version, but the Phase 3 triggers do not depend on the Phase 2 audit table. Phase 2's actual hosted version remains recorded and must not be replayed.
- The runtime fixture applies Phase 3 in order and Phase 6 after Phase 2 foundation objects are represented in the fixture. This is test-fixture ordering, not proof of a full clean-room replay of every historical production migration.
- No current-main workflow run was established for the Phase 3 migration commit set during this pass. The existence of workflow wiring is not a CI result.
- Production still lacks the Phase 3 helper functions/triggers. Production has 4 active admins and only 2/4 previously verified TOTP; remaining admins must independently enroll and prove fresh AAL2 sign-in before activation.
- Edge Function deployments that call `is_live_auth_session` must remain behind the DB migration chain and AAL2 rollout; deploying them first would fail closed.
- Event submission guard must remain after the Phase 3 helper chain and after rate-limit migration. Its INSERT path must stay open to legitimate public submissions.

No production migration, schema, Auth user/factor, session, Edge Function, or application source was changed in this review.
