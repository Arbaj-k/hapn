# Hapn production migration-history reconciliation — 9 December 2026

## Scope and safety

Read-only comparison of GitHub `main` and the live Supabase project `xeablvxtlxdwuiiawsgq`.

- Project status at inspection: `ACTIVE_HEALTHY` (Postgres 17.6.1).
- No migration was applied, repaired, renamed, deleted, or marked as applied.
- No production SQL write, Edge Function deployment, secret change, or data mutation was performed.
- This document is an inventory and evidence checkpoint, **not approval to run db push, migration repair, or manual ledger edits**.

## Current inventory

| Measure | Count |
|---|---:|
| Repository SQL migration files | 122 |
| Production migration ledger rows | 106 |
| Exact version + name matches | 1 |
| Same name, different version (candidate alias only) | 52 |
| Production rows with no same-name source in current migrations directory | 53 |
| Repository files with no exact production ledger row | 121 |
| Repository migration names with no same-name production ledger entry | 70 |
| Duplicate production migration names | 1 |

### Classification

The live ledger has 1 exact match, 52 same-name/different-version candidates, and 53 rows with no same-name SQL file in the current migrations directory. A same-name candidate is **not** proof that SQL bodies are equivalent. The 53 rows may have historical SQL in earlier commits/PRs or may be genuinely unrecovered; do not infer they were never applied.

### Same name, different version — alias candidates

| Live version | Live migration name | Current repository filename version(s) |
|---|---|---|
| `20261020203653` | `add_fest_activities` | `20261021` |
| `20261020210045` | `add_fest_registration_link` | `20261021` |
| `20261020212123` | `remove_fest_activity_limit` | `20261021` |
| `20261020212316` | `remove_fest_activity_limit` | `20261021` |
| `20261112084941` | `multi_college_platform` | `20261112` |
| `20261113190526` | `fest_carousel_order` | `20261114` |
| `20261113190954` | `fests_college_admin_permissions` | `20261114` |
| `20261115052100` | `campus_board_email_domains` | `20261115000000` |
| `20261115052106` | `campus_board_posts` | `20261115000100` |
| `20261115065431` | `campus_connect_original_backend` | `20261115000300` |
| `20261115081250` | `security_function_grants` | `20261115000400` |
| `20261115082820` | `privacy_hardening_campus_board` | `20261115000500` |
| `20261115084023` | `disable_event_archive` | `20261115000600` |
| `20261115175231` | `sharencare_home_carousel` | `20261115190000` |
| `20261118220258` | `add_missing_foreign_key_indexes` | `20261119` |
| `20261118220320` | `optimize_rls_auth_initplans` | `20261119` |
| `20261118220604` | `harden_chat_match_leave_identity_check` | `20261119` |
| `20261118220839` | `harden_campus_profile_and_request_rpcs` | `20261119` |
| `20261124131649` | `event_visibility_scope` | `20261124000100` |
| `20261126072215` | `public_campus_board_preview` | `20261126000100` |
| `20261126072359` | `revoke_anon_private_campus_reads` | `20261126000200` |
| `20261126113553` | `centralize_chat_reports_and_protect_private_chats` | `20261126000900` |
| `20261126113835` | `limit_chat_admin_access_to_reported_messages` | `20261126001000` |
| `20261126115003` | `student_in_app_notifications` | `20261126001100` |
| `20261129114004` | `allow_undated_event_submissions` | `20261129090000` |
| `20261129133941` | `scope_event_submissions_to_college_admins` | `20261129000100` |
| `20261202134939` | `harden_event_poster_college_scope` | `20261202123000` |
| `20261203173036` | `unify_chat_auth_identity` | `20261202000100` |
| `20261203173309` | `chat_private_message_rate_limit` | `20261203000100` |
| `20261203173421` | `attach_private_chat_report_guard` | `20261203000400` |
| `20261203174758` | `prevent_duplicate_private_chat_reports` | `20261203000200` |
| `20261203180716` | `revoke_public_chat_block_trigger_execute` | `20261203000500` |
| `20261203180758` | `optimize_events_rls_initplan` | `20261203000600` |
| `20261203180818` | `index_remaining_auth_user_foreign_keys` | `20261203000700` |
| `20261204152044` | `phase4_college_verification_student_profiles` | `20261130213827` |
| `20261204152117` | `phase4_finalize_student_verification` | `20261130213828` |
| `20261204152134` | `phase4_verification_request_cancellation_status` | `20261130213829` |
| `20261204152145` | `phase4_atomic_email_verification_rate_limit` | `20261130220000` |
| `20261204152159` | `phase4_public_student_profile_ids` | `20261201180000` |
| `20261204153259` | `secure_public_profiles_view` | `20261204210000` |
| `20261204155236` | `phase8_event_registration` | `20261130290000` |
| `20261204155625` | `phase7_profile_avatar_storage_policy_hardening` | `20261204223000` |
| `20261204174817` | `super_admin_student_growth_analytics` | `20261205040000` |
| `20261204174945` | `fix_student_growth_period_truncation` | `20261205050000` |
| `20261204185825` | `profile_role_isolation_privilege_hardening` | `20261205150000` |
| `20261205185720` | `college_admin_mfa_policy` | `20261205060000` |
| `20261205190624` | `club_membership_rejection_status` | `20261206100000` |
| `20261205190723` | `secure_and_audit_club_membership_updates` | `20261206110000` |
| `20261205190844` | `enforce_college_admin_mfa_for_club_management` | `20261206120000` |
| `20261206110910` | `list_college_feature_flags_super_admin_rpc` | `20261206130000` |
| `20261207133543` | `secure_chat_moderation_inbox_actions` | `20261207120000` |
| `20261207133946` | `anon_chat_guest_college_isolation` | `20261207160000` |

