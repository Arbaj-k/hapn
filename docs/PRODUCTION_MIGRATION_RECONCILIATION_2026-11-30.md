# Hapn production migration reconciliation — 30 November 2026

## Status and safety boundary

This is a read-only reconciliation of the Hapn production Supabase project `xeablvxtlxdwuiiawsgq` against the repository's `main` branch at commit `d7d38d3c3a8b185c1c4e87f7af41cdcde235ab70` (1 December 2026).

**No production writes were made.** No migration was applied or repaired; no SQL data mutation, Edge Function deployment, secret change, Cloudflare change, merge, or site deployment was performed.

The original inventory below was created on 30 November 2026. The current-main count and activation status are refreshed in the 1 December addendum at the end of this document. It is not safe to call every unmatched row "pending": some changes are already present under a different migration name, some have been superseded, and some historical SQL source is not present in the current migrations directory.

## 1. Inventory

| Measure | Result |
|---|---:|
| SQL files in `main/supabase/migrations` (30 Nov snapshot) | 68 |
| Rows in production `supabase_migrations.schema_migrations` | 68 |
| Distinct production migration names | 67 |
| Current files with an exact normalized name in production history | 25 |
| Current files without an exact normalized name in production history (30 Nov snapshot) | 43 |
| Production history rows without an exact normalized filename in `main` | 42 |
| Duplicate production migration name | 1 |

The highest recorded production version is **`20261130071303`**.

Exact-name matching removes the leading numeric filename prefix and `.sql`, then compares the remainder with the hosted migration `name`. It is a useful inventory key, not proof that two SQL definitions are equivalent.

### Exact-name matches

These files have a same-name production history record. The production version is often different from the filename prefix; do not rewrite either side to make them look alike.

| Repository file | Production version |
|---|---|
| `20261021_add_fest_activities.sql` | `20261020203653` |
| `20261021_add_fest_registration_link.sql` | `20261020210045` |
| `20261021_remove_fest_activity_limit.sql` | `20261020212123`, **and duplicate** `20261020212316` |
| `20261112_multi_college_platform.sql` | `20261112084941` |
| `20261114_fest_carousel_order.sql` | `20261113190526` |
| `20261114_fests_college_admin_permissions.sql` | `20261113190954` |
| `20261115000000_campus_board_email_domains.sql` | `20261115052100` |
| `20261115000100_campus_board_posts.sql` | `20261115052106` |
| `20261115000300_campus_connect_original_backend.sql` | `20261115065431` |
| `20261115000400_security_function_grants.sql` | `20261115081250` |
| `20261115000500_privacy_hardening_campus_board.sql` | `20261115082820` |
| `20261115000600_disable_event_archive.sql` | `20261115084023` |
| `20261115190000_sharencare_home_carousel.sql` | `20261115175231` |
| `20261119_add_missing_foreign_key_indexes.sql` | `20261118220258` |
| `20261119_harden_campus_profile_and_request_rpcs.sql` | `20261118220839` |
| `20261119_harden_chat_match_leave_identity_check.sql` | `20261118220604` |
| `20261119_optimize_rls_auth_initplans.sql` | `20261118220320` |
| `20261124000100_event_visibility_scope.sql` | `20261124131649` |
| `20261126000100_public_campus_board_preview.sql` | `20261126072215` |
| `20261126000200_revoke_anon_private_campus_reads.sql` | `20261126072359` |
| `20261126000900_centralize_chat_reports_and_protect_private_chats.sql` | `20261126113553` |
| `20261126113628_complete_hapn_central_report_routing` | No standalone current file; follows `20261126000900` | Both group/private report AFTER INSERT triggers and inbox status-sync trigger exist; helper functions are SECURITY DEFINER, empty search_path, and not browser-executable | Production completion effect verified; original standalone SQL not in current migration directory |
| `20261126001000_limit_chat_admin_access_to_reported_messages.sql` | `20261126113835` |
| `20261126001100_student_in_app_notifications.sql` | `20261126115003` |
| `20261129000100_scope_event_submissions_to_college_admins.sql` | `20261129133941` |
| `20261129090000_allow_undated_event_submissions.sql` | `20261129114004` |

### Duplicate production history row

The production history contains `remove_fest_activity_limit` twice:
- `20261020212123`
- `20261020212316`

Do not delete either history row, rename the local file, or mark anything applied until the original migration SQL and the resulting schema change have been independently reconciled.

## 2. Same change under a different name — evidence-based candidates

The following are candidate aliases, not automatic migration repairs. A name or a matching table alone is not sufficient to mark a migration applied.

| Current repository file | Production history candidate | Live evidence | Assessment |
|---|---|---|---|
| `20261115173000_allow_anonymous_chat_signup.sql` | `20261115171720_allow_anonymous_chat_signup_without_campus_email` | Live `handle_campus_member_signup()` body matches, including anonymous-user bypass and verified college-domain mapping; auth.users AFTER INSERT trigger is present | Verified function/trigger effect |
| `20261117000100_campus_board_college_push_deliveries.sql` | `20261117043409_campus_board_college_scoped_push_deliveries` | All seven columns, both FKs, PK, checks, college-created index and owner/service_role-only ACL match | Verified table/ACL effect |
| `20261126000300_share_n_care_college_scoping.sql` | `20261126110700_share_n_care_college_scoped_public_feed` | College discovery RPC matches. Live posts RPC adds `visibility='all'` and excludes reported posts, stricter than the local SQL | Production is a hardened replacement; not exact SQL-equivalent |
| `20261126000400_hapn_inbox.sql` | `20261126111855_create_hapn_inbox_and_college_scoped_moderation` | All 18 base columns, primary/foreign keys, checks, base indexes, RLS and college-scoped read/update policies match; production has later chat-report source types and extra rate-limit indexes | Verified base schema/policy effect, with later extensions |
| `20261126000500_route_campus_reports_to_inbox.sql` | `20261126112152_route_campus_post_reports_to_hapn_inbox` | Live trigger is AFTER INSERT on `campus_post_reports`; function body and inbox destination match the local SQL | Verified trigger/function effect |
| `20261126000600_hapn_inbox_rate_limit.sql` | `20261126112345_rate_limit_public_hapn_inbox_submissions` | Local file only limits email to 5/hour without locking. Live RPC is stronger: email 3/hour and 8/day plus signed-in account 5/hour and 12/day, with advisory locks | Hosted row is a stronger replacement, not SQL-equivalent; retain local file as superseded only after original hosted SQL is archived |
| `20261126000700_hapn_inbox_column_permissions.sql` | `20261126112444_tighten_hapn_inbox_validation_and_admin_updates` | Authenticated has SELECT on all inbox columns and UPDATE only on `status`, `admin_reply`, `replied_by`, `replied_at`, `updated_at`; no anon table grants | Verified column-level moderation scope |
| `20261126000800_enforce_event_report_routing.sql` | `20261126112723_enforce_event_report_college_routing` | Live RPC derives college/title from the referenced event, rejects a mismatched supplied college, and restricts source type to `message`/`event_report`; it also includes later stricter throttles | Verified routing behavior with subsequent rate-limit enhancements |
| `20261129120000_college_scoped_event_submission_review.sql` | `20261129133941_scope_event_submissions_to_college_admins` | `event_submissions.college_id`, College Admin scoped read/update policies and Super Admin policy exist | Strong candidate; compare policy predicates and write scopes |
| `20261119000200_lock_down_campus_push_deliveries.sql` | `20261130070542_restrict_push_delivery_tables_to_service_role` | `campus_push_deliveries` ACL shows only owner and service role | Effect appears present |
| `20261119000300_pin_security_definer_trigger_search_paths.sql` and `20261119001300_harden_security_definer_trigger_search_path.sql` | `20261130070455_harden_security_definer_trigger_search_paths` | The three inspected SECURITY DEFINER trigger functions have an empty search_path | Effect appears present; the two local files overlap and should not both be replayed |

The aliases above should be upgraded to **verified** only after comparing exact function definitions, trigger definitions, table constraints, RLS predicates, grants and indexes. Do not run `migration repair` from this table alone.

### Earlier event/admin migration effects verified in the live catalog

- Hosted migrations `restrict_security_definer_function_execution` and `move_admin_helper_to_private_schema` have matching live posture: `private.is_admin()` is SECURITY DEFINER with an empty search_path, authenticated-only EXECUTE, and the `private` schema is not usable by anon. A legacy `public.is_admin()` helper also remains authenticated-callable; no anon EXECUTE was found. The original SQL body for the two hosted migration entries was not recovered, so classify this as effect verified, not SQL equivalence.
- The event poster bucket is public-read, limited to JPEG/PNG/WebP and 5 MiB. Public uploads are restricted by storage RLS to the `submissions` folder and UUID-style filenames; College Admin uploads/updates/deletes are college-folder scoped, and Super Admin policies are separate.
- `event_submissions` has the expected poster URL HTTPS check, submitter email format/length checks, title/name/description/short-description/organizer limits, and nullable date/end-date ordering. Some overlapping legacy CHECK constraints exist; preserve them until the source SQL is fully mapped.

### Historical anonymous/private chat migration effects observed

- The live chat schema contains group rooms/messages/reports, private conversations/messages/reports, matchmaking queue/rate limits, community posts/comments, and reply snapshot columns on group messages.
- Realtime publication includes only `chat_messages` and `chat_private_messages`, matching the intended live message-stream scope.
- Current group/private message INSERT and SELECT policies are limited to anonymous-auth identities and conversation participants; report INSERT is limited to the reporter/participants. No global admin SELECT policy remains on raw message tables.
- Historical hosted migrations `add_admin_moderation_policies_for_chat` and `chat_admin_read_messages_policy` are superseded: the later live policy set removed raw admin history access in favor of report-only inbox review.
- The active hourly `hapn-chat-expiry-hourly` pg_cron job runs as postgres. Community post/comment expiry and old group/private chat cleanup functions are present.
- `chat_match_start(text)` requires an anonymous-auth JWT, serializes matchmaking with an advisory lock, limits new queue joins to 8 per 10 minutes and enforces a 15-second retry interval; existing waiters can poll without consuming attempts. The rate-limit table is RLS-enabled and inaccessible to browser roles. This verifies the effects of the hosted chat abuse-limit migrations.
- `fcm_device_tokens` is RLS-enabled with no client policies or anon/authenticated table grants; only postgres/service_role can access it. The hosted FCM device-token migration's security posture is present.
- The live public Share N Care RPC filters for `visibility='all'` and excludes reported posts. The Inbox RPC has email/account rolling quotas and advisory locks; these confirm the later hosted hardening migrations rather than the older weaker local versions.
- Remaining retention gaps are still live: both report tables have reporter/message `ON DELETE CASCADE`, no message snapshot columns, and the matchmaking queue has no conversation FK. Draft PR #171 addresses these forward-only; it is not production-applied.

