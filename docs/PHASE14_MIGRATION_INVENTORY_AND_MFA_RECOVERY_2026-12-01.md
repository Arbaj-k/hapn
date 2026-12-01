# Phase 14 — Migration Inventory & Concurrent MFA Recovery

Date: 2026-12-01
Repository: `Arbaj-k/hapn`
Supabase project: `xeablvxtlxdwuiiawsgq`

## Part A — Current migration inventory reconciliation

A fresh read-only comparison of current `main` and the hosted Supabase migration ledger returned:

| Measure | Result |
|---|---:|
| Timestamp-prefixed SQL files in current `main` | 87 |
| Hosted migration ledger rows | 69 |
| Exact version matches | 1 |
| Exact version + name matches | 1 |
| Current source filenames whose migration name appears in hosted ledger | 26 |
| Current source filenames with no same-name hosted row | 61 |
| Hosted rows without a current source file at the same version | 68 |
| Duplicate hosted migration names | 1 name, 2 versions |
| Duplicate hosted version IDs | 0 |

The duplicate name remains `remove_fest_activity_limit`, with hosted versions `20261020212123` and `20261020212316`. Phase 13 documents the live effect-level check.

### Interpretation

- Filename/name matches are useful search clues, not proof that the SQL bodies are identical.
- A missing same-version source file does not prove a migration was never applied; historical migrations were renamed, re-timestamped, consolidated or removed from the current tree.
- A source file without a same-name hosted row does not prove that it is unapplied; it may have been applied under a different historical version/name.
- The counts must not be summed into a count of unapplied migrations.
- The sole exact version/name match does not reconcile the other historical migrations or clear Phase 3–9 production dependencies.

### Safe disposition

No `db push --include-all`, `migration repair`, manual ledger update, `apply_migration`, selective replay or destructive rollback was performed. Preserve the live ledger until exact historical SQL bodies or deployment artifacts are recovered and reviewed.

## Part B — Admin MFA duplicate-enrollment recovery

Recent Auth logs contained duplicate authenticator friendly-name conflicts (HTTP 422). The current MFA page previously listed factors before enrollment, but a concurrent tab could create a factor between the list and enroll requests.

Updated `js/admin-mfa.js` on `main`:
1. Detects a duplicate-friendly-name/factor-exists response from enrollment.
2. Re-reads the user's TOTP factors.
3. If a verified factor now exists, switches to challenge mode and asks the user to verify with their existing authenticator.
4. If only an unfinished factor exists, fails closed with a clear recovery message rather than creating/deleting factors.
5. Leaves unrelated enrollment errors unchanged.

Updated `tests/admin-mfa-enforcement.test.cjs` with static regression assertions for conflict detection, factor re-read and challenge recovery.

### Commits

- MFA source fix: `ca2b24cc162e3fc179527fcd5923c21105bbe38e`
- MFA regression assertion: `38bfe00123b94ed3ada3b067524aad4faf2fd089`
- Assertion correction: `eb4ba978bcc793354c3d59f3410d34cf65aaba35`

The updated source was fetched back from GitHub and verified to contain the recovery path. GitHub returned no workflow runs and no combined-status entries for the final commit; CI is therefore **not claimed as passed**. The regression assertion has not been executed in a local test runner in this session.

## Overall status

**Phase 14 source hardening and read-only inventory completed.** Migration history remains unreconciled and hosted signup/profile/verification dependencies remain inactive. The MFA fix is committed to `main`, but production behavior awaits a safe test run and deployment path. No production Auth factors, sessions, database rows, schema, migration ledger, secrets, Edge Functions or deployments were changed.