### Production ledger rows with no same-name current source

| Live version | Live migration name |
|---|---|
| `20261013144751` | `restrict_security_definer_function_execution` |
| `20261013145355` | `move_admin_helper_to_private_schema` |
| `20261018092215` | `event_submissions_moderation` |
| `20261018092242` | `event_submission_poster_uploads` |
| `20261019131753` | `harden_event_submission_validation` |
| `20261019133145` | `harden_event_submission_rules_v2` |
| `20261026113915` | `create_anonymous_chat_tables` |
| `20261026114553` | `enable_realtime_for_anonymous_chat_messages` |
| `20261026115406` | `restrict_chat_policies_to_anonymous_sessions` |
| `20261026115754` | `add_admin_moderation_policies_for_chat` |
| `20261026120912` | `chat_admin_read_messages_policy` |
| `20261028122724` | `hapn_random_private_chat` |
| `20261028122758` | `hapn_private_chat_realtime` |
| `20261028123005` | `hapn_private_chat_reports` |
| `20261028123115` | `hapn_random_chat_queue_stability` |
| `20261028145405` | `hapn_chat_community_and_expiry` |
| `20261029182131` | `add_group_chat_message_replies` |
| `20261115063034` | `fix_ensure_campus_member_user_id_ambiguity` |
| `20261115065644` | `campus_board_post_image_storage` |
| `20261115065714` | `campus_connect_security_fixes` |
| `20261115171720` | `allow_anonymous_chat_signup_without_campus_email` |
| `20261117043409` | `campus_board_college_scoped_push_deliveries` |
| `20261118220926` | `correct_campus_rpc_nullif_coalesce_calls` |
| `20261126072237` | `safe_public_campus_board_feed` |
| `20261126110700` | `share_n_care_college_scoped_public_feed` |
| `20261126111855` | `create_hapn_inbox_and_college_scoped_moderation` |
| `20261126112152` | `route_campus_post_reports_to_hapn_inbox` |
| `20261126112345` | `rate_limit_public_hapn_inbox_submissions` |
| `20261126112444` | `tighten_hapn_inbox_validation_and_admin_updates` |
| `20261126112723` | `enforce_event_report_college_routing` |
| `20261126113628` | `complete_hapn_central_report_routing` |
| `20261127204959` | `fix_campus_member_profile_trim_function` |
| `20261129132713` | `fix_public_event_poster_upload_filename_policy` |
| `20261129132746` | `fix_event_submission_email_validation_constraint` |
| `20261130065308` | `create_fcm_device_tokens` |
| `20261130070455` | `harden_security_definer_trigger_search_paths` |
| `20261130070542` | `restrict_push_delivery_tables_to_service_role` |
| `20261130070828` | `restrict_public_campus_posts_to_public_visibility` |
| `20261130071034` | `strengthen_hapn_inbox_abuse_limits` |
| `20261130071051` | `harden_anonymous_chat_matching_rate_limits` |
| `20261130071120` | `remove_unneeded_anon_table_privileges` |
| `20261130071303` | `preserve_next_chat_flow_with_abuse_limits` |
| `20261203174721` | `restrict_chat_reports_to_super_admins` |
| `20261203175206` | `enforce_hapn_inbox_reply_metadata` |
| `20261204153518` | `optimize_events_admin_rls_policies` |
| `20261204153533` | `refine_events_rls_jwt_initplan` |
| `20261204153602` | `consolidate_public_reference_select_rls` |
| `20261204153612` | `refine_reference_data_rls_initplans` |
| `20261204153914` | `phase54_campus_and_event_submission_rls` |
| `20261204154022` | `phase55_fests_profiles_rls` |
| `20261204154115` | `phase56_finalize_reference_table_rls` |
| `20261205190253` | `repair_club_event_schema` |
| `20261205190509` | `club_event_workflow_runtime_repair` |

