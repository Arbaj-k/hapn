# Supabase migration history reconciliation snapshot

Date: 2026-12-02
Repository: `Arbaj-k/hapn` branch `main`
Supabase project: `xeablvxtlxdwuiiawsgq`

## Read-only inventory

- Repository SQL migration files: **89**
- Hosted `supabase_migrations.schema_migrations` entries: **70**
- Exact migration-name matches (timestamp ignored): **27**
- Repository names absent from hosted ledger: **62**
- Hosted ledger names absent from repository: **42**
- Duplicate hosted migration names: **1** (`remove_fest_activity_limit`, versions `20261020212123`, `20261020212316`)

This is a metadata comparison only. A name mismatch does **not** prove a migration's SQL was not applied; an exact name match does **not** prove the SQL contents are identical. No production DDL or migration-ledger changes were made.

## Exact name matches

- `add_fest_activities`: repo `20261021_add_fest_activities.sql`; hosted version(s) `20261020203653`
- `add_fest_registration_link`: repo `20261021_add_fest_registration_link.sql`; hosted version(s) `20261020210045`
- `remove_fest_activity_limit`: repo `20261021_remove_fest_activity_limit.sql`; hosted version(s) `20261020212123, 20261020212316`
- `multi_college_platform`: repo `20261112_multi_college_platform.sql`; hosted version(s) `20261112084941`
- `fest_carousel_order`: repo `20261114_fest_carousel_order.sql`; hosted version(s) `20261113190526`
- `fests_college_admin_permissions`: repo `20261114_fests_college_admin_permissions.sql`; hosted version(s) `20261113190954`
- `campus_board_email_domains`: repo `20261115000000_campus_board_email_domains.sql`; hosted version(s) `20261115052100`
- `campus_board_posts`: repo `20261115000100_campus_board_posts.sql`; hosted version(s) `20261115052106`
- `campus_connect_original_backend`: repo `20261115000300_campus_connect_original_backend.sql`; hosted version(s) `20261115065431`
- `security_function_grants`: repo `20261115000400_security_function_grants.sql`; hosted version(s) `20261115081250`
- `privacy_hardening_campus_board`: repo `20261115000500_privacy_hardening_campus_board.sql`; hosted version(s) `20261115082820`
- `disable_event_archive`: repo `20261115000600_disable_event_archive.sql`; hosted version(s) `20261115084023`
- `sharencare_home_carousel`: repo `20261115190000_sharencare_home_carousel.sql`; hosted version(s) `20261115175231`
- `add_missing_foreign_key_indexes`: repo `20261119_add_missing_foreign_key_indexes.sql`; hosted version(s) `20261118220258`
- `harden_campus_profile_and_request_rpcs`: repo `20261119_harden_campus_profile_and_request_rpcs.sql`; hosted version(s) `20261118220839`
- `harden_chat_match_leave_identity_check`: repo `20261119_harden_chat_match_leave_identity_check.sql`; hosted version(s) `20261118220604`
- `optimize_rls_auth_initplans`: repo `20261119_optimize_rls_auth_initplans.sql`; hosted version(s) `20261118220320`
- `event_visibility_scope`: repo `20261124000100_event_visibility_scope.sql`; hosted version(s) `20261124131649`
- `public_campus_board_preview`: repo `20261126000100_public_campus_board_preview.sql`; hosted version(s) `20261126072215`
- `revoke_anon_private_campus_reads`: repo `20261126000200_revoke_anon_private_campus_reads.sql`; hosted version(s) `20261126072359`
- `centralize_chat_reports_and_protect_private_chats`: repo `20261126000900_centralize_chat_reports_and_protect_private_chats.sql`; hosted version(s) `20261126113553`
- `limit_chat_admin_access_to_reported_messages`: repo `20261126001000_limit_chat_admin_access_to_reported_messages.sql`; hosted version(s) `20261126113835`
- `student_in_app_notifications`: repo `20261126001100_student_in_app_notifications.sql`; hosted version(s) `20261126115003`
- `scope_event_submissions_to_college_admins`: repo `20261129000100_scope_event_submissions_to_college_admins.sql`; hosted version(s) `20261129133941`
- `allow_undated_event_submissions`: repo `20261129090000_allow_undated_event_submissions.sql`; hosted version(s) `20261129114004`
- `phase2_security_audit_and_feature_flags`: repo `20261130213826_phase2_security_audit_and_feature_flags.sql`; hosted version(s) `20261130213826`
- `harden_event_poster_college_scope`: repo `20261202123000_harden_event_poster_college_scope.sql`; hosted version(s) `20261202134939`

## Repository migration names not present in hosted ledger

