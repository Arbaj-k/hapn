# Phase 24 — Full Migration Inventory & Dependency Reconciliation

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`, branch `main`  
Supabase project: `xeablvxtlxdwuiiawsgq`

## Scope and counting rule

This inventory counts only files matching `supabase/migrations/NNNNNNNNNNNNNN_name.sql` in the GitHub `main` tree at the time of inspection. It compares them with the live hosted `supabase_migrations.schema_migrations` rows returned by the Supabase migration inventory API. Non-timestamped SQL helpers and files outside `supabase/migrations/` are excluded.

## Current counts

| Measure | Count |
|---|---:|
| Timestamped migration files on main | 71 |
| Hosted migration ledger rows | 69 |
| Exact version matches | 1 |
| Exact version + name matches | 1 |
| Current source filenames whose name appears in ledger | 16 |
| Current source filenames with no ledger name match | 55 |
| Ledger rows with no current source file at the same version | 68 |
| Duplicate source version IDs | 0 |
| Duplicate source migration names | 0 |
| Duplicate names in hosted ledger | 1 |

The one exact version/name match is `20261130213826_phase2_security_audit_and_feature_flags.sql`.

## Interpretation: three different evidence classes

### A. Same-name candidates (not body-verified)

The following current source files have a filename stem matching a hosted ledger name, but their version IDs differ. These are candidate historical correspondences only. They must not be automatically treated as applied or skipped.

- Source `supabase/migrations/20261115000000_campus_board_email_domains.sql` (version `20261115000000`) ↔ ledger `20261115052100 campus_board_email_domains`
- Source `supabase/migrations/20261115000100_campus_board_posts.sql` (version `20261115000100`) ↔ ledger `20261115052106 campus_board_posts`
- Source `supabase/migrations/20261115000300_campus_connect_original_backend.sql` (version `20261115000300`) ↔ ledger `20261115065431 campus_connect_original_backend`
- Source `supabase/migrations/20261115000400_security_function_grants.sql` (version `20261115000400`) ↔ ledger `20261115081250 security_function_grants`
- Source `supabase/migrations/20261115000500_privacy_hardening_campus_board.sql` (version `20261115000500`) ↔ ledger `20261115082820 privacy_hardening_campus_board`
- Source `supabase/migrations/20261115000600_disable_event_archive.sql` (version `20261115000600`) ↔ ledger `20261115084023 disable_event_archive`
- Source `supabase/migrations/20261115190000_sharencare_home_carousel.sql` (version `20261115190000`) ↔ ledger `20261115175231 sharencare_home_carousel`
- Source `supabase/migrations/20261124000100_event_visibility_scope.sql` (version `20261124000100`) ↔ ledger `20261124131649 event_visibility_scope`
- Source `supabase/migrations/20261126000100_public_campus_board_preview.sql` (version `20261126000100`) ↔ ledger `20261126072215 public_campus_board_preview`
- Source `supabase/migrations/20261126000200_revoke_anon_private_campus_reads.sql` (version `20261126000200`) ↔ ledger `20261126072359 revoke_anon_private_campus_reads`
- Source `supabase/migrations/20261126000900_centralize_chat_reports_and_protect_private_chats.sql` (version `20261126000900`) ↔ ledger `20261126113553 centralize_chat_reports_and_protect_private_chats`
- Source `supabase/migrations/20261126001000_limit_chat_admin_access_to_reported_messages.sql` (version `20261126001000`) ↔ ledger `20261126113835 limit_chat_admin_access_to_reported_messages`
- Source `supabase/migrations/20261126001100_student_in_app_notifications.sql` (version `20261126001100`) ↔ ledger `20261126115003 student_in_app_notifications`
- Source `supabase/migrations/20261129000100_scope_event_submissions_to_college_admins.sql` (version `20261129000100`) ↔ ledger `20261129133941 scope_event_submissions_to_college_admins`
- Source `supabase/migrations/20261129090000_allow_undated_event_submissions.sql` (version `20261129090000`) ↔ ledger `20261129114004 allow_undated_event_submissions`
- Source `supabase/migrations/20261130213826_phase2_security_audit_and_feature_flags.sql` (version `20261130213826`) ↔ ledger `20261130213826 phase2_security_audit_and_feature_flags`

### B. Current source names absent from hosted ledger

These 55 files have no same-name hosted row:

- `supabase/migrations/20261115173000_allow_anonymous_chat_signup.sql`
- `supabase/migrations/20261117000100_campus_board_college_push_deliveries.sql`
- `supabase/migrations/20261119000100_campus_board_admin_rbac_hardening.sql`
- `supabase/migrations/20261119000200_lock_down_campus_push_deliveries.sql`
- `supabase/migrations/20261119000300_pin_security_definer_trigger_search_paths.sql`
- `supabase/migrations/20261119000700_lock_down_private_chat_report_moderation.sql`
- `supabase/migrations/20261119000800_preserve_chat_reports_on_account_deletion.sql`
- `supabase/migrations/20261119000900_snapshot_chat_report_evidence_on_message_delete.sql`
- `supabase/migrations/20261119001000_chat_moderator_role_scope.sql`
- `supabase/migrations/20261119001100_chat_moderation_audit_log.sql`
- `supabase/migrations/20261119001200_chat_moderation_audit_truncate_hardening.sql`
- `supabase/migrations/20261119001300_harden_security_definer_trigger_search_path.sql`
- `supabase/migrations/20261119001400_lock_down_chat_match_queue_truncate.sql`
- `supabase/migrations/20261119001500_cascade_chat_queue_on_conversation_delete.sql`
- `supabase/migrations/20261119001600_scope_event_submission_moderation_to_super_admin.sql`
- `supabase/migrations/20261126000300_share_n_care_college_scoping.sql`
- `supabase/migrations/20261126000400_hapn_inbox.sql`
- `supabase/migrations/20261126000500_route_campus_reports_to_inbox.sql`
- `supabase/migrations/20261126000600_hapn_inbox_rate_limit.sql`
- `supabase/migrations/20261126000700_hapn_inbox_column_permissions.sql`
- `supabase/migrations/20261126000800_enforce_event_report_routing.sql`
- `supabase/migrations/20261129120000_college_scoped_event_submission_review.sql`
- `supabase/migrations/20261130000200_phase3_admin_mfa_enforcement.sql`
- `supabase/migrations/20261130000300_phase3_inactive_admin_mfa_guard.sql`
- `supabase/migrations/20261130000400_phase3_admin_session_revocation.sql`
- `supabase/migrations/20261130000500_phase3_edge_live_session_guard.sql`
- `supabase/migrations/20261130160000_route_campus_reports_to_post_college.sql`
- `supabase/migrations/20261130170000_restore_chat_moderation_security.sql`
- `supabase/migrations/20261130180000_inbox_turnstile_server_verification.sql`
- `supabase/migrations/20261130190000_phase4_college_verification_student_profiles.sql`
- `supabase/migrations/20261130200000_phase4_finalize_student_verification.sql`
- `supabase/migrations/20261130210000_phase4_verification_request_cancellation_status.sql`
- `supabase/migrations/20261130220000_phase4_atomic_email_verification_rate_limit.sql`
- `supabase/migrations/20261130230000_phase5_anonymous_chat_block_controls.sql`
- `supabase/migrations/20261130240000_phase6_super_admin_controls.sql`
- `supabase/migrations/20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql`
- `supabase/migrations/20261130250000_phase7_college_staff_and_clubs.sql`
- `supabase/migrations/20261130260000_phase7_staff_invitation_management.sql`
- `supabase/migrations/20261130270000_phase7_verified_student_club_join_requests.sql`
- `supabase/migrations/20261130280000_phase7_club_membership_rejections.sql`
- `supabase/migrations/20261130290000_phase8_event_registration.sql`
- `supabase/migrations/20261130300000_phase9_qr_attendance.sql`
- `supabase/migrations/20261201000100_campus_post_identity_forward_hardening.sql`
- `supabase/migrations/20261201100000_phase_event_submission_rate_limit.sql`
- `supabase/migrations/20261201110000_phase3_event_submission_review_mfa_guard.sql`
- `supabase/migrations/20261201120000_revoke_browser_truncate_public.sql`
- `supabase/migrations/20261201130000_revoke_browser_reference_trigger.sql`
- `supabase/migrations/20261201140000_revoke_unused_anon_dml.sql`
- `supabase/migrations/20261201150000_harden_internal_function_execute.sql`
- `supabase/migrations/20261201160000_chat_community_abuse_and_private_report_guard.sql`
- `supabase/migrations/20261201170000_phase5_restore_matchmaking_rate_limits.sql`
- `supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql`
- `supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql`
- `supabase/migrations/20261202000100_unify_chat_auth_identity.sql`
- `supabase/migrations/20261202000200_enforce_anon_least_privilege_defaults.sql`

This does not prove each file is unapplied: an earlier file may have a different name, or its effect may have been applied manually/through another migration. It means there is no direct same-name ledger evidence.

### C. Hosted ledger rows with no same-version current file

These 68 ledger entries have no file in current `main` with the same version:

- `20261013144751 restrict_security_definer_function_execution`
- `20261013145355 move_admin_helper_to_private_schema`
- `20261018092215 event_submissions_moderation`
- `20261018092242 event_submission_poster_uploads`
- `20261019131753 harden_event_submission_validation`
- `20261019133145 harden_event_submission_rules_v2`
- `20261020203653 add_fest_activities`
- `20261020210045 add_fest_registration_link`
- `20261020212123 remove_fest_activity_limit`
- `20261020212316 remove_fest_activity_limit`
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
- `20261112084941 multi_college_platform`
- `20261113190526 fest_carousel_order`
- `20261113190954 fests_college_admin_permissions`
- `20261115052100 campus_board_email_domains`
- `20261115052106 campus_board_posts`
- `20261115063034 fix_ensure_campus_member_user_id_ambiguity`
- `20261115065431 campus_connect_original_backend`
- `20261115065644 campus_board_post_image_storage`
- `20261115065714 campus_connect_security_fixes`
- `20261115081250 security_function_grants`
- `20261115082820 privacy_hardening_campus_board`
- `20261115084023 disable_event_archive`
- `20261115171720 allow_anonymous_chat_signup_without_campus_email`
- `20261115175231 sharencare_home_carousel`
- `20261117043409 campus_board_college_scoped_push_deliveries`
- `20261118220258 add_missing_foreign_key_indexes`
- `20261118220320 optimize_rls_auth_initplans`
- `20261118220604 harden_chat_match_leave_identity_check`
- `20261118220839 harden_campus_profile_and_request_rpcs`
- `20261118220926 correct_campus_rpc_nullif_coalesce_calls`
- `20261124131649 event_visibility_scope`
- `20261126072215 public_campus_board_preview`
- `20261126072237 safe_public_campus_board_feed`
- `20261126072359 revoke_anon_private_campus_reads`
- `20261126110700 share_n_care_college_scoped_public_feed`
- `20261126111855 create_hapn_inbox_and_college_scoped_moderation`
- `20261126112152 route_campus_post_reports_to_hapn_inbox`
- `20261126112345 rate_limit_public_hapn_inbox_submissions`
- `20261126112444 tighten_hapn_inbox_validation_and_admin_updates`
- `20261126112723 enforce_event_report_college_routing`
- `20261126113553 centralize_chat_reports_and_protect_private_chats`
- `20261126113628 complete_hapn_central_report_routing`
- `20261126113835 limit_chat_admin_access_to_reported_messages`
- `20261126115003 student_in_app_notifications`
- `20261127204959 fix_campus_member_profile_trim_function`
- `20261129114004 allow_undated_event_submissions`
- `20261129132713 fix_public_event_poster_upload_filename_policy`
- `20261129132746 fix_event_submission_email_validation_constraint`
- `20261129133941 scope_event_submissions_to_college_admins`
- `20261130065308 create_fcm_device_tokens`
- `20261130070455 harden_security_definer_trigger_search_paths`
- `20261130070542 restrict_push_delivery_tables_to_service_role`
- `20261130070828 restrict_public_campus_posts_to_public_visibility`
- `20261130071034 strengthen_hapn_inbox_abuse_limits`
- `20261130071051 harden_anonymous_chat_matching_rate_limits`
- `20261130071120 remove_unneeded_anon_table_privileges`
- `20261130071303 preserve_next_chat_flow_with_abuse_limits`

This does not prove their SQL bodies are lost. They may exist in old Git paths/commits, a deployment artifact, backup, local developer checkout, or a renamed file. The hosted ledger stores version/name metadata, not the complete SQL body.

## Dependency and rollout implications

1. The ledger has one duplicate migration name: `remove_fest_activity_limit`, recorded at versions `20261020212123` and `20261020212316`. Both rows must be independently investigated; a missing live constraint does not identify which body ran or prove both bodies were identical.
2. Current Phase 4 source versions `20261130190000`, `20261130200000`, `20261130210000`, `20261130220000`, and `20261201180000` have no matching hosted ledger entries.
3. Phase 4 depends on the existing Campus Board/profile/admin foundation. Production has the legacy eight-column `profiles` table and legacy Auth trigger; Phase 4 verification tables and public profile view are absent. Do not apply only the trigger fragment.
4. Later Phase 5–9 migrations depend on earlier identity, admin MFA/live-session, Campus Board and event infrastructure. Their timestamp ordering alone is not proof that all dependencies exist.
5. A blanket `db push --include-all`, migration repair, or manual ledger edit would erase important distinctions between known source, candidate name matches, missing historical bodies and already-present live effects.

## Recovery actions and evidence required

For every candidate correspondence, collect:
- original migration file and exact bytes from the commit that was deployed;
- Git commit SHA and blob SHA;
- deployment/CI log showing the version and applied body;
- a schema snapshot around deployment time, if available;
- current live catalog evidence for objects/constraints/policies created by the migration.

For ledger-only versions, search old Git refs and paths, deployment artifacts, developer backups, Supabase CLI logs and database backups. Compare full SQL bodies or cryptographic hashes where available. Do not reconstruct a historic body solely from the migration name.

For source-only files, inspect their object effects in the live database and identify dependencies. Absence of a same-name ledger row is a review item, not an instruction to apply.

## Phase 24 result

**Inventory and candidate crosswalk completed. Global migration history is not reconciled.**

No migration was applied, skipped, repaired, deleted, renamed or marked as applied. No production object, data, trigger, Auth setting, Edge Function, Storage policy, or deployment was changed. No staging branch was created.

The safe next step is to recover exact historical SQL/deployment artifacts and validate candidate body equivalence, then construct a dependency-ordered staging plan. Production migration execution remains blocked.