## 3. Production schema snapshot

The following was checked using read-only catalog queries.

### Present

- Core `events`, `fests`, `profiles`, `event_submissions`, Campus Board and anonymous/private chat tables.
- **Phase 2 security foundation is applied in production** under hosted ledger row `20261130213826 / phase2_security_audit_and_feature_flags`. Both `admin_audit_log` and `college_feature_flags` exist with RLS enabled. `admin_audit_log` has 8 columns, 4 indexes and 3 constraints; `college_feature_flags` has 8 columns, 4 indexes and 5 constraints. Live policies match Super Admin-only audit reads and enabled-flag public reads/Super Admin management. Audit triggers are present on profiles, colleges, Inbox updates and feature flags. Both audit helper functions use empty `search_path`; the feature-flag setter is SECURITY DEFINER with empty `search_path` and authenticated-only EXECUTE. Browser roles have no direct table-write grants; service-role audit access is present.
- `events` already has `end_date`, `end_time`, `is_featured`, `is_pinned`, `college_id`, and `visibility_scope`.
- `fests` already has `activities`, `registration_link`, `carousel_order`, and `college_id`. The base `20261121_create_fests.sql` source was recovered from Git history; the live table matches its expected base columns, constraints, `fests_start_date_idx`, `fests_set_updated_at` trigger, RLS enablement, and public-read/admin-write policy model, plus later multi-college additions. The migration name is not in the hosted ledger, so this is strong schema evidence of manual SQL Editor application, not a migration-history match.
- `event_submissions` already has `college_id`; current RLS includes public INSERT, College Admin college-scoped read/update, and Super Admin review. Its scoped index/policies match the 20261129 migration; `date` is nullable as expected. Read-only catalog inspection found no event-submission rate-limit trigger/function or normalized-email/time index; the table currently has 2 rows. The College Admin UPDATE/DELETE review path also has no AAL2/live-session trigger. Several overlapping legacy CHECK constraints exist (e.g. duplicate HTTPS and length checks); do not drop them until their source migrations are reconciled.
- `campus_push_deliveries` exists and its table ACL is limited to the owner and `service_role`.
- `hapn_inbox` exists. Its authenticated column grants match the local limited-update migration; anon has no table grants. However, the current 9-argument `submit_hapn_inbox` RPC is still executable by anon/authenticated and has no Turnstile validation. The replacement 10-argument service-role-only RPC plus server-verifying Edge Function exists in the repository but is not production-activated; do not claim Turnstile protection is live.
- The inspected SECURITY DEFINER trigger functions `campus_connect_request_notify_owner()`, `hapn_clear_private_chat_on_end()`, and `hapn_delete_old_group_messages()` have an empty search_path.
- Current chat participant/anonymous policies exist; group/private report routing triggers and inbox status synchronization are present. The route/sync SECURITY DEFINER trigger helpers are executable only by postgres/service_role, and no global chat-moderator policy can read raw chat history.

### Missing or not activated

| Capability | Production evidence |
|---|---|
| Phase 2 audit/feature flag foundation | `admin_audit_log` and `college_feature_flags` absent |
| Phase 3 database MFA/live-session enforcement | `require_admin_aal2_for_sensitive_writes()`, `require_live_admin_session_for_sensitive_writes()`, and `is_live_auth_session(uuid,uuid)` absent |
| Phase 4 student verification | `profiles` lacks `college_email`, `college_email_verified`, `verified_campus_badge`, `verification_method`, and related profile fields; verification request/token tables absent |
| Phase 4 email verification function deployment | `college-verification` Edge Function not deployed |
| Phase 5 anonymous chat blocks | `chat_user_blocks` absent |
| Phase 6 Super Admin controls | `platform_settings` and `require_live_super_admin_aal2()` absent |
| Phase 7 staff/clubs | `college_staff`, `college_staff_invitations`, `clubs`, `club_memberships`, `club_join_requests` absent |
| Phase 8 first-party event registration | `event_registrations` absent |
| Phase 9 QR attendance | attendance sessions/challenges/records absent |
| Phase 9 QR RPCs | `open_event_attendance` and `check_in_event_with_qr` absent |

### Chat-retention and privilege gaps

These are important blockers, not cosmetic differences:

- Draft PR #171 contains the forward-only chat report retention and privilege fix: preserve public/private report evidence across reporter/message deletion, remove unsafe browser mutation privileges, and add a guarded matchmaking queue FK. Its five CI jobs passed; no production schema was changed.
- The browser-role table ACL comparison found broad DML grants beyond the matching anon RLS policies. Forward-only draft PR #175 removes only anonymous operations with no anon policy: read/write access to event_archive; anon SELECT/UPDATE/DELETE on event_submissions while preserving public INSERT; and anon INSERT/UPDATE/DELETE on chat_rooms, college_email_domains, colleges, and fests. No production grants changed.
- Function ACL review found `hapn_cleanup_expired_chat()` directly executable by anon/authenticated despite being an hourly pg_cron maintenance helper, and `set_updated_at()` directly executable despite only being a trigger helper. Draft PR #176 revokes those direct browser grants, locks the cleanup function search_path, and changes future postgres-owned function defaults to require explicit browser EXECUTE grants. Intentional public Campus Board and Hapn Inbox RPCs are retained. No production function grants changed.

- A wider table-ACL audit found `TRUNCATE` granted to `anon` on 6 public tables and to `authenticated` on 23 public tables. Every affected table has RLS enabled, but TRUNCATE bypasses RLS. The `postgres` default ACL also grants TRUNCATE to browser roles on future public tables. No browser-code use of TRUNCATE was found. A forward-only revoke for existing and future public tables is in draft PR #173; no production grants were changed.

- `chat_private_reports.reporter_id` currently has `ON DELETE CASCADE`; the report row can be deleted with its reporter account.
- `chat_private_reports.message_id` currently has `ON DELETE CASCADE`; no `message_snapshot` or `message_created_at` columns exist.
- The current `20261119000900_snapshot_chat_report_evidence_on_message_delete.sql` explicitly depends on a prerequisite file named `20261119000350_preserve_private_chat_report_evidence.sql`. That prerequisite is absent from the current migration directory and its required columns/FK behavior are absent in production. The snapshot migration must not be run as-is.
- `chat_match_queue.conversation_id` has no foreign key to `chat_private_conversations`.
- The inspected ACLs still grant `authenticated` broad table privileges on chat message/report/queue tables. RLS does not prevent TRUNCATE. The old hardening files that revoke DELETE/TRUNCATE and constrain UPDATE grants are not recorded under their own names.
- `chat_moderation_audit` is absent in production. The newer `20261130170000_restore_chat_moderation_security.sql` creates it, but its initial definition has an `actor_id ON DELETE SET NULL` foreign key and an append-only trigger that rejects UPDATE. A user deletion would attempt that FK-driven UPDATE and can fail. The later hardening in `20261119001200_chat_moderation_audit_truncate_hardening.sql` removes this FK, adds `actor_role`, and revokes TRUNCATE/UPDATE/DELETE; those corrections are not folded into the newer migration yet.

## 4. Local migration files requiring explicit disposition

### Legacy files whose effects appear present, but need exact SQL comparison