### Current repository migration names absent from production ledger

These files have no same-name production ledger row. This is not automatically a deployment queue: some may be superseded, historically applied under a different name, or unsafe due to prerequisites.

| Repository filename version | Migration name | Source file |
|---|---|---|
| `20261002` | `event_end_featured` | `supabase/migrations/20261002_event_end_featured.sql` |
| `20261003` | `allow_multiple_categories` | `supabase/migrations/20261003_allow_multiple_categories.sql` |
| `20261010` | `all_event_fields_optional` | `supabase/migrations/20261010_all_event_fields_optional.sql` |
| `20261010` | `optional_event_date_time` | `supabase/migrations/20261010_optional_event_date_time.sql` |
| `20261020` | `admin_mfa_hardening` | `supabase/migrations/20261020_admin_mfa_hardening.sql` |
| `20261020` | `event_submission_rate_limit` | `supabase/migrations/20261020_event_submission_rate_limit.sql` |
| `20261021` | `create_fests` | `supabase/migrations/20261021_create_fests.sql` |
| `20261115173000` | `allow_anonymous_chat_signup` | `supabase/migrations/20261115173000_allow_anonymous_chat_signup.sql` |
| `20261117000100` | `campus_board_college_push_deliveries` | `supabase/migrations/20261117000100_campus_board_college_push_deliveries.sql` |
| `20261119000100` | `campus_board_admin_rbac_hardening` | `supabase/migrations/20261119000100_campus_board_admin_rbac_hardening.sql` |
| `20261119000200` | `lock_down_campus_push_deliveries` | `supabase/migrations/20261119000200_lock_down_campus_push_deliveries.sql` |
| `20261119000300` | `pin_security_definer_trigger_search_paths` | `supabase/migrations/20261119000300_pin_security_definer_trigger_search_paths.sql` |
| `20261119000700` | `lock_down_private_chat_report_moderation` | `supabase/migrations/20261119000700_lock_down_private_chat_report_moderation.sql` |
| `20261119000800` | `preserve_chat_reports_on_account_deletion` | `supabase/migrations/20261119000800_preserve_chat_reports_on_account_deletion.sql` |
| `20261119000900` | `snapshot_chat_report_evidence_on_message_delete` | `supabase/migrations/20261119000900_snapshot_chat_report_evidence_on_message_delete.sql` |
| `20261119001000` | `chat_moderator_role_scope` | `supabase/migrations/20261119001000_chat_moderator_role_scope.sql` |
| `20261119001100` | `chat_moderation_audit_log` | `supabase/migrations/20261119001100_chat_moderation_audit_log.sql` |
| `20261119001200` | `chat_moderation_audit_truncate_hardening` | `supabase/migrations/20261119001200_chat_moderation_audit_truncate_hardening.sql` |
| `20261119001300` | `harden_security_definer_trigger_search_path` | `supabase/migrations/20261119001300_harden_security_definer_trigger_search_path.sql` |
| `20261119001400` | `lock_down_chat_match_queue_truncate` | `supabase/migrations/20261119001400_lock_down_chat_match_queue_truncate.sql` |
| `20261119001500` | `cascade_chat_queue_on_conversation_delete` | `supabase/migrations/20261119001500_cascade_chat_queue_on_conversation_delete.sql` |
| `20261119001600` | `scope_event_submission_moderation_to_super_admin` | `supabase/migrations/20261119001600_scope_event_submission_moderation_to_super_admin.sql` |
| `20261126000300` | `share_n_care_college_scoping` | `supabase/migrations/20261126000300_share_n_care_college_scoping.sql` |
| `20261126000400` | `hapn_inbox` | `supabase/migrations/20261126000400_hapn_inbox.sql` |
| `20261126000500` | `route_campus_reports_to_inbox` | `supabase/migrations/20261126000500_route_campus_reports_to_inbox.sql` |
| `20261126000600` | `hapn_inbox_rate_limit` | `supabase/migrations/20261126000600_hapn_inbox_rate_limit.sql` |
| `20261126000700` | `hapn_inbox_column_permissions` | `supabase/migrations/20261126000700_hapn_inbox_column_permissions.sql` |
| `20261126000800` | `enforce_event_report_routing` | `supabase/migrations/20261126000800_enforce_event_report_routing.sql` |
| `20261129120000` | `college_scoped_event_submission_review` | `supabase/migrations/20261129120000_college_scoped_event_submission_review.sql` |
| `20261130000200` | `phase3_admin_mfa_enforcement` | `supabase/migrations/20261130000200_phase3_admin_mfa_enforcement.sql` |
| `20261130000300` | `phase3_inactive_admin_mfa_guard` | `supabase/migrations/20261130000300_phase3_inactive_admin_mfa_guard.sql` |
| `20261130000400` | `phase3_admin_session_revocation` | `supabase/migrations/20261130000400_phase3_admin_session_revocation.sql` |
| `20261130000500` | `phase3_edge_live_session_guard` | `supabase/migrations/20261130000500_phase3_edge_live_session_guard.sql` |
| `20261130160000` | `route_campus_reports_to_post_college` | `supabase/migrations/20261130160000_route_campus_reports_to_post_college.sql` |
| `20261130170000` | `restore_chat_moderation_security` | `supabase/migrations/20261130170000_restore_chat_moderation_security.sql` |
| `20261130180000` | `inbox_turnstile_server_verification` | `supabase/migrations/20261130180000_inbox_turnstile_server_verification.sql` |
| `20261130230000` | `phase5_anonymous_chat_block_controls` | `supabase/migrations/20261130230000_phase5_anonymous_chat_block_controls.sql` |
| `20261130240000` | `phase6_super_admin_controls` | `supabase/migrations/20261130240000_phase6_super_admin_controls.sql` |
| `20261130245000` | `phase5_chat_report_retention_and_privilege_hardening` | `supabase/migrations/20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql` |
| `20261130250000` | `phase7_college_staff_and_clubs` | `supabase/migrations/20261130250000_phase7_college_staff_and_clubs.sql` |
| `20261130260000` | `phase7_staff_invitation_management` | `supabase/migrations/20261130260000_phase7_staff_invitation_management.sql` |
| `20261130270000` | `phase7_verified_student_club_join_requests` | `supabase/migrations/20261130270000_phase7_verified_student_club_join_requests.sql` |
| `20261130280000` | `phase7_club_membership_rejections` | `supabase/migrations/20261130280000_phase7_club_membership_rejections.sql` |
| `20261130300000` | `phase9_qr_attendance` | `supabase/migrations/20261130300000_phase9_qr_attendance.sql` |
| `20261201000100` | `campus_post_identity_forward_hardening` | `supabase/migrations/20261201000100_campus_post_identity_forward_hardening.sql` |
| `20261201100000` | `phase_event_submission_rate_limit` | `supabase/migrations/20261201100000_phase_event_submission_rate_limit.sql` |
| `20261201110000` | `phase3_event_submission_review_mfa_guard` | `supabase/migrations/20261201110000_phase3_event_submission_review_mfa_guard.sql` |
| `20261201120000` | `revoke_browser_truncate_public` | `supabase/migrations/20261201120000_revoke_browser_truncate_public.sql` |
| `20261201130000` | `revoke_browser_reference_trigger` | `supabase/migrations/20261201130000_revoke_browser_reference_trigger.sql` |
| `20261201140000` | `revoke_unused_anon_dml` | `supabase/migrations/20261201140000_revoke_unused_anon_dml.sql` |
| `20261201150000` | `harden_internal_function_execute` | `supabase/migrations/20261201150000_harden_internal_function_execute.sql` |
| `20261201160000` | `chat_community_abuse_and_private_report_guard` | `supabase/migrations/20261201160000_chat_community_abuse_and_private_report_guard.sql` |
| `20261201170000` | `phase5_restore_matchmaking_rate_limits` | `supabase/migrations/20261201170000_phase5_restore_matchmaking_rate_limits.sql` |
| `20261201190000` | `phase19_profile_avatar_storage` | `supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql` |
| `20261202000200` | `enforce_anon_least_privilege_defaults` | `supabase/migrations/20261202000200_enforce_anon_least_privilege_defaults.sql` |
| `20261202160000` | `phase4_atomic_manual_verification_requests` | `supabase/migrations/20261202160000_phase4_atomic_manual_verification_requests.sql` |
| `20261203000300` | `hapn_inbox_reply_metadata_guard` | `supabase/migrations/20261203000300_hapn_inbox_reply_metadata_guard.sql` |
| `20261204233000` | `split_college_public_read_policy` | `supabase/migrations/20261204233000_split_college_public_read_policy.sql` |
| `20261205010000` | `college_feature_access_enforcement` | `supabase/migrations/20261205010000_college_feature_access_enforcement.sql` |
| `20261205020000` | `gate_chat_match_rpc` | `supabase/migrations/20261205020000_gate_chat_match_rpc.sql` |
| `20261205030000` | `feature_gate_use_current_profile_college` | `supabase/migrations/20261205030000_feature_gate_use_current_profile_college.sql` |
| `20261205070000` | `club_event_publishing_permissions` | `supabase/migrations/20261205070000_club_event_publishing_permissions.sql` |
| `20261205080000` | `club_event_poster_access` | `supabase/migrations/20261205080000_club_event_poster_access.sql` |
| `20261205090000` | `harden_club_event_authorization` | `supabase/migrations/20261205090000_harden_club_event_authorization.sql` |
| `20261205100000` | `club_event_live_session_helpers` | `supabase/migrations/20261205100000_club_event_live_session_helpers.sql` |
| `20261205110000` | `club_lead_event_delete_scope` | `supabase/migrations/20261205110000_club_lead_event_delete_scope.sql` |
| `20261205120000` | `club_event_integrity_and_audit` | `supabase/migrations/20261205120000_club_event_integrity_and_audit.sql` |
| `20261205130000` | `respect_college_mfa_for_club_event_controls` | `supabase/migrations/20261205130000_respect_college_mfa_for_club_event_controls.sql` |
| `20261205140000` | `require_active_student_for_club_event_access` | `supabase/migrations/20261205140000_require_active_student_for_club_event_access.sql` |
| `20261206193000` | `db04_event_submission_rate_limit` | `supabase/migrations/20261206193000_db04_event_submission_rate_limit.sql` |

