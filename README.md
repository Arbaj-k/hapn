# Hapn

Hapn is a multi-college campus community platform at [hapn.info](https://hapn.info/). It is a static HTML/CSS/JavaScript frontend backed by Supabase, with supporting Cloudflare and Firebase integrations.

> **Security:** Never commit service-role keys, database passwords, OAuth client secrets, private API tokens, or other server credentials. The Supabase anon/publishable key and public provider identifiers are designed to be visible in the browser; database access must be protected by Row Level Security (RLS). If a private credential was ever committed, rotate it. Removing it from the latest revision does not remove it from Git history.

## Platform areas

The repository contains the public campus website and student-facing routes, including:

- College selection and multi-college event discovery
- Student authentication, profiles and college verification
- Event submission, registration and attendance workflows
- Clubs and club event publishing
- Campus Board, inbox/chat and anonymous chat
- College Admin and Super Admin portals
- PWA/offline and notification-related frontend support

Feature access and data visibility are controlled by application roles, college membership and database policies. A hidden page or UI control is not an authorization boundary.

## Technology

- **Frontend:** static HTML, CSS and browser JavaScript
- **Database and authentication:** Supabase (PostgreSQL, Auth, Storage, RLS and Edge Functions)
- **Hosting:** GitHub Pages workflow; the repository also contains Cloudflare Worker configuration and supporting integrations
- **Quality checks:** Node.js test scripts in `tests/` and GitHub Actions workflows

There is no single frontend package manifest at the repository root. Build and deployment steps are defined in `.github/workflows/`.

## Repository guide

| Path | Purpose |
|---|---|
| `index.html`, route folders and root HTML files | Public site and route entry points |
| `admin/` | College Admin and Super Admin pages |
| `student/`, `profile/`, `clubs/`, `chat/`, `connect/` | Student and community routes |
| `js/`, `css/` | Browser application code and styles |
| `assets/` | Images and static assets |
| `supabase/migrations/` | Ordered database migration history |
| `supabase/functions/` | Supabase Edge Functions |
| `tests/` | Regression, security and workflow tests |
| `docs/` | Security reviews, migration evidence, feature runbooks and setup notes |
| `dev/` | Development previews and feature setup references |
| `.github/workflows/` | CI, browser tests and deployment workflows |
| `build-config.js`, `generate-sitemap.js` | Build-time browser config and sitemap generation |

## Local development

1. Clone the repository and use a current Node.js runtime for the repository's scripts and tests.
2. Review `.env.example` and `build-config.js`. Supply only the public browser configuration values required for local frontend operation.
3. Generate the local browser config with:

   ```bash
   node build-config.js
   ```

4. Serve the repository root with a local static web server. For example:

   ```bash
   python3 -m http.server 8000
   ```

5. Open [http://localhost:8000](http://localhost:8000).

Do not commit generated configuration, local environment files, or secrets. Some flows require correctly configured Supabase Auth redirects, Edge Functions, provider credentials, or a staging backend; a static local server alone does not reproduce those services.

## Tests

Run an individual regression test with Node.js, for example:

```bash
node tests/production-hardening-smoke.cjs
node tests/chat-pwa-lifecycle.test.cjs
```

The GitHub Actions workflows define the authoritative CI test set, including build, security, database simulation and browser-runtime checks. A local test passing does not prove a hosted integration is healthy.

## Database and deployment safety

- Treat `supabase/migrations/` as ordered, reviewed history. Do not run the old bootstrap/sample SQL instructions from historic documentation against an existing environment.
- Before applying a migration, reconcile the target database's migration history and schema, review the migration, and use a staging project or disposable database where possible.
- Do not apply every pending repository migration blindly. Some committed migrations and feature runbooks explicitly document work that has not been activated in hosted production.
- Production database changes, secret changes and deployment require the project's normal approval and release process. A pull request build is not permission to deploy.
- The GitHub Pages workflow builds and tests the site; its deployment job is restricted to pushes to `main` (or an explicit workflow dispatch under the workflow's conditions). Review the workflow before changing release behavior.

For the current deployment and migration procedure, use the relevant, dated runbooks in `docs/` and the applicable Supabase project state. Do not assume an old guide describes the current production schema.

## Security references

- [Security audit](SECURITY_AUDIT.md) — scope, findings, limitations and required owner actions from the documented audit.
- [Production audit](PRODUCTION_AUDIT.md) — production readiness and audit notes.
- [Multi-college setup](docs/MULTI_COLLEGE_SETUP.md) — historical setup and migration guidance; verify current migration state before following its steps.
- [Club event publishing](docs/CLUB_EVENT_PUBLISHING.md) — feature behavior and migration dependencies.
- [Turnstile inbox setup](docs/TURNSTILE_INBOX_SETUP.md) — inbox integration setup notes.

Security documents are evidence snapshots, not a guarantee that every finding is resolved today. Recheck live settings and hosted database state before relying on them.

## Contribution guidelines

- Keep changes scoped and preserve current student, College Admin and Super Admin workflows.
- Do not delete migrations, audit evidence, security tests, compatibility routes or feature setup material solely because a direct HTML reference is not obvious.
- Add or update regression tests when changing authorization, college isolation, authentication, chat, registration or admin behavior.
- Prefer reviewed forward migrations over editing historical migrations.
- Never merge or deploy a change based only on a successful build; inspect all required checks and runtime evidence.
