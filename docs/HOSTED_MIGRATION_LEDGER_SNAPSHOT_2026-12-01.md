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