### Duplicate production history entry

- `remove_fest_activity_limit`: `20261020212123` and `20261020212316`.

Do not delete either ledger row or alter either version without recovering the original migration source and verifying its effect.

## Current read-only schema evidence

A fresh catalog query found these related public tables present:
- `admin_audit_log`, `college_feature_flags`, `college_verification_requests`, `college_verification_tokens`
- `chat_user_blocks`, `chat_moderation_audit`
- `clubs`, `club_memberships`, `club_event_publish_policies`
- `event_registrations`

The following expected names were not found in `public` at inspection:
- `platform_settings`
- `college_staff`, `college_staff_invitations`, `club_join_requests`
- `event_attendance_sessions`, `event_attendance_challenges`, `event_attendance_records`

Related live RPCs include student verification, college feature flags, club event publishing and Super Admin student analytics. Presence of an object alone does not prove a migration's complete SQL effect, policy correctness, or dependency chain. The absence list is scoped to exact table names in the public schema; it does not prove there are no differently named equivalents.

## Reconciliation decision

**Status: not reconciled; do not run migration repair or db push.**

Required next steps:

1. Recover historical SQL bodies for the 53 production rows missing same-name current source from Git history, merged PRs, backups, or archived migration bundles. Preserve provenance (commit/PR/blob SHA).
2. For each of the 52 same-name/different-version candidates, compare original SQL bodies and resulting catalog state: tables, columns, constraints, indexes, policies, grants, functions, triggers, storage policies and publications.
3. Assign every repository file exactly one disposition: exact applied, applied under verified alias, superseded by a named forward migration, genuinely unapplied, or unresolved.
4. Resolve the duplicate `remove_fest_activity_limit` history row only after recovering both original SQL sources and confirming their effects; no blind deletion or version rewrite.
5. Build an ordered, dependency-aware forward-only migration plan for genuinely missing effects. Existing migration files should not be timestamp-renamed to fit the hosted ledger.
6. Run a trusted local Supabase CLI inventory and `db push --dry-run` against this exact project after the classification matrix is complete. Stop on any unexpected or out-of-order proposal.
7. Only after separate explicit production approval, verify backup/restore readiness, apply reviewed forward migrations in dependency order, then verify live effects and dependent Edge Functions.

## Important

This report supersedes the inventory counts in the older `PRODUCTION_MIGRATION_RECONCILIATION_2026-11-30.md` for the 9 December snapshot. That older report contains useful historical source recovery and dependency analysis; retain it as historical evidence and do not overwrite it.

### Additional Phase 3 and later-phase catalog check (9 December)

A follow-up read-only catalog query confirmed:
- `public.require_admin_aal2_for_sensitive_writes()` is present.
- `public.require_live_admin_session_for_sensitive_writes()` and `public.is_live_auth_session(uuid,uuid)` were not returned by the catalog query.
- No public `platform_settings` or QR attendance session/challenge/record tables were found.
- `public.chat_user_blocks`, `public.chat_moderation_audit`, `public.clubs`, `public.club_memberships`, and `public.club_event_publish_policies` were found.
- The earlier read-only query also found the Phase 4 verification request/token tables and `public.event_registrations`.

This mixed state means a phase label or one helper function is not sufficient evidence that a complete migration chain is activated. In particular, do not infer that the full Phase 3 live-session chain is installed merely because the AAL2 helper exists. Re-check every trigger, ACL, helper body, and dependent Edge Function before activation.