- `20261002_event_end_featured.sql` — event end/featured/pinned columns and indexes need full constraint/index comparison.
- `20261003_allow_multiple_categories.sql` — compare current category constraints.
- `20261010_all_event_fields_optional.sql` and `20261010_optional_event_date_time.sql` — compare nullability and constraints on both `events` and `event_submissions`.
- `20261021_create_fests.sql` — `fests` exists with the expected later columns; original creation migration name is not recorded.
- `20261020_admin_mfa_hardening.sql` — its legacy `is_admin_mfa()` helper is absent. Do not apply it blindly; the newer profiles/AAL2/live-session design supersedes this model.
- `20261020_event_submission_rate_limit.sql` — `limit_event_submission_rate()` is absent. A reviewed forward-port is now proposed in draft PR #172 as `20261201100000_phase_event_submission_rate_limit.sql`: 3 per normalized email per rolling hour, serialized with an advisory transaction lock. It is not applied to production.
- `20261201110000_phase3_event_submission_review_mfa_guard.sql` (draft PR #172) adds AAL2/live-session triggers for event-submission UPDATE/DELETE only. It depends on the Phase 3 helper functions; public/anonymous INSERT remains outside those admin triggers. It is not applied to production.

### Old hardening files with live effects already supplied by newer production migrations

- `20261119000200_lock_down_campus_push_deliveries.sql` — table ACL effect appears present under production migration `20261130070542`.
- `20261119000300_pin_security_definer_trigger_search_paths.sql` and `20261119001300_harden_security_definer_trigger_search_path.sql` — inspected function search_path effect appears present under production migration `20261130070455`.
- `20261119001600_scope_event_submission_moderation_to_super_admin.sql` — do not replay: the newer college-scoped event submission policy set is present and includes both assigned College Admin and Super Admin paths.

### Old hardening files that still need a forward-only replacement or explicit supersession

- `20261119000100_campus_board_admin_rbac_hardening.sql` — post author/college immutability and explicit Super Admin policy coverage need review against current Campus Board policy definitions.
- `20261119000700_lock_down_private_chat_report_moderation.sql` — destructive/column-level chat table privileges still need hardening.
- `20261119000800_preserve_chat_reports_on_account_deletion.sql` — reporter references still cascade in the inspected private-report table.
- `20261119000900_snapshot_chat_report_evidence_on_message_delete.sql` — blocked by its missing prerequisite; implement the prerequisite and snapshot behavior in one reviewed forward migration.
- `20261119001000_chat_moderator_role_scope.sql` and `20261119001100_chat_moderation_audit_log.sql` — do not apply separately; the newer `20261130170000` intentionally supersedes their raw-moderator access model and creates a narrower audit surface.
- `20261119001200_chat_moderation_audit_truncate_hardening.sql` — its account-deletion/FK and TRUNCATE protections must be incorporated into the newer audit migration before activation.
- `20261119001400_lock_down_chat_match_queue_truncate.sql` — queue TRUNCATE remains a gap.
- `20261119001500_cascade_chat_queue_on_conversation_delete.sql` — queue conversation FK is absent; its stale-row cleanup is a data mutation and needs a row-count preview.
- `20261119001600_scope_event_submission_moderation_to_super_admin.sql` — superseded as described above.

## 5. Newer forward migrations and activation gates

| Migration | Status | Gate before activation |
|---|---|---|
| `20261130160000_route_campus_reports_to_post_college.sql` | Not in production history | Preview affected `campus_post_reports` and `hapn_inbox` row counts/college changes; this migration updates existing rows |
| `20261130170000_restore_chat_moderation_security.sql` | Not in production history | Fix the audit actor FK/append-only conflict by incorporating the audit hardening before it is applied; verify the intended no-raw-chat-moderator model |
| `20261130180000_inbox_turnstile_server_verification.sql` | Not in production history | Configure `TURNSTILE_SECRET_KEY` in Supabase, deploy the matching `submit-hapn-inbox` Edge Function with JWT verification, and test valid/invalid/replayed/wrong-hostname tokens |
| Phase 4 migrations `20261130190000`–`20261130220000` | Not in production history | Phase 3 dependency, approved college domains, Resend sender/API secret, OAuth callback configuration, email delivery tests, and `college-verification` deployment |
| Phase 5 `20261130230000` | Not in production history | Phase 4 identity/profile prerequisites and anonymous chat regression tests |
| Phase 6 `20261130240000` | Not in production history | Phase 2 audit foundation, Phase 3 live-session guard, Super Admin AAL2 and updated `super-admin-api` |

Phase 7–9 migrations are on their respective draft PR branches, not the inspected `main` migration directory. They remain dependent on the earlier phases and must not be activated ahead of them.

## 6. Migration timestamp collisions and ordering

The current directory contains duplicate 8-digit date prefixes:

- `20261010`: 2 files
- `20261020`: 2 files
- `20261021`: 4 files
- `20261114`: 2 files
- `20261119`: 4 files

These date-only prefixes are not the same as the 14-digit hosted migration versions. Do not rename them or fabricate timestamps.

Many unmatched local files are older than the latest production version `20261130071303`. A normal `db push` may reject or omit migrations that would be inserted before the latest remote version. Do not use `--include-all`, `migration repair`, manual SQL-editor replay, or manual history edits to bypass this discrepancy.

The old local files must first be assigned one of these reviewed outcomes:
1. already applied under a different production name/version, with exact SQL/schema evidence;
2. superseded by a later migration, with the replacement recorded;
3. genuinely missing and safe to forward-port into a new migration with a timestamp later than the production head; or
4. unresolved because the original SQL/history evidence is unavailable.

Only after every file and every hosted history row has one of these outcomes should the active migration directory be normalized in a separate reviewed PR. Preserve original SQL in an archive; never silently discard migration source.

## 7. Required next implementation sequence

1. Recover the original SQL for the 42 production history rows that have no exact current filename, using repository history/backups where available. The current production migration ledger stores version/name metadata, not the original SQL body.
2. Compare exact SQL definitions for all candidate aliases in section 2; inspect every affected policy, grant, trigger, index and constraint.
3. Chat report retention and privilege hardening is merged in PR #171. Its forward-only migration is in current main but remains unapplied to production.
4. Event-submission rate limiting and the Phase 3 AAL2/live-session review guard are now present in current main as forward-only migrations; the earlier PR #172 was closed without merge. They remain unapplied to production.
5. Browser-role TRUNCATE hardening is merged in PR #173; its migration remains unapplied to production.
6. Browser REFERENCES/TRIGGER privilege hardening is present as a current-main migration; the original PR #174 was closed without merge. It remains unapplied to production.
7. Unused anon DML grant hardening is present as a current-main migration; the original PR #175 was closed without merge. It remains unapplied to production.
8. Internal function EXECUTE hardening is present as a current-main migration; the original PR #176 was closed without merge. It remains unapplied to production.
9. Reconcile the older local migration files and duplicate production history row without altering production history until the complete evidence table is reviewed.
10. Run the CLI migration inventory and `db push --dry-run` from a trusted local checkout linked to the exact Hapn project. Inspect the entire proposed list and stop if any unrelated or out-of-order migration appears.
11. Only after a separate explicit production approval: take/verify backup readiness, apply the reviewed migrations in dependency order, then deploy required Edge Functions and verify live flows with test accounts.

## 8. Read-only verification queries

Use only SELECT queries for the preflight. Examples:

```sql
-- Production migration ledger
select version, name
from supabase_migrations.schema_migrations
order by version;

-- Missing Phase 2–9 objects
select to_regclass('public.admin_audit_log') as admin_audit_log,
       to_regclass('public.college_feature_flags') as college_feature_flags,
       to_regclass('public.college_verification_requests') as college_verification_requests,
       to_regclass('public.college_verification_tokens') as college_verification_tokens,
       to_regclass('public.chat_user_blocks') as chat_user_blocks,
       to_regclass('public.platform_settings') as platform_settings,
       to_regclass('public.chat_moderation_audit') as chat_moderation_audit,
       to_regclass('public.event_registrations') as event_registrations,
       to_regclass('public.college_staff') as college_staff,
       to_regclass('public.clubs') as clubs,
       to_regclass('public.event_attendance_sessions') as event_attendance_sessions;

-- Report retention and queue-FK checks
select conrelid::regclass, conname, pg_get_constraintdef(oid)
from pg_constraint
where conrelid in ('public.chat_private_reports'::regclass,
                   'public.chat_reports'::regclass,
                   'public.chat_match_queue'::regclass);

-- Relevant browser grants
select table_name, grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('chat_messages','chat_reports','chat_private_messages',
                     'chat_private_reports','chat_private_conversations',
                     'chat_match_queue','campus_push_deliveries','hapn_inbox')
order by table_name, grantee, privilege_type;
```

## Final decision

**Production migration activation is not ready.** The inventory and live-schema comparison identify concrete aliases, already-applied effects, absent Phase 2–9 objects, chat-retention/privilege gaps, and migration-order hazards. The unresolved historical SQL and duplicate ledger row prevent a safe blanket repair or push.

This report does not authorize production changes. No production migration, repair, SQL write, Edge Function deployment, secret update, Cloudflare change, merge, or site deployment was performed.


## 2026-12-01 read-only addendum: inbox and anonymous-chat abuse controls

A fresh read-only Supabase migration-history check still returns 68 hosted rows. It confirms these four production migrations are recorded under their own versions:

| Hosted version | Hosted migration name |
|---|---|
| `20261130071034` | `strengthen_hapn_inbox_abuse_limits` |
| `20261130071051` | `harden_anonymous_chat_matching_rate_limits` |
| `20261130071120` | `remove_unneeded_anon_table_privileges` |
| `20261130071303` | `preserve_next_chat_flow_with_abuse_limits` |

The current repository does not contain exact local migration files for those four hosted version/name pairs. PR #140's combined file `20261130000100_harden_inbox_and_anonymous_chat_abuse.sql` is **not** a substitute: it is a different version, predates the four hosted rows, and must not be pushed or marked applied as a proxy. Reconstruct exact per-version SQL or verify the original migration bodies before any future migration push. Do not use `migration repair`, `--include-all`, or manual history edits.

Read-only live-definition checks confirmed:
- `submit_hapn_inbox` has advisory-lock-backed caps of 3/hour and 8/day per normalized email, plus 5/hour and 12/day per authenticated user.
- `chat_match_start` has an anonymous-auth-only path, advisory-lock serialization, an 8-attempt/10-minute cap and a 15-second retry interval.
- `chat_match_rate_limits` is private to backend/service access; private chat queue/conversation/message browser grants are restricted to the authenticated DB role rather than the `anon` role.
- The existing `chat_messages.chat_message_rate_limit` trigger is present. Community post/comment rate-limit triggers and `hapn_guard_private_chat_report_insert` were absent at inspection time; the forward-only fix is now merged in PR #196 as migration `20261201160000_chat_community_abuse_and_private_report_guard.sql`, but has not been applied to production.
- Existing chat/community length checks are already present (group message body 1–500, community post title 3–140 and body 1–2000, community comment body 1–1000). Do not add duplicate constraints from the old PR #106 migration.
- The hourly `hapn-chat-expiry-hourly` job and existing cleanup triggers/functions are present. The old PR #106 stale-session cleanup migration is intentionally not carried forward; it would duplicate/change existing expiry behavior.

No production SQL, data, migration history, secrets, Edge Functions or Cloudflare resources were changed during this inspection.


## 9. Current-main refresh — 1 December 2026

This section supersedes the 30 November inventory counts and draft-PR statuses above.

### Current migration inventory

Read-only checks against main commit `d7d38d3c3a8b185c1c4e87f7af41cdcde235ab70` and the linked Hapn Supabase project show:

| Measure | Current result |
|---|---:|
| SQL migration files in main | 83 |
| Hosted production migration-history rows | 68 |
| Distinct hosted migration names | 67 |
| Current local files with an exact normalized migration name | 25 |
| Hosted rows without an exact local filename | 42 |
| Current local files without an exact hosted migration name | 58 |
| Duplicate hosted migration name | 1 |

The 25 matching names correspond to 26 hosted rows because the production ledger contains a duplicate `remove_fest_activity_limit` row. Name matches are not proof of SQL equivalence. The five legacy 8-digit filename-prefix collision groups remain unresolved: `20261010`, `20261020`, `20261021`, `20261114`, and `20261119`.

### Code merged, production activation still pending

- Phase 3 activation/runbook PR #159 is merged.
- Phase 4 verification implementation and follow-ups PRs #160–#162 are merged.
- Phase 5 chat safety PR #163 and retention/privilege hardening PR #171 are merged.
- Phase 6 Super Admin control-centre PR #165 is merged.
- Phase 7 College Staff/Clubs PR #186, Phase 8 Event Registration PR #189, and Phase 9 QR Attendance/PWA PR #193 are merged.
- Phase 10 security audit PR #194 is merged.
- Campus Board identity immutability PR #179 and follow-up chat community/report guard PR #196 are merged.
- Event sharing link-only fix PR #198 and this reconciliation refresh PR #200 are merged.
- Current-main forward-only migrations also include event-submission throttling/MFA review guards and browser privilege hardening. These migrations have passed repository CI but are not applied to production.
- No production migration was applied as part of these merges.

### Verified production feature gaps

The latest read-only schema inspection still showed:
- Phase 4 student verification columns absent from `profiles`, and `college-verification` Edge Function not deployed.
- Phase 7 `college_staff`, `college_staff_invitations`, `clubs`, `club_memberships`, and `club_join_requests` tables absent.
- Phase 8 `event_registrations` table and first-party registration columns absent from `events`.
- Phase 9 `event_attendance_sessions`, `event_attendance_challenges`, and `event_attendance` tables absent.
- The related Phase 7–9 RPCs were absent at inspection time.

These are code-complete / CI-validated features, not live production features. Do not advertise staff Clubs management, first-party registrations, or QR attendance as production-ready until their database prerequisites, Edge Functions (where applicable), access controls, and live flows are activated and verified.

### Safe next sequence

1. Archive/recover the SQL bodies for the 42 hosted rows without an exact current filename. Reconcile every current-main-only migration into apply, superseded, duplicate, or intentionally local-only status.
2. Resolve legacy filename collisions and verify the exact remote schema/history before preparing any migration push. Do not use `--include-all`, blind `migration repair`, or manual history edits.
3. Prepare a reviewed migration batch in dependency order (Phase 3 → Phase 4 → Phase 5 → Phase 6 → Phase 7 → Phase 8 → Phase 9 → subsequent hardening), with row-count/preflight checks and rollback/stop conditions.
4. Confirm and stage required Edge Functions and secrets only after their database prerequisites and explicit approval.
5. Review Supabase Auth leaked-password protection and the remaining SECURITY DEFINER / RLS advisor findings; do not blanket-revoke public RPCs needed by Campus Board or Hapn Inbox.
6. Only after explicit approval, run a read-only dry-run and share the exact proposed migration list. Production apply, Edge Function deployment, secret changes, and Cloudflare Worker deployment remain separate approval gates.

No production SQL, data, migration history, Edge Functions, secrets, or Cloudflare resources were changed during this refresh.


## 10. 1 December read-only access-scope finding: college-filtered events

A separate read-only review of production RLS and the current public event client found an important distinction between *UI filtering* and *database access control*:

- Production `events` has an `anon` SELECT grant and an RLS policy named `Public read published events` whose predicate is only `is_published = true`. It does not constrain `visibility_scope` or `college_id`.
- Current `js/events.js` loads `events` through `window.sbPublic || window.sb` and applies the college selection filter in browser code. The event detail page also fetches a row through that public client, then compares `visibility_scope` and `college_id` against the locally selected college ID.
- The browser's selected college is not proof of a verified student identity. At the time of the production schema check, Phase 4 verification columns were absent from `profiles` and the `college-verification` Edge Function was not deployed.
- Production `fests` also has a public SELECT policy for published rows without a college predicate.

**Impact:** A published event marked `visibility_scope='college'` is hidden by normal Hapn UI filtering unless a matching college is selected, but it is still readable directly through the anonymous Supabase API if its ID is known or queried. The same applies to published fests if their college association is meant to be private. This finding does not prove that the content is intended to be confidential; it proves that the current college scoping is a discovery/UI rule, not an authorization boundary.

**Do not hot-fix the RLS policy alone.** The current event listing and detail page deliberately use the public client to fetch college-filtered rows. Changing the anon policy to `visibility_scope='all'` without first implementing a verified-student read path would break the existing college event discovery flow.

For actual student-only access, complete Phase 4 production activation first, then implement and test:
1. An anonymous policy that exposes only genuinely public `visibility_scope='all'` events.
2. An authenticated policy or narrow SECURITY DEFINER RPC that returns college-scoped rows only when the signed-in student's verified college matches the event's college.
3. A client change that loads college-scoped events through the authenticated session and does not trust localStorage college selection as identity.
4. Equivalent explicit policy decisions for fests, including whether published college fests are intended to be publicly discoverable.

Until that work is activated and verified, product copy should say college-filtered / college-selected rather than implying that these records are protected from direct public API access. No production data or policy was changed during this inspection.


## 11. Current production checkpoint — 1 December 2026, after PR #206

This checkpoint supersedes earlier counts and status notes above. It was collected read-only from the linked Hapn Supabase project and Cloudflare account after PR #206 merged.

### Deployment state

- Current `main` includes PR #203 (public event social-preview handling) and PR #206 (live crawler smoke test in the manual Cloudflare deployment workflow).
- Pages workflow for the latest main commit `07c3991d04c918dc2b167692b411c75e3d94e0e7` completed successfully (run `46505962296`).
- Cloudflare deployment workflow ran on that commit. Its smoke-test job passed; its production deploy job was skipped because push events are intentionally not authorized to deploy. The explicit `workflow_dispatch` input `confirm_production_deploy=yes` remains required.
- The active Cloudflare zone is `hapn.info`. Both `hapn.info/*` and `www.hapn.info/*` are routed to `college-event-site`.
- Read-only Cloudflare Worker inspection confirms the active script contains the public-event preview handler, published-only and `visibility_scope='all'` filters, private cache control, `Vary: User-Agent`, security headers/CSP, same-origin camera permission, and only a Supabase publishable key. The latest observed Worker deployment was created 30 November 2026 at 20:20 UTC.
- A direct live HTTP request from this inspection environment could not resolve `hapn.info`; therefore this checkpoint does not claim an independently verified WhatsApp/Meta crawler response. PR #206 adds that check to the next explicitly approved Worker deployment.

### Current database inventory

- Supabase project status: `ACTIVE_HEALTHY`, project `xeablvxtlxdwuiiawsgq`.
- Hosted migration ledger: 68 rows.
- Current `main`: 83 SQL migration files.
- Exact normalized name reconciliation: 25 local names match hosted names; 58 local names have no exact hosted name; 42 hosted names have no exact local filename. One hosted migration name is duplicated (`remove_fest_activity_limit`). These counts are name comparisons only, not SQL equivalence.
- No migration was applied, repaired, or marked as applied during this checkpoint.

### Phase 2–4 activation preflight

The following are current read-only counts from production; they are not a substitute for a reviewed CLI dry-run or backup/restore test.

| Preflight item | Observed result |
|---|---:|
| Existing `profiles` rows | 4 |
| Existing College Admin profiles | 3 |
| Existing Super Admin profiles | 1 |
| Active colleges | 3 |
| Existing Campus Board members | 9 |
| Existing private Campus Board member rows | 3 |
| Auth users | 111 |
| Anonymous Auth users | 98 |
| Non-anonymous Auth users with email | 13 |
| Non-anonymous users without a profile | 9 |
| Campus members without a profile | 9 |
| Pending admin invitations | 0 |
| Existing Auth/profile email collisions across different user IDs | 0 |
| Existing Campus Member/profile email collisions across different user IDs | 0 |
| Invalid existing profile roles / admin college assignments | 0 / 0 |
| Campus members without a matching Auth user | 0 |
| Campus members with invalid/missing college or invalid email | 0 |
| Existing avatar bucket / avatar objects | 0 / 0 |
| Existing college email domain rows | 3 |

These counts suggest the Phase 4 profile backfill would add nine student profiles for the nine existing Campus Board members; the separate non-anonymous-user backfill query currently finds the same nine users, so it should not add a second set after the first insert. There were no cross-user email collisions in the inspected data. Re-run these checks immediately before activation because Auth and Campus Board data can change.

The Phase 4 migration creates the `public_profiles` view and the `avatars` bucket; neither exists yet. The existing Campus Board membership rows all had matching Auth users, active colleges, and valid email values in this snapshot. The migration also changes profile-update protections and installs Auth/profile triggers; validate those flows with a staging copy or isolated PostgreSQL/Auth runtime before production.

### Phase 2–4 production gaps and remaining gates

- Phase 2 `admin_audit_log` and `feature_flags` are absent.
- Phase 3 `require_admin_aal2_for_sensitive_writes`, `require_live_admin_session_for_sensitive_writes`, and `is_live_auth_session` functions are absent. Existing production has three College Admin profiles and one Super Admin profile. A read-only aggregate of `auth.mfa_factors` found **0 of 4 active admins have any verified MFA factor** (0 verified TOTP and 0 verified WebAuthn). This is a hard activation blocker: applying the Phase 3 AAL2 write guards now would prevent all four admins from performing guarded writes until they enroll and complete an AAL2 session. Enroll and test each admin's factor and recovery access first; do not enable the triggers before that is confirmed.
- Phase 4 fields used by the current implementation (`college_email`, `college_email_verified`, `verified_campus_badge`, and `campus_verified_at`) remain absent from `profiles`; `college-verification` remains undeployed. The separate names `verification_status` and `student_id` are also absent, but are not columns added by the current Phase 4 migration and should not be treated as required activation fields without a separate product/schema decision. Its source requires `RESEND_API_KEY`, `RESEND_FROM_EMAIL`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, and `HAPN_SITE_URL`. Do not deploy until delivery-domain verification, secret availability, rate limits, and rollback are reviewed. No secret values were read or changed.
- Phase 7 tables (`college_staff`, `college_staff_invitations`, `clubs`, `club_memberships`, `club_join_requests`) remain absent.
- Phase 8 `event_registrations` and its related RPCs remain absent.
- Phase 9 `event_attendance_sessions`, `event_attendance_challenges`, `event_attendance`, and related RPCs remain absent.
- Six currently deployed Edge Functions are `student-brain-ai`, `anonymous-chat-ai`, `super-admin-api`, `fcm-notifications`, `send-event-push`, and `send-campus-post-push`. `college-verification` is not deployed.

### Next safe activation sequence

1. Capture a fresh managed backup and document a tested restore procedure; record the current migration ledger and exact production schema snapshot.
2. Resolve all 83 local migration files against the 68 hosted history rows using original SQL bodies and repository history. Do not infer application from similar names or current schema alone.
3. Prepare an isolated staging project/database with the reviewed migration chain and test Phase 2–4 plus existing sign-in, Campus Board, profile switching, admin CRUD, storage and push flows.
4. Confirm all four current admins have working TOTP enrollment, recovery, and a tested AAL2 session before enabling Phase 3 write triggers.
5. Confirm Resend sender/domain and required Edge Function secrets without exposing values; deploy the Phase 4 function only after its schema is in place and a verified test mailbox flow succeeds.
6. Review a fresh exact `supabase migration list` and `supabase db push --dry-run` from a trusted local checkout. Share and approve the complete proposed migration list before any apply.
7. Apply migrations in dependency order only after explicit approval; verify each phase before proceeding to the next. Edge Function deployment, secret changes, and Cloudflare deployment remain separate approval gates.

No production SQL, data, migration history, Edge Functions, secrets, Cloudflare routes, or Worker settings were changed during this checkpoint.


## 12. 1 December live privilege recheck — merged code versus production state

A fresh read-only catalog query was run after checking the current PR states and current-main migration files.

### Repository / PR state

- PR #171 (Phase 5 chat report retention and privilege hardening) is merged (merge commit `a8b99993670a3366053f7ed952f061b370fcf0d3`). Its current-main migrations are `20261130170000_restore_chat_moderation_security.sql` and `20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql`.
- PR #173 (revoke browser-role TRUNCATE) is merged (merge commit `55ac9247c1cb3150efec9b4f3e8102b6e77582fe`). Its current-main migration is `20261201120000_revoke_browser_truncate_public.sql`.
- PR #176 is closed without merge. However, current `main` contains `20261201150000_harden_internal_function_execute.sql`; its provenance is separate from PR #176 and must be treated as a current-main migration file, not as evidence that PR #176 merged.
- PR #227 is merged (merge commit `9be20ba0e9e26098b09a00ce36a0f2c863fdff23`); its anonymous least-privilege migration is also current-main.
- None of these merge states establishes production application. The hosted migration-history mismatch remains a hard stop for applying them.

### Fresh live catalog result

The production query returned the following browser-role TRUNCATE grants:

- `anon`: 6 table grants — `chat_rooms`, `college_email_domains`, `colleges`, `event_archive`, `event_submissions`, and `fests`.
- `authenticated`: 23 table grants — the six tables above plus `admin_invitations`, `campus_connect_requests`, `campus_member_private`, `campus_members`, `campus_notifications`, `campus_post_reports`, `campus_post_saves`, `campus_posts`, `chat_community_comments`, `chat_community_posts`, `chat_match_queue`, `chat_messages`, `chat_private_conversations`, `chat_private_messages`, `chat_private_reports`, `chat_reports`, and `profiles`.

The same query confirmed that both `anon` and `authenticated` still have EXECUTE on `public.hapn_cleanup_expired_chat()` and `public.set_updated_at()`.

**Assessment:** the merged TRUNCATE migration and the current-main internal-function migration have not taken effect in production. These are confirmed live privilege exposures, not merely stale draft notes. Do not claim these controls are live until the exact migrations are safely reconciled, applied in a reviewed sequence, and rechecked in the catalog.

### Phase 5 migration dependency / safety notes

- The Phase 5 retention migration explicitly requires `chat_moderation_audit` to exist before it runs. It also aborts if stale `chat_match_queue.conversation_id` references exist.
- The immediately preceding moderation migration creates `chat_moderation_audit` with an append-only trigger. The following retention migration then removes the incompatible actor FK, adds `actor_role`, preserves report/message snapshots, and applies browser/service-role privilege restrictions.
- The two Phase 5 migrations must be treated as a dependency-ordered unit. The moderation migration must not be run alone and left in its initial actor-FK state.
- The retention migration is not a substitute for recovering the missing historical prerequisite `20261119000350_preserve_private_chat_report_evidence.sql` for the older `20261119000900_snapshot_chat_report_evidence_on_message_delete.sql`; the old migration still requires separate disposition.
- No production SQL, migration history, data, Edge Functions, secrets, or Cloudflare settings were changed during this recheck.


## 13. 1 December default-privilege catalog recheck

A separate read-only query of `pg_default_acl` for objects created by `postgres` found that the current `public` schema defaults still grant broad privileges to both `anon` and `authenticated` for future tables (`SELECT/INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER` and the server-reported `MAINTAIN` privilege), sequences (`SELECT/UPDATE/USAGE`), and functions (`EXECUTE`). This is consistent with the corresponding hardening migrations not having been applied in production.

The same broad default entries also appear under the `storage` schema. Do not blindly revoke storage defaults as part of the public-schema fix: Supabase Storage owns and manages its schema, and its bucket/object authorization must be separately reviewed against the supported Storage role model before changing those defaults.

The public-schema defaults are covered by current-main least-privilege migrations, but the production migration-history mismatch still prevents safe application. The storage-schema defaults are a separate investigation item and are not included in the current public-schema migration batch.

The leaked-password-protection advisor warning remains intentionally unchanged per the project scope decision to skip that option. No production settings or grants were changed during this query.

## 14. Fresh exact migration-ledger inventory and source-recovery pass — 1 December

A new read-only Supabase list_migrations call and current-main migration-directory listing were compared directly (normalizing the full numeric prefix and .sql suffix). The hosted ledger currently returns **69 rows**, **68 distinct names**, with the duplicate `remove_fest_activity_limit` still present at versions `20261020212123` and `20261020212316`. Current main has 87 SQL migration files. Exactly 42 hosted rows have no exact current-main filename.

The 42 hosted rows are enumerated below. This is a complete filename mismatch list, not a claim that all 42 effects are absent or that their SQL bodies have been recovered:

| Hosted version | Hosted name |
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

### Recovery attempts and current classification

- Queried GitHub commit search for nine representative hosted migration names; only the central report-routing source had a discoverable matching commit (`61e974718801c5350d1414ae178ee26fe74c3f00`). The exact hosted source body still needs to be fetched from its original commit/PR before any equivalence decision.
- Queried GitHub commit history by exact legacy path for representative missing files (early SECURITY DEFINER helper, event moderation, anonymous chat schema, and latest inbox abuse-limit rows); those exact path-history lookups returned no commits.
- The prior audit's evidence-based candidate aliases remain candidates/effect-verifications only. In particular, the 4 late inbox/chat abuse-control rows are confirmed in the hosted ledger and live behavior, but the original per-version SQL bodies are not present under those exact filenames in current main.
- Therefore, this pass recovered **zero additional complete SQL bodies**. Do not claim source recovery complete or mark any history row applied/repairable based only on schema effects.
- Keep the known duplicate hosted history row unchanged. Do not delete, rename, repair, or manually insert history entries.

### Count reconciliation note

The currently authoritative live ledger result is **69 rows and 68 distinct names**. Earlier 68-row / 67-name figures were stale. The duplicate `remove_fest_activity_limit` remains; refresh the ledger again immediately before any CLI dry-run or migration activation.
## 15. Historical PR source-provenance recovery — additional pass

An additional scan of the repository's historical PR pages recovered original SQL patch artifacts and their PR provenance for several security/schema areas. These are useful source candidates for understanding hosted effects, but most filenames and timestamps do **not** match the 42 unmatched hosted ledger rows exactly. They are not authorization to repair history or substitute a migration.

| Historical PR | Recovered SQL artifact(s) | Provenance / disposition |
|---|---|---|
| #66–#68 | `20261112_multi_college_platform.sql` | Multi-college base schema and follow-up patch context recovered from historical PR diffs; several PRs modify the same file, so reconstruct the final merged body from merge history before treating it as one source. |
| #73 | `20261115000000_campus_board_email_domains.sql`; `20261115000100_campus_board_posts.sql` | Original Campus Board schema source recovered from PR diff. |
| #78 | `20261115000400_security_function_grants.sql` | Original function-grant hardening source recovered. It is a candidate for understanding the hosted early SECURITY DEFINER grants, not proven equivalent to `20261013144751_restrict_security_definer_function_execution`. |
| #79 | `20261115000500_privacy_hardening_campus_board.sql` | Original Campus Board privacy source recovered. |
| #82 | `20261115000600_disable_event_archive.sql` | Original Event Archive disablement source recovered. |
| #103 | `20261119000200_lock_down_campus_push_deliveries.sql` | Original service-role-only push-delivery grant source recovered. |
| #104 | `20261119000300_pin_security_definer_trigger_search_paths.sql` | Original trigger search-path hardening source recovered. |
| #107 | `20261119000700_lock_down_private_chat_report_moderation.sql`; `20261119000800_preserve_chat_reports_on_account_deletion.sql`; `20261119000900_snapshot_chat_report_evidence_on_message_delete.sql`; `20261119001000_chat_moderator_role_scope.sql`; `20261119001100_chat_moderation_audit_log.sql`; `20261119001200_chat_moderation_audit_truncate_hardening.sql`; `20261119001300_harden_security_definer_trigger_search_path.sql`; `20261119001400_lock_down_chat_match_queue_truncate.sql`; `20261119001500_cascade_chat_queue_on_conversation_delete.sql` | Original chat moderation/retention SQL recovered from PR diff. The #107 patch includes the `20261119000900` preflight dependency on absent `20261119000350_preserve_private_chat_report_evidence.sql`; do not run the snapshot migration without resolving that prerequisite. |
| #108–#109 | `20261119001600_scope_event_submission_moderation_to_super_admin.sql`; revised `20261119001000_chat_moderator_role_scope.sql` | Original event moderation and follow-up role-scope SQL recovered. The PR #109 patch is a later revision to the #107 file, not a separate independent migration. |
| #128 | `20261126000300_share_n_care_college_scoping.sql` | Original guest preview / college scoping SQL recovered. |
| #140 (closed, not merged) | `20261130000100_harden_inbox_and_anonymous_chat_abuse.sql` | Full 318-line branch migration source recovered from PR head `faf2dcfc6d690ed0d18b48826a88584894836899`. Its header says it was applied to the live project on 30 Nov, but PR #140 itself was not merged. Treat this as a high-value historical production-source candidate for the four late inbox/chat abuse ledger rows, not as an exact per-row mapping: it is one file with a different version/name and must be reconciled against each hosted row and live function body. |
| #154 | `20261130160000_route_campus_reports_to_post_college.sql` | Original report-routing migration recovered; PR #154 is merged. |
| #156 | `20261130180000_inbox_turnstile_server_verification.sql` | Original Turnstile replacement migration recovered; PR #156 is merged. It remains unapplied in production. |
| #171 | `20261130170000_restore_chat_moderation_security.sql`; `20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql` | Original Phase 5 moderation and retention SQL recovered; PR #171 is merged, but the production migration-history blocker still prevents application. |
| #180 | `20261201100000_phase_event_submission_rate_limit.sql`; `20261201110000_phase3_event_submission_review_mfa_guard.sql` | Original event submission rate-limit and MFA review guard SQL recovered; PR #180 is merged. |
| #183 | `20261201130000_revoke_browser_reference_trigger.sql`; `20261201140000_revoke_unused_anon_dml.sql`; `20261201150000_harden_internal_function_execute.sql` | Original browser privilege hardening SQL recovered; PR #183 is merged. |
| #196 | `20261201160000_chat_community_abuse_and_private_report_guard.sql` | Original chat/community abuse guard SQL recovered; PR #196 is merged. |
| #221 | `20261201170000_phase5_restore_matchmaking_rate_limits.sql` | Original matchmaking rate-limit restoration SQL recovered; PR #221 is merged. It intentionally preserves Phase 5 block exclusion and should be reviewed together with the earlier matching/blocks migrations. |

### Exact-source recovery status after this pass

- Recovered additional historical SQL patch artifacts and PR provenance, including the full #140 inbox/anonymous-chat abuse migration and the older #107 chat moderation chain.
- **No unmatched hosted ledger row has yet been proven to have an exact SQL-body match.** The source artifacts above use different migration versions/names, may be revisions, and some PRs are closed without merge.
- For the next reconciliation pass, reconstruct the final merged body of multi-commit migrations (especially #66–#68) and compare each candidate against live catalog objects, function definitions, policies, constraints, triggers, grants, storage configuration, and realtime publication state.
- Do not run any recovered historical file as a new production migration, do not use `migration repair`, and do not alter the hosted migration ledger.

## 16. Additional early and event-submission PR source recovery

A further historical PR scan recovered these original SQL artifacts. These improve source provenance, but must still be matched against the specific hosted version/name and live state before any migration-history disposition:

| PR | Recovered SQL | Source finding and current disposition |
|---|---|---|
| #40 | `20261020_event_submission_rate_limit.sql` | Exact original 30-line migration recovered. It creates `limit_event_submission_rate()` and a BEFORE INSERT trigger limiting normalized email to 3/hour. The live production catalog previously showed this trigger/function and email/time index absent. This is a genuine candidate missing effect, but the later PR #180 forward-port is stronger (serialized/advisory lock) and includes the Phase 3 admin-review guard. Do not replay the old un-serialized trigger. |
| #42 | `20261020_admin_mfa_hardening.sql` | Exact original 75-line legacy MFA migration recovered. It uses `public.is_admin_mfa()` and the legacy `admins.role='admin'` model. That helper is absent in production and the newer Phase 3 profiles/AAL2/live-session design supersedes it. Do not apply the legacy migration; retain as superseded historical source. |
| #66–#68 | `20261112_multi_college_platform.sql` | Original 225-line migration plus successive patches recovered. PR #67 adds Legacy / Unassigned backfill and assigns existing event rows; PR #68 bootstraps the explicitly designated Super Admin and removes anonymous event-archive access. Reconstruct the final merged file from the PR sequence rather than treating the initial #66 patch as final source. Hosted migration `20261112084941_multi_college_platform` is a same-name effect candidate, but exact final body hash is not yet compared. |
| #73 | `20261115000000_campus_board_email_domains.sql`; `20261115000100_campus_board_posts.sql` | Full initial Campus Board allowlist/member and posts schema source recovered. Later PRs modify policy and image behavior; compare final merged state before source equivalence. |
| #102 | `20261119000100_campus_board_admin_rbac_hardening.sql` | Original Campus Board author/college immutability trigger and Super Admin policy source recovered. It remains a forward-hardening candidate; confirm current trigger and policies before deciding whether already supplied by a later migration. |
| #131 | `20261129090000_allow_undated_event_submissions.sql` | Exact five-line nullable-date migration recovered. Hosted ledger contains `20261129114004_allow_undated_event_submissions`; this is a strong same-name candidate, but the catalog's date nullability and constraints must be checked before declaring exact equivalence. |
| #133 | `20261129000100_scope_event_submissions_to_college_admins.sql`; `20261129120000_college_scoped_event_submission_review.sql` | Two alternative/revised college-scoped review migrations recovered. PR #133's later file broadens College Admin read/update and adds delete scope; PR #131-era source has a different policy set. Hosted `20261129133941_scope_event_submissions_to_college_admins` should be compared to the final merged #133 file, not assumed equivalent from its name. |
| #153 | `20261130000600_route_campus_reports_to_post_college.sql` | Original 89-line Campus Board report-routing migration recovered. It rewrites existing report/inbox college IDs before changing policy and routing trigger; do not run as a new migration without previewing affected row counts. The live effect is already verified under a later hosted migration, so treat this as historical provenance, not pending work. |

### New evidence-based classifications

- **Legacy admin MFA source recovered, superseded:** PR #42 is now source-backed. The old `is_admin_mfa()` implementation is not the Phase 3 system and must not be applied to current production.
- **Event submission anti-abuse source recovered, not live:** PR #40 source confirms the old email-only trigger design. Live production did not have this trigger at the last read-only check. PR #180 contains the safer forward-port and MFA review guard, but remains separate from production activation.
- **Event submission college-scope source recovered:** PR #133 provides two revisions. The hosted policy state must be compared with the final patch, not merely the earlier #133 file.
- **Campus Board post immutability source recovered:** PR #102 provides the original trigger and Super Admin policies. This closes a source-provenance gap, not the production verification gap.
- **Undated submissions source recovered:** PR #131 is the original source for the hosted same-name migration candidate.
- **Multi-college migration history is now traceable across #66, #67 and #68**, but the final migration body must be reconstructed before any exact-content comparison.

None of these findings authorizes `migration repair`, a production SQL write, a migration push, or a manual replay. The hosted ledger remains unchanged.

### Phase 2 migration: exact hosted alias resolved

- Current `main` contains `supabase/migrations/20261130213826_phase2_security_audit_and_feature_flags.sql` (blob SHA `959dfe7cace13bb749dcde7fce5012afebeea003`).
- Hosted ledger contains the matching normalized name at version `20261130213826`. This row is **not** one of the 42 unmatched hosted rows; it was already among the 27 same-name matches.
- PR #141 was merged at `8723890b138810ddc7ec2389bb0d82060c2586d4`. The merged migration's SQL source and the live catalog agree on the two tables, their column/index/constraint counts, RLS policies, audit triggers, and helper function security configuration. Classify Phase 2 as **applied and live-verified**, not pending.
- This corrects the older report wording that listed Phase 2 audit tables as absent. The Phase 2 row in the 'Missing or not activated' table has been replaced with the live-applied status.
- The migration ledger is now confirmed at 69 rows / 68 distinct names, latest version `20261130213826`, with the duplicate `remove_fest_activity_limit` name still present twice. The current `main` tree contains 87 SQL migrations; 42 hosted rows still have no exact normalized filename match. Phase 2 does not change those 42 unmatched rows.

### Early event-schema migration source recovery

An additional scan of the earliest PR patches recovered the original SQL for several local event-schema migrations:

| PR | Recovered source | Disposition |
|---|---|---|
| #1 | `20261002_event_end_featured.sql` | Original 18-line migration recovered: optional event end date/time, featured/pinned columns, indexes and end-after-start constraint. Compare the live event constraints/indexes before assigning a final local-file disposition. |
| #4 | `20261003_allow_multiple_categories.sql` | Original 6-line migration recovered: removes the old category constraint and adds a nonblank category check. Compare the current category constraint set before deciding whether it remains required. |
| #32 | `20261010_optional_event_date_time.sql` | Original 5-line migration recovered: makes `events.date` and `events.time` nullable. Live schema already has nullable event date/time; retain this as historical source, not a migration to replay. |
| #35 | `20261010_all_event_fields_optional.sql` | Original 25-line migration recovered: relaxes selected event content fields and recreates length/URL/deadline constraints. Several overlapping legacy CHECK constraints remain in production; exact constraint-by-constraint comparison is still required before marking the file superseded. |

These recovered files are repository-local historical source and do not reduce the 42 hosted ledger rows without exact normalized filename matches. They must not be replayed against production.

## 17. Fests, Campus Board and guest-chat historical source recovery

Additional PR patch inspection recovered these original SQL artifacts and compared their core objects with the live production catalog:

| PR | Recovered migration source | Live comparison / classification |
|---|---|---|
| #51 | `20261021_create_fests.sql` | Original Fests table, RLS, public published-read policy, admin policies and update trigger recovered. Production `public.fests` exists with RLS enabled, 16 columns, 3 indexes and 9 constraints. The live table contains later additions (`college_id`, `carousel_order`, registration link) and corresponding constraints/indexes. The initial create migration is historical baseline; do not replay. |
| #71 | `20261114_fest_carousel_order.sql`; `20261114_fests_college_admin_permissions.sql` | Both original migrations recovered. Live `fests.carousel_order` has JSON-array constraint; `college_id` FK and college-created index are present. These are effect-verified. |
| #73 | `20261115000000_campus_board_email_domains.sql`; `20261115000100_campus_board_posts.sql` | Original 197-line domain/member migration and 92-line post migration recovered. Production has `college_email_domains` (RLS, 6 columns, 3 indexes, 3 constraints), `campus_members` (RLS, 8 columns, 3 indexes, 3 constraints), and `campus_posts` (RLS, 15 columns, 3 indexes, 10 constraints). |
| #75 | `20261115000200_campus_post_image_storage.sql` | Original storage bucket and owner-folder policy source recovered. Production `campus-post-images` storage bucket/policies need separate storage catalog confirmation before marking exact effect parity. |
| #76 | `20261115000300_campus_connect_original_backend.sql` | Original Share N Care connect-request table, RLS and request workflow source recovered. Production `campus_connect_requests` exists with RLS, 11 columns, 5 indexes and 8 constraints. |
| #78 | `20261115000400_security_function_grants.sql` | Original 29-line helper EXECUTE grant migration recovered. Hosted migration history does not contain this exact normalized filename; live function grants were separately re-audited in the privilege section. Do not infer exact SQL-body equivalence from current grants alone. |
| #79/#80 | `20261115000500_privacy_hardening_campus_board.sql` | Same migration patch appears in both PRs. Original privacy hardening source recovered; production campus tables have RLS enabled. Treat #80 as a duplicate patch/revision record, not a second migration. |
| #82 | `20261115000600_disable_event_archive.sql` | Original archive disable/drop-function migration recovered. The archive table is retained but anonymous access was removed in the later least-privilege pass. The scheduled-job and function-drop state still require separate confirmation before marking every effect matched. |
| #83 | `20261115173000_allow_anonymous_chat_signup.sql` | Original anonymous-auth signup trigger migration recovered. Hosted ledger has `allow_anonymous_chat_signup_without_campus_email`; this is a strong semantic alias candidate, not an exact filename match. Live trigger definition should be used to confirm its final body/version. |
| #84 | `20261115190000_sharencare_home_carousel.sql` | Original privacy-minimized Share N Care preview RPC and per-account opened marker source recovered. Live RPC is among the reviewed guest preview functions; its exact hosted migration alias/body is still unresolved. |

### Anonymous/private chat schema existence check

Read-only production catalog inspection confirms the following RLS-enabled tables exist: `chat_rooms`, `chat_messages`, `chat_match_queue`, `chat_private_conversations`, `chat_private_messages`, `chat_private_reports`, `chat_reports`, `chat_community_posts`, and `chat_community_comments`. The current schema includes later columns, indexes and constraints beyond the original base-table migrations. This confirms object existence only; it does not prove exact migration source equivalence or that every realtime publication, trigger, policy, and grant matches the historical SQL.

### Important boundary

These findings recover historical source and verify selected live object footprints. They do **not** resolve all 42 unmatched hosted rows. No production migration write, ledger repair, or SQL replay was performed.

### Follow-up production verification: storage, signup trigger and realtime

Additional read-only catalog checks now confirm:

- `campus-post-images` bucket exists, is public for reads, has a 5 MiB file limit, and permits JPEG/PNG/WebP/GIF. Its public-read policy is present; upload/update/delete policies require a real campus user and the caller's own UID folder. This verifies the core PR #75 storage effects, with later privacy hardening applied.
- Auth user trigger `on_auth_user_created_campus_member` exists and invokes `handle_campus_member_signup()`. This verifies the signup-trigger wiring associated with the anonymous-chat signup migration. The trigger function body still needs an exact final-source comparison before marking the migration body exact.
- `supabase_realtime` includes `campus_posts`, `chat_messages`, and `chat_private_messages`. `campus_connect_requests` is not currently published. Do not infer that it should be published unless the app's realtime client actually subscribes to it.
- `event-posters` bucket exists and is public-read with 5 MiB limit and JPEG/PNG/WebP MIME types.

These checks promote the Campus Board image-storage and chat-realtime rows from source-only to effect-verified for the listed objects. They still do not establish exact SQL-body equivalence for any unmatched hosted migration row.

### Anonymous guest signup: live function body verified

The production definition of `public.handle_campus_member_signup()` was retrieved with `pg_get_functiondef`. It matches the recovered PR #83 design: anonymous Auth identities return immediately and are not inserted into `campus_members`; non-anonymous signups with existing profiles or pending admin invitations are bypassed; other users must have an active approved college email domain before a campus-member row is inserted. The function is SECURITY DEFINER with `search_path=''`, and the `auth.users` insert trigger is present.

This verifies the functional behavior of the anonymous-chat signup exception. The hosted ledger's `allow_anonymous_chat_signup_without_campus_email` is therefore a **live-effect match** to PR #83's `20261115173000_allow_anonymous_chat_signup.sql`, but the different filename means it remains a semantic alias rather than an exact normalized filename match.


### Follow-up production verification: PR #140 inbox and anonymous matchmaking controls

Historical source recovered from PR #140's merge commit `bca31fa8fc1ecb43c62d8f38edcc90cf0ed4d29e`:
- File: `supabase/migrations/20261130000100_harden_inbox_and_anonymous_chat_abuse.sql`
- Blob SHA: `e0af28ffccce6bd517ca16975cd401a19896c360`
- PR #140 is closed/unmerged, while its description states that the SQL was applied directly to production on 2026-11-30. Treat that statement as provenance evidence, not proof by itself.

Read-only production verification now confirms the core live effects:
- `public.submit_hapn_inbox(...)` is SECURITY DEFINER with `search_path=''`; it validates message fields and event-report ownership/college consistency, serializes requests using transaction advisory locks, applies per-normalized-email limits (3/hour, 8/24h) and per-user limits (5/hour, 12/24h), and inserts the Inbox row.
- Both expected supporting indexes exist: `hapn_inbox_email_created_idx` and `hapn_inbox_user_created_idx`, with definitions matching the recovered source.
- `public.chat_match_start(text)` and `public.chat_match_leave()` exist as SECURITY DEFINER functions with empty search_path. Their live definitions contain the 15-second rejoin cooldown, 8-attempt/10-minute cap, waiting-only 15-minute queue expiry, matched-conversation preservation, and one immediate Next allowance after leaving a matched conversation.
- `public.chat_match_rate_limits` exists with RLS enabled and ACL limited to postgres/service_role; browser roles have no direct table privileges.
- Both chat RPCs are executable by authenticated and service_role; neither is executable by PUBLIC or anon.

Classification: **live-effect match** for the inbox rate-limit and anonymous matchmaking controls in PR #140. The exact hosted migration-ledger row/alias and full SQL-body provenance remain part of the 42-row reconciliation; this does not authorize replaying the migration or changing migration history. The production checks were read-only and did not submit test messages or mutate queue state.


### Follow-up production verification: PR #196 chat community abuse and private-report guard

Recovered current-main migration source:
- `supabase/migrations/20261201160000_chat_community_abuse_and_private_report_guard.sql`
- Blob SHA: `b594e47042ef9b29150124f17e21a4342c9f3ce9`
- PR #196 merge commit: `b619af6b834a482c49723e949e5380f475639548`.

The hosted migration ledger currently ends at `20261130213826`; it contains no `20261201160000` row. Read-only live catalog checks also show the PR #196 protections are **not fully installed**:
- `enforce_chat_message_rate_limit()` and its `chat_message_rate_limit` trigger exist, but the live function is the older implementation: it does not reject a null `new.user_id`, does not overwrite client-supplied `created_at`, and does not serialize sends with a per-user advisory lock. Its 2-second and 20-per-minute checks are present.
- No `enforce_chat_community_rate_limit()` function or matching rate-limit triggers were found on `chat_community_posts` / `chat_community_comments`.
- No `hapn_guard_private_chat_report_insert()` function or corresponding `hapn_guard_private_chat_report_insert_trigger` was found on `chat_private_reports`.
- RLS remains enabled on the inspected chat message/community/private-report tables. That is not a substitute for the missing trigger-side rate limits and active-participant report guard.

Classification: **merged in GitHub, not present in hosted migration ledger, with missing live effects confirmed**. This is a concrete production security follow-up, not a reason to replay the migration out of order. Do not apply it until the migration-history mismatch is resolved and the migration's prerequisites/current live definitions are reconciled. No data writes were performed.

### Follow-up production verification: PR #221 Phase 5 matchmaking rate-limit restoration

Recovered current-main migration source:
- `supabase/migrations/20261201170000_phase5_restore_matchmaking_rate_limits.sql`
- Blob SHA: `48774761e83cfa9f32cefc6bacfae3fafdef3a43`
- PR #221 merge commit: `b517fb25e1829aae557441eb3817cf70191b7452`.

The hosted ledger has no `20261201170000` row. The live `chat_match_start(text)` and `chat_match_leave()` functions still contain the earlier PR #140-style rate-limit logic, but the live `chat_match_start` body does not include PR #221's Phase 5 block-aware partner exclusion (`chat_user_blocks`), stale matched-conversation cleanup, or active-conversation join to `chat_private_conversations`. Thus the old cooldown/attempt cap exists, but the later block-aware restoration is **not live-verified**. The `chat_match_rate_limits` table remains RLS-enabled and inaccessible to browser roles directly.

Classification: **merged in GitHub, not present in hosted ledger, and PR #221's block-aware matchmaking update is not reflected in the live function definition**. Do not apply this migration independently: it explicitly requires `chat_user_blocks` and the Phase 5 table/function state. Resolve migration provenance and verify those prerequisites first. No production writes were performed.


### Follow-up: Phase 5 block-controls prerequisite and deployment dependency chain

Recovered the Phase 5 migration from merged PR #163:
- `supabase/migrations/20261130230000_phase5_anonymous_chat_block_controls.sql`
- Blob SHA: `dae380ec25b6b11b16c3fe861157f9446c263ee0`
- PR #163 merge commit: `77e5b5e56601d3ac73ee3b4443bf9d1bd99e060d`
- PR #163 merged 2026-11-30, but the migration version/name is absent from the hosted migration ledger.

Read-only production catalog check confirms:
- `public.chat_user_blocks` does **not** exist.
- The live `chat_match_start(text)` does not reference `chat_user_blocks`.
- Therefore the Phase 5 block migration's database effects are not installed, despite the merged client code and migration source in GitHub.
- Supporting Phase 5 tables `chat_match_queue`, `chat_match_rate_limits`, `chat_private_conversations` exist; however this does not satisfy the missing block table / trigger prerequisite.

Deployment dependency:
1. PR #163 migration `20261130230000_phase5_anonymous_chat_block_controls.sql` must be reconciled and installed before its follow-up.
2. PR #221 migration `20261201170000_phase5_restore_matchmaking_rate_limits.sql` explicitly preflights `chat_user_blocks`; it cannot safely run while that table is absent. PR #221 is merged, but its version is also absent from the hosted ledger.
3. PR #221's live function replacement must be verified after the prerequisite is present; do not deploy it alone or bypass its preflight.

### Historical PR #106 chat-abuse migrations: superseded/unmerged

PR #106 is closed and unmerged. Its patch contains:
- `20261119000400_chat_community_abuse_controls.sql`
- `20261119000500_chat_match_stale_session_cleanup.sql`, which explicitly refuses to run unless private-chat report evidence retention migration `20261119000350` and its snapshot columns / `ON DELETE SET NULL` FK / report guard are present.
- The 00400 migration is an earlier community-abuse implementation. The later merged PR #196 migration `20261201160000_chat_community_abuse_and_private_report_guard.sql` is the current forward implementation and adds stronger server timestamp/null-identity protections plus the private-report participant guard.

Classification: PR #106 is **closed/unmerged historical source**, not an instruction to apply. Do not run its 00500 cleanup migration until the separate retention prerequisite is reconciled. PR #196 is the merged forward migration to reconcile for community abuse and report insertion protections.

### PR #228 CI recheck

For documentation commit `dd4b833d35621a2b6b1e61cae3b4f8274acb9f7b`, all eight reported checks completed successfully: Workers build, Edge Function type-check, smoke, PostgreSQL MFA runtime, admin MFA browser runtime, Supabase Auth MFA runtime, and build; deployment was skipped. PR #228 remains a draft.


### Follow-up production verification: PR #180 event-submission protections

Recovered merged migration sources from current `main`:
- `20261201100000_phase_event_submission_rate_limit.sql` — blob SHA `d13eccfa12504168badea876994fce5962474271`.
- `20261201110000_phase3_event_submission_review_mfa_guard.sql` — blob SHA `593c3f1ab4254da66ac4f547791039351f6609fa`.
- PR #180 is merged, but neither version is present in the currently reconciled hosted migration ledger (which still ends at `20261130213826`).

Read-only production catalog checks on 1 December found:
- No `public.limit_event_submission_rate()` function.
- No `event_submissions_email_created_idx` normalized-email/time index.
- No `event_submission_rate_limit` trigger on `public.event_submissions`.
- No `public.require_admin_aal2_for_sensitive_writes()` or `public.require_live_admin_session_for_sensitive_writes()` functions in the production catalog at the time of this check.
- Neither `aaa_require_live_admin_session_event_submissions` nor `require_admin_aal2_event_submissions` trigger exists on `public.event_submissions`.
- The expected `chat_match_queue`, `chat_match_rate_limits`, and `chat_private_conversations` columns used by the Phase 5 matchmaking migrations are present. This does not satisfy the missing `chat_user_blocks` prerequisite already recorded above.

Classification: **PR #180 is merged in GitHub, but both event-submission protections are absent from the live catalog**. The event submission table therefore still lacks the PR #180 database-side email quota and the two review-write MFA/live-session trigger gates. This finding supersedes any earlier wording that implied the Phase 3 guard helpers were already present; the live catalog check returned both helper lookups as NULL. Do not apply the MFA guard migration until the exact Phase 3 guard migration dependencies and migration-history mismatch are reconciled. Do not apply either PR #180 migration out of sequence. No production writes or test submissions were performed.

### PR #228 documentation CI recheck — latest head

For latest documentation commit `282da0e4d3bbe7ea68d03bc0e8b5ef03d989210e`, GitHub Actions reports:
- `Deploy Hapn to GitHub Pages`: completed successfully (run 1683).
- `Multi-college platform smoke checks`: completed successfully (run 989).

This confirms the docs branch's site deployment and multi-college smoke workflow completed successfully for that commit. It does not imply that any Supabase production migration or database change was deployed.


### Phase 3 admin MFA migration chain — exact source and live dependency check (1 December)

Recovered the complete current-main Phase 3 database migration chain and checked it against the hosted migration ledger and live catalog:

| Migration | Source / PR | Purpose | Hosted ledger |
|---|---|---|---|
| `20261130000200_phase3_admin_mfa_enforcement.sql` | PR #142; blob `97b8769f4042293b519ed1e3c23cd7868398c68d` | Creates `require_admin_aal2_for_sensitive_writes()`; installs AAL2 triggers on colleges, events, admin invitations, college email domains, hapn_inbox, profiles and event-posters storage objects | Absent |
| `20261130000300_phase3_inactive_admin_mfa_guard.sql` | PR #146; blob `6599de2e14e7ed23d58ec1c22d9016dcffedd0b6` | Corrects profile-first role resolution; inactive admin profiles cannot fall back to stale legacy `admins` rows | Absent |
| `20261130000400_phase3_admin_session_revocation.sql` | PR #149; blob `e9b6a4ffbe1b3c580e1df7117222c5c6e2eacb06` | Creates live-session database guard, deactivation session revocation trigger and protected-table session triggers | Absent |
| `20261130000500_phase3_edge_live_session_guard.sql` | PR #150; blob `5a7ae003bafb73d15539b7d3c04eb8223deaaae3` | Creates `is_live_auth_session(uuid,uuid)`, service_role-only, for trusted Edge Function session validation | Absent |

PR #142, #146, #149 and #150 are all merged into GitHub `main`. The corresponding migration files exist on current main, but **none of the four versions is present in the hosted migration ledger**. A fresh live catalog check returned NULL for all four helper functions:
- `public.require_admin_aal2_for_sensitive_writes()`
- `public.require_live_admin_session_for_sensitive_writes()`
- `public.revoke_deactivated_college_admin_sessions()`
- `public.is_live_auth_session(uuid,uuid)`

The matching trigger search returned no Phase 3 AAL2/live-session/revocation triggers on the protected `public` tables or `storage.objects`. The follow-up `20261201110000_phase3_event_submission_review_mfa_guard.sql` from PR #180 correctly preflights the first two helpers and therefore cannot run until this chain is installed. The live-session RPC is also a prerequisite for the corresponding privileged Edge Function checks in PR #150's code.

**Required dependency order:** apply/reconcile 00200, then 00300, then 00400, then 00500; verify each helper, trigger set, function ACL and deactivation behavior before proceeding. Only then can PR #180's event-submission review guard be considered. The 00200 trigger initially uses the legacy compatibility logic; 00300 must follow it so profile rows become authoritative before relying on that guard. 00400 adds the session guard and session revocation; 00500 grants the narrowly scoped session-check RPC to service_role only. This is a dependency map, not authorization to apply migrations.

**Production decision:** do not apply this chain yet. The 69-row/68-distinct-name migration-history mismatch and duplicate hosted migration name remain unresolved. The current catalog evidence proves these Phase 3 DB protections are absent; the earlier admin MFA enrollment count remains a separate rollout gate (2 of 4 active admins had verified TOTP). No production writes, admin account changes, session revocations, or migration-history edits were performed during this check.


### Phase 3 privileged Edge Function deployment audit — live source vs current main (1 December)

Read-only Supabase Edge Function inventory and source retrieval found the following production deployments:

| Function | Live version | Current-main source SHA | Live protection check |
|---|---:|---|---|
| `send-event-push` | 11 | `dba77bc27b130a679d4105d00c0631db33579620` | Missing AAL2 claim check and live-session RPC |
| `super-admin-api` | 5 | `593bf24307559b519c966eae946a051bc942f717` | Missing session_id/live-session validation and AAL2 enforcement for privileged actions |
| `fcm-notifications` | 3 | `f1fc84c72bdfd93a4c3646856f6f13a8fa6b4d75` | Missing AAL2 claim check and live-session RPC |

The deployed source was retrieved directly from the production Edge Function inventory. Its SHA values are deployment metadata, not hashes of the current-main files. The source comparison was performed against current-main files at the SHAs shown in the table.

Specific findings:
- Production `send-event-push` v11 validates the bearer token with `auth.getUser()` and checks active admin role, but does not call `auth.getClaims()`, require `aal2`, or validate `session_id` against `is_live_auth_session`. Current main adds all three checks before broadcast or automatic event push handling.
- Production `super-admin-api` v5 validates the caller with `getUser()`. Its current-main counterpart validates the JWT `session_id` through the service-role-only `is_live_auth_session` RPC and requires `aal2` for every action except the narrowly scoped invitation activation action. The live v5 source has neither check. Its invitation activation path remains email/invitation based and is intentionally exempt from AAL2 in current main.
- Production `fcm-notifications` v3 validates the user and admin role but has no AAL2 claim or live-session check. Current main adds both before sending any admin push.
- The repository frontend source contains AAL2 checks in `js/admin-mfa.js`, `js/auth.js`, and the audited admin page scripts. These are client-side gates only and do not compensate for the stale server-side Edge Function deployments.

**Classification: production Edge Functions are behind current-main security source.** This is an independently confirmed Phase 3 rollout gap, in addition to the missing database migrations. Even after the database migration chain is reconciled and installed, these three Edge Functions must be deployed from reviewed current-main source and smoke-tested with (a) non-admin, (b) admin AAL1, (c) admin AAL2 with live session, and (d) revoked-session cases.

**Do not deploy them yet:** current-main functions call `public.is_live_auth_session(uuid,uuid)`, which is not present in production until migration `20261130000500` is installed. Deploying first would make those privileged paths fail closed, potentially interrupting push broadcasts and Super Admin operations. Deployment must follow the Phase 3 DB chain and admin MFA enrollment/testing. No Edge Function was replaced, no secret was read or changed, and no production write was performed during this audit.

Production Edge Function inventory also showed `anonymous-chat-ai` v15, `send-campus-post-push` v3 and `student-brain-ai` v3; these were outside this Phase 3 admin-function comparison.


### Remaining deployed Edge Function review — student and anonymous endpoints (1 December)

Reviewed the three other deployed Edge Functions from their actual production source:

**`send-campus-post-push` v3**
- This is a student-facing, author-triggered workflow, not an admin-only action; an AAL2 requirement is not appropriate for ordinary students.
- Production source validates the Supabase bearer token with `auth.getUser()`, requires an approved `campus_members` row, verifies the caller owns the requested post, verifies post college matches the caller's college, and requires an active/non-expired post.
- Delivery is idempotency-claimed through `campus_push_deliveries`; recipients are restricted to other members of the same college; recipient count is capped at 20,000.
- No admin-role bypass is present in the inspected handler. This endpoint's deployed authorization model is consistent with its student-facing purpose. Keep it outside the Phase 3 admin AAL2 rollout; retain regression tests for membership, post ownership, college scope and idempotency.

**`student-brain-ai` v3**
- Production source requires a Bearer token and validates it server-side using `auth.getUser(token)` before processing AI requests.
- It is a signed-in workspace/student assistant endpoint, not an admin privileged-write endpoint. No AAL2 requirement is indicated by its current purpose.
- It has request field bounds for message, workspace JSON size, allowed source count and inline file base64/MIME types. A separate per-user server-side request quota was not confirmed in the inspected handler; this should be assessed as an AI cost-abuse/rate-limit task, not an admin MFA defect.
- CORS allowlist contains `one-7na.pages.dev` and `arbaj-k.github.io`; verify that these are still the intended production origins before any future frontend migration.

**`anonymous-chat-ai` v15 — security finding**
- The production handler does not read or validate an Authorization bearer token.
- It accepts POST requests with a message and optional history, then uses the server-side `GEMINI_API_KEY` to call Gemini. It falls back to a local reply when the key is absent or the provider fails.
- No server-side per-IP/per-user rate limit, quota, concurrency cap, or authentication check was found in the deployed source. CORS is restricted to `https://hapn.info`, but CORS is not authentication and does not prevent direct non-browser requests.
- This creates an unauthenticated AI-provider cost-abuse risk if the Gemini key is configured. The message and history are length-limited after JSON parsing, but the total incoming request body size is not bounded before parsing.
- This endpoint is intentionally for anonymous chat, so requiring a signed-in student session may break intended guest functionality. The safer remediation is a server-side abuse-control design compatible with guest use: strict request-body cap, per-IP and/or privacy-preserving client quota, per-session limits where an anonymous Supabase identity exists, concurrency/timeout limits, and provider spending/usage alerts. Do not expose the Gemini key or trust CORS as a security control.

**Classification:** `send-campus-post-push` and `student-brain-ai` use user-authenticated flows appropriate to their purposes and are not Phase 3 admin MFA targets. `anonymous-chat-ai` needs a separate guest-compatible abuse/cost-control fix. No Edge Function was deployed or modified during this review.