- `20261002_event_end_featured.sql` (name: event_end_featured)
- `20261003_allow_multiple_categories.sql` (name: allow_multiple_categories)
- `20261010_all_event_fields_optional.sql` (name: all_event_fields_optional)
- `20261010_optional_event_date_time.sql` (name: optional_event_date_time)
- `20261020_admin_mfa_hardening.sql` (name: admin_mfa_hardening)
- `20261020_event_submission_rate_limit.sql` (name: event_submission_rate_limit)
- `20261021_create_fests.sql` (name: create_fests)
- `20261115173000_allow_anonymous_chat_signup.sql` (name: allow_anonymous_chat_signup)
- `20261117000100_campus_board_college_push_deliveries.sql` (name: campus_board_college_push_deliveries)
- `20261119000100_campus_board_admin_rbac_hardening.sql` (name: campus_board_admin_rbac_hardening)
- `20261119000200_lock_down_campus_push_deliveries.sql` (name: lock_down_campus_push_deliveries)
- `20261119000300_pin_security_definer_trigger_search_paths.sql` (name: pin_security_definer_trigger_search_paths)
- `20261119000700_lock_down_private_chat_report_moderation.sql` (name: lock_down_private_chat_report_moderation)
- `20261119000800_preserve_chat_reports_on_account_deletion.sql` (name: preserve_chat_reports_on_account_deletion)
- `20261119000900_snapshot_chat_report_evidence_on_message_delete.sql` (name: snapshot_chat_report_evidence_on_message_delete)
- `20261119001000_chat_moderator_role_scope.sql` (name: chat_moderator_role_scope)
- `20261119001100_chat_moderation_audit_log.sql` (name: chat_moderation_audit_log)
- `20261119001200_chat_moderation_audit_truncate_hardening.sql` (name: chat_moderation_audit_truncate_hardening)
- `20261119001300_harden_security_definer_trigger_search_path.sql` (name: harden_security_definer_trigger_search_path)
- `20261119001400_lock_down_chat_match_queue_truncate.sql` (name: lock_down_chat_match_queue_truncate)
- `20261119001500_cascade_chat_queue_on_conversation_delete.sql` (name: cascade_chat_queue_on_conversation_delete)
- `20261119001600_scope_event_submission_moderation_to_super_admin.sql` (name: scope_event_submission_moderation_to_super_admin)
- `20261126000300_share_n_care_college_scoping.sql` (name: share_n_care_college_scoping)
- `20261126000400_hapn_inbox.sql` (name: hapn_inbox)
- `20261126000500_route_campus_reports_to_inbox.sql` (name: route_campus_reports_to_inbox)
- `20261126000600_hapn_inbox_rate_limit.sql` (name: hapn_inbox_rate_limit)
- `20261126000700_hapn_inbox_column_permissions.sql` (name: hapn_inbox_column_permissions)
- `20261126000800_enforce_event_report_routing.sql` (name: enforce_event_report_routing)
- `20261129120000_college_scoped_event_submission_review.sql` (name: college_scoped_event_submission_review)
- `20261130000200_phase3_admin_mfa_enforcement.sql` (name: phase3_admin_mfa_enforcement)
- `20261130000300_phase3_inactive_admin_mfa_guard.sql` (name: phase3_inactive_admin_mfa_guard)
- `20261130000400_phase3_admin_session_revocation.sql` (name: phase3_admin_session_revocation)
- `20261130000500_phase3_edge_live_session_guard.sql` (name: phase3_edge_live_session_guard)
- `20261130160000_route_campus_reports_to_post_college.sql` (name: route_campus_reports_to_post_college)
- `20261130170000_restore_chat_moderation_security.sql` (name: restore_chat_moderation_security)
- `20261130180000_inbox_turnstile_server_verification.sql` (name: inbox_turnstile_server_verification)
- `20261130213827_phase4_college_verification_student_profiles.sql` (name: phase4_college_verification_student_profiles)
- `20261130213828_phase4_finalize_student_verification.sql` (name: phase4_finalize_student_verification)
- `20261130213829_phase4_verification_request_cancellation_status.sql` (name: phase4_verification_request_cancellation_status)
- `20261130220000_phase4_atomic_email_verification_rate_limit.sql` (name: phase4_atomic_email_verification_rate_limit)
- `20261130230000_phase5_anonymous_chat_block_controls.sql` (name: phase5_anonymous_chat_block_controls)
- `20261130240000_phase6_super_admin_controls.sql` (name: phase6_super_admin_controls)
- `20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql` (name: phase5_chat_report_retention_and_privilege_hardening)
- `20261130250000_phase7_college_staff_and_clubs.sql` (name: phase7_college_staff_and_clubs)
- `20261130260000_phase7_staff_invitation_management.sql` (name: phase7_staff_invitation_management)
- `20261130270000_phase7_verified_student_club_join_requests.sql` (name: phase7_verified_student_club_join_requests)
- `20261130280000_phase7_club_membership_rejections.sql` (name: phase7_club_membership_rejections)
- `20261130290000_phase8_event_registration.sql` (name: phase8_event_registration)
- `20261130300000_phase9_qr_attendance.sql` (name: phase9_qr_attendance)
- `20261201000100_campus_post_identity_forward_hardening.sql` (name: campus_post_identity_forward_hardening)
- `20261201100000_phase_event_submission_rate_limit.sql` (name: phase_event_submission_rate_limit)
- `20261201110000_phase3_event_submission_review_mfa_guard.sql` (name: phase3_event_submission_review_mfa_guard)
- `20261201120000_revoke_browser_truncate_public.sql` (name: revoke_browser_truncate_public)
- `20261201130000_revoke_browser_reference_trigger.sql` (name: revoke_browser_reference_trigger)
- `20261201140000_revoke_unused_anon_dml.sql` (name: revoke_unused_anon_dml)
- `20261201150000_harden_internal_function_execute.sql` (name: harden_internal_function_execute)
- `20261201160000_chat_community_abuse_and_private_report_guard.sql` (name: chat_community_abuse_and_private_report_guard)
- `20261201170000_phase5_restore_matchmaking_rate_limits.sql` (name: phase5_restore_matchmaking_rate_limits)
- `20261201180000_phase4_public_student_profile_ids.sql` (name: phase4_public_student_profile_ids)
- `20261201190000_phase19_profile_avatar_storage.sql` (name: phase19_profile_avatar_storage)
- `20261202000100_unify_chat_auth_identity.sql` (name: unify_chat_auth_identity)
- `20261202000200_enforce_anon_least_privilege_defaults.sql` (name: enforce_anon_least_privilege_defaults)

