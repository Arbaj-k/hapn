# Phase 25 — Historical Migration SQL Recovery & Applied-Body Verification

Date: 2026-12-01  
Repository: `Arbaj-k/hapn`  
Supabase project: `xeablvxtlxdwuiiawsgq`  
Scope: GitHub history recovery and read-only hosted-ledger comparison. No production database changes.

## Executive result

Historical source SQL was recovered from GitHub path history for the Phase 4 migration chain and the duplicate Fest migration. This establishes what SQL existed in repository history and how it evolved. It does **not** establish which exact SQL body was executed on the hosted database: Supabase's migration ledger exposes version/name metadata, not a stored SQL body or body hash.

The five Phase 4 migration versions below were all absent from the latest hosted ledger snapshot. The live schema audit independently confirms that the Phase 4 profile columns, verification tables, public student profile view and verification RPCs are not present. The old Auth signup trigger is still active.

**Decision:** Phase 4 applied-body status remains **UNRESOLVED / NOT APPLIED according to current ledger and schema evidence**. Do not repair the migration ledger or apply the chain until full dependency and staging validation are complete.

## Hosted state rechecked

Read-only production results:

- Non-anonymous Auth users: 14.
- Existing `public.profiles` rows: 4 (1 `super_admin`, 3 `college_admin`).
- Auth users without a profile: 10.
- Current `profiles` schema has only the legacy eight columns: `user_id,email,full_name,role,college_id,is_active,created_at,updated_at`.
- Current `profiles_role_check` allows only `super_admin` and `college_admin`; `student` is not yet allowed.
- Auth trigger `on_auth_user_created_campus_member` still calls `public.handle_campus_member_signup()`.
- That legacy function checks the primary Auth email domain against active college-domain mappings and raises `This email domain is not approved for Campus Board` when it cannot map the domain.
- Phase 4 tables `college_verification_tokens` and `college_verification_requests` are absent.
- Phase 4 public student profile view and `issue_college_verification_token(uuid,text)` RPC are absent.
- Hosted ledger snapshot contains 69 rows; none of the five Phase 4 versions below is present.
- No staging branch was created. No migration was applied and no production row was changed.

## Phase 4 source-history recovery

GitHub path history results and current blob identities:

| Migration version | Path-history commits | Earliest recovered commit / source blob | Current main blob | Current bytes | Assessment |
|---|---:|---|---|---:|---|
| `20261130190000` core student profiles + verification | 28 | `e48d832be99f34dc01d82c49507124f43d842738` / `e69d194ed35d9778bc8be3919253ec4e2529d1db` (27,029 B) | `6620f0c8ed68a509289bb3abcb10587bcd3b6eef` | 32,813 | Recovered; heavily revised; applied body unverified |
| `20261130200000` finalize verification | 1 | `6c23ff03367ff006e01f6b48859fbfb3c63810f7` / `943835e3eb0c8f74085a322fb81f4ba7cdf826d1` (1,416 B) | `943835e3eb0c8f74085a322fb81f4ba7cdf826d1` | 1,416 | Recovered; applied body unverified |
| `20261130210000` cancellation status | 3 | `293a427f88c0c2784d945d690fc55162e2b74ec3` / `42a862f3ce9bb6433da23c0e5321408bd4a11e60` (1,839 B) | `42a862f3ce9bb6433da23c0e5321408bd4a11e60` | 1,839 | Recovered; applied body unverified |
| `20261130220000` atomic email rate limit | 8 | `6144d9c2627b6364a500ddc7cddf1b5307d86ce1` / `95e280109cccc020f123467b0f6e5f83212cf599` (2,642 B) | `8020d07e5fcd5335e45b1a5575294f92642be61c` | 6,084 | Recovered; materially revised; applied body unverified |
| `20261201180000` opaque public student IDs | 2 | `67f940ccd68aa708ddeca6f91d737ef1f3143998` / `7d071d48a4efbc9cdce16629b8a9c1b753c94cf5` (6,367 B) | `e5f468a3fca1d6472fd83b4f68e2863c8406f75d` | 6,383 | Recovered; current body adds explicit transaction boundaries; applied body unverified |

Git blob SHAs above are Git object SHA-1 identifiers, not SHA-256 checksums.

### Important history changes

