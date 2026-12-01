# Phase 5 — Campus Board Integration and Unified Student Identity Checkpoint

Date: 2026-12-02
Repository: `Arbaj-k/hapn`
Branch reviewed: `docs/dec1-live-privilege-checkpoint`

## Source review

Reviewed the Campus Board author/college immutability forward migration, its static and PostgreSQL fixture tests, the unified chat identity migration, the chat browser client and its static/PostgreSQL tests, and the Phase 5 chat report-retention migration.

### Campus Board identity

- The forward migration `20261201000100_campus_post_identity_forward_hardening.sql` recreates `prevent_campus_post_identity_change()` and the `campus_posts_identity_immutable` trigger.
- The trigger rejects changes to both `user_id` and `college_id` on existing posts.
- Its static test checks both immutability conditions and confirms the migration contains no delete/truncate/drop-column operation.
- Existing Campus Board tables are present in production with RLS enabled.

### Unified chat identity

- The source migration `20261202000100_unify_chat_auth_identity.sql` introduces server-owned stable chat nicknames, sender identity triggers, authenticated-account chat, private participant checks, block-aware matchmaking and rate limits.
- Legacy anonymous Auth sessions remain supported for compatibility; new chat sessions use the shared Hapn Auth session.
- Client code uses `window.sb` first and only falls back to an already-existing anonymous session. It does not create new anonymous Auth accounts.
- The migration retains legacy message history and does not rewrite old messages.
- Browser grants are narrowed so queue/conversation lifecycle and destructive message/report operations are not direct REST writes.
- The PostgreSQL fixture covers stable server nicknames, nickname spoof prevention, normal-account matchmaking, block exclusion, private report restrictions and legacy-history preservation.

### Chat report retention and abuse controls

- The repository contains a forward migration for preserving public/private report evidence across message/account deletion and hardening audit/queue privileges.
- Its preflight intentionally aborts if required moderation tables are absent or stale queue references exist.
- The later community-abuse migration adds rate limiting and an open-conversation private-report guard; this remains a separate dependency in the ordered migration chain.

## Fresh production read-only checks

The production Supabase project was queried read-only on 2026-12-02.

Present:
- `campus_posts`, `campus_connect_requests`, `campus_members`, `campus_member_private`, `campus_notifications`, and `campus_post_reports` tables.
- RLS enabled on all six inspected Campus Board tables.
- Legacy `chat_match_start` and `chat_match_leave` functions.
- Existing `chat_message_rate_limit` trigger on `chat_messages`.

Absent:
- `chat_user_blocks`
- `chat_user_identities`
- `get_or_create_chat_nickname()`
- `hapn_assign_chat_sender_identity()`
- `prevent_campus_post_identity_change()`
- Community post/comment rate-limit function
- Private-chat report guard function
- New chat sender identity and Campus Board post identity triggers

This means the source changes are **not active in production**. The live matchmaking RPCs are still the older deployed implementations.

## Test / CI status

- Static and PostgreSQL runtime test files are present in the branch.
- GitHub workflow-run lookup for the unified-chat source commit returned no workflow runs. No CI pass is claimed.
- PostgreSQL fixtures have not been run against a disposable restored production-like database in this checkpoint.
- No live browser/E2E verification was performed.

## Migration and deployment safety

- Hosted migration ledger provenance mismatch remains unresolved; source filename matching cannot safely establish exact hosted SQL equivalence.
- The Phase 5 migration chain includes prerequisites for moderation tables, report retention, block controls, rate limits, and unified identity. Do not apply an isolated later migration or reorder them.
- No production SQL, Auth, Storage, Edge Function, or data mutation was performed.
- No migration repair, `--include-all`, manual ledger edit, PR merge, or production deployment was performed.

## Next safe execution sequence

1. Recover exact hosted SQL provenance and dependency order before considering any migration push.
2. Run all Phase 5 migrations on a disposable restored database, including PostgreSQL fixtures and concurrency tests.
3. Verify Campus Board posts cannot change author/college, student profile references use opaque public IDs, and connection-request RPCs remain college-scoped.
4. Test chat on the preserved UI with both a normal Hapn account and a pre-existing anonymous account, including group chat, private matching, blocking, reporting and account sign-out.
5. Repeat live read-only preflight and obtain explicit production deployment approval only after backup/restore readiness.

## Decision

**Phase 5 source integration is implemented/reviewed, but production activation is blocked.** The live catalog confirms the key forward identity and block objects are still absent. Migration-history provenance and isolated integration testing remain release blockers.