## Hosted ledger names not present in repository

- `restrict_security_definer_function_execution` (version(s): 20261013144751)
- `move_admin_helper_to_private_schema` (version(s): 20261013145355)
- `event_submissions_moderation` (version(s): 20261018092215)
- `event_submission_poster_uploads` (version(s): 20261018092242)
- `harden_event_submission_validation` (version(s): 20261019131753)
- `harden_event_submission_rules_v2` (version(s): 20261019133145)
- `create_anonymous_chat_tables` (version(s): 20261026113915)
- `enable_realtime_for_anonymous_chat_messages` (version(s): 20261026114553)
- `restrict_chat_policies_to_anonymous_sessions` (version(s): 20261026115406)
- `add_admin_moderation_policies_for_chat` (version(s): 20261026115754)
- `chat_admin_read_messages_policy` (version(s): 20261026120912)
- `hapn_random_private_chat` (version(s): 20261028122724)
- `hapn_private_chat_realtime` (version(s): 20261028122758)
- `hapn_private_chat_reports` (version(s): 20261028123005)
- `hapn_random_chat_queue_stability` (version(s): 20261028123115)
- `hapn_chat_community_and_expiry` (version(s): 20261028145405)
- `add_group_chat_message_replies` (version(s): 20261029182131)
- `fix_ensure_campus_member_user_id_ambiguity` (version(s): 20261115063034)
- `campus_board_post_image_storage` (version(s): 20261115065644)
- `campus_connect_security_fixes` (version(s): 20261115065714)
- `allow_anonymous_chat_signup_without_campus_email` (version(s): 20261115171720)
- `campus_board_college_scoped_push_deliveries` (version(s): 20261117043409)
- `correct_campus_rpc_nullif_coalesce_calls` (version(s): 20261118220926)
- `safe_public_campus_board_feed` (version(s): 20261126072237)
- `share_n_care_college_scoped_public_feed` (version(s): 20261126110700)
- `create_hapn_inbox_and_college_scoped_moderation` (version(s): 20261126111855)
- `route_campus_post_reports_to_hapn_inbox` (version(s): 20261126112152)
- `rate_limit_public_hapn_inbox_submissions` (version(s): 20261126112345)
- `tighten_hapn_inbox_validation_and_admin_updates` (version(s): 20261126112444)
- `enforce_event_report_college_routing` (version(s): 20261126112723)
- `complete_hapn_central_report_routing` (version(s): 20261126113628)
- `fix_campus_member_profile_trim_function` (version(s): 20261127204959)
- `fix_public_event_poster_upload_filename_policy` (version(s): 20261129132713)
- `fix_event_submission_email_validation_constraint` (version(s): 20261129132746)
- `create_fcm_device_tokens` (version(s): 20261130065308)
- `harden_security_definer_trigger_search_paths` (version(s): 20261130070455)
- `restrict_push_delivery_tables_to_service_role` (version(s): 20261130070542)
- `restrict_public_campus_posts_to_public_visibility` (version(s): 20261130070828)
- `strengthen_hapn_inbox_abuse_limits` (version(s): 20261130071034)
- `harden_anonymous_chat_matching_rate_limits` (version(s): 20261130071051)
- `remove_unneeded_anon_table_privileges` (version(s): 20261130071120)
- `preserve_next_chat_flow_with_abuse_limits` (version(s): 20261130071303)

## Activation gate

Do not run `supabase db push`, manually insert migration-ledger rows, or apply Phase 4/8/9 migrations until each unmatched entry is reconciled against actual production schema, function definitions, policies, triggers, storage objects, and migration SQL. Obtain and verify a full production backup/restore first. The free-plan CSV exports are not a full database backup.