The core migration had 28 commits between its initial commit and current source. Its history includes SQL syntax/token validation repairs, removal of duplicated verification RPC definitions, live AAL2 restrictions on admin queue/review operations, college-switch token invalidation, Campus Board privilege revocation, and preservation of the primary Auth email during profile backfill. Do not apply an intermediate historical version.

The rate-limit migration had eight commits. The history records restoration and hardening of token-hash validation, serializing issuance against college switching, rejecting token issuance for already-verified profiles, and removal of a duplicated SQL tail. Current source is materially larger than the initial source.

The public-ID migration's first recovered blob had no explicit `BEGIN`/`COMMIT`; current main blob does. The atomicity correction is present in commit `5fa661341be86160963f9983a86c3f49e79bf476`. Only the current main body should proceed to staging review.

All five current Phase 4 migration files contain one explicit transaction boundary pair. This is a source-level observation, not evidence that the hosted database executed them.

## Duplicate Fest migration provenance

Hosted ledger contains two rows with the same name:

- `20261020212123 remove_fest_activity_limit`
- `20261020212316 remove_fest_activity_limit`

One historical/current source file was recovered:

- Path: `supabase/migrations/20261021_remove_fest_activity_limit.sql`
- Historical commit: `7b63eccf3066decd833d097f5d7402e1690c81f8`
- Blob: `2349a357bef582717bef9d1cad046573ad438014`
- Body: `alter table public.fests drop constraint if exists fests_activities_array_max_20;`

The live constraint lookup previously returned no matching constraint. This is consistent with the intended effect being present, but cannot prove which ledger version executed it, whether both versions ran equivalent SQL, or whether another deployment path removed the constraint.

**Classification:** historical source recovered; exact body-to-ledger attribution unresolved. Do not delete, rename, or edit either ledger row based on this evidence alone.

## Applied-body classification

| Item | Classification | Why |
|---|---|---|
| Phase 4 core migration | UNRESOLVED; current ledger/schema indicate not active | Current version absent from ledger and expected schema objects absent; no deployed SQL body available |
| Phase 4 follow-up migrations | UNRESOLVED; current ledger/schema indicate not active | All four versions absent from ledger; dependencies absent |
| Duplicate Fest entries | UNRESOLVED attribution | One source body and final effect known, but no per-version deployed body |
| GitHub historical source bodies | RECOVERED SOURCE ONLY | Git commit/blob proves repository content at a commit, not hosted execution |

No migration is classified VERIFIED-APPLIED because there is no deployment artifact or database evidence tying an exact SQL body/hash to a hosted migration version.

## Required evidence still missing

To upgrade source recovery to applied-body verification, collect any available:

1. Supabase CLI `supabase migration list` output captured at the relevant deployment time and deployment command logs.
2. CI/CD artifacts containing the exact SQL files deployed, including commit SHA and artifact checksum.
3. SQL Editor execution history/export or operator deployment records that include exact SQL text.
4. A database backup or historical schema snapshot from immediately after the relevant migration batch.
5. Any local migration directory/archive used by the original production deploy, including its Git commit.

The hosted ledger alone cannot supply the missing SQL bodies. Do not infer an applied body from a matching filename, commit date, or current schema effect.

## Phase 4 staging gate

Before any production activation:

- Validate all five current mainline SQL files in a disposable/staging database created from a production schema/data-safe clone or equivalent representative fixture.
- Confirm the migration chain's prerequisites: `profiles`, `campus_members`, `colleges`, `college_email_domains`, `admin_invitations`, existing profile audit triggers/policies, and dependent Campus Board relations/functions.
- Verify admin profile preservation and the exact 10-user backfill preview.
- Verify Auth insert and email-confirmation triggers, personal-email signup, idempotent profile provisioning, and existing pending admin invitations.
- Verify student self-update protections, college-change invalidation, email token single-use/user binding/rate limits, AAL2 review queue, Campus Board access gating, and public opaque IDs.
- Run rollback/restore rehearsal and compare before/after row counts and security policies.
- Only then prepare a separately reviewed production change window.

No staging branch was created because branch creation may incur recurring charges. No production mutation was performed in this phase.

## Next action

Proceed with a read-only Phase 4 dependency/security preflight and prepare a staging validation package. Production migration application, ledger repair, and backfill remain blocked until applied-body provenance and staging gates are resolved.
