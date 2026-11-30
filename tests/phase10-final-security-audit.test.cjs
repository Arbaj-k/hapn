'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
const excludedBrowserDirs = new Set(['.git', '.github', 'node_modules', '_site', 'docs', 'tests', 'supabase', 'cloudflare']);
const walk = (dir) => fs.readdirSync(path.join(root, dir), { withFileTypes: true }).flatMap((entry) => {
  if (entry.isDirectory() && excludedBrowserDirs.has(entry.name)) return [];
  const full = path.join(dir, entry.name);
  if (entry.isDirectory()) return walk(full);
  return [full];
});

// Browser builds may contain only the public Supabase anon/publishable key.
const gitignore = read('.gitignore');
const example = read('.env.example');
const build = read('build-config.js');
assert.match(gitignore, /^\.env$/m);
assert.match(gitignore, /^\/js\/config\.js$/m);
assert.match(example, /SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_OR_PUBLISHABLE_KEY/);
assert.doesNotMatch(example, /sb_secret_[A-Za-z0-9_-]{20,}/);
assert.match(build, /sb_secret_/i);
assert.match(build, /payload\.role !== 'anon'/);
assert.match(build, /service-role keys are forbidden/i);

// High-confidence secret patterns must never appear in browser-delivered source.
const browserFiles = walk('.')
  .filter((file) => /\.(?:html|js|css)$/i.test(file) && !file.endsWith('/config.js'));
const secretPatterns = [
  /sb_secret_[A-Za-z0-9_-]{20,}/i,
  /-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----/,
  /\bgh[pousr]_[A-Za-z0-9]{30,}\b/,
  /\bxox[baprs]-[A-Za-z0-9-]{20,}\b/,
  /\bAKIA[0-9A-Z]{16}\b/
];
for (const file of browserFiles) {
  const source = read(file);
  for (const pattern of secretPatterns) {
    assert.doesNotMatch(source, pattern, 'Potential private credential in browser source: ' + file);
  }
}

// A manual dispatch from a feature branch must never publish a Pages artifact.
const pages = read('.github/workflows/pages.yml');
assert.match(pages, /if: github\.event_name != 'pull_request' && github\.ref == 'refs\/heads\/main'/);
assert.match(pages, /needs: build/);
for (const excluded of [
  '--exclude="supabase/"','--exclude="tests/"','--exclude="docs/"',
  '--exclude="cloudflare/"','--exclude=".env.*"','--exclude="wrangler.toml"'
]) assert.ok(pages.includes(excluded), 'Pages artifact must exclude ' + excluded);
const workerWorkflow = read('.github/workflows/deploy-security-worker.yml');
assert.match(workerWorkflow, /confirm_production_deploy/);
assert.match(workerWorkflow, /inputs\.confirm_production_deploy == 'yes'/);
assert.match(workerWorkflow, /default: "no"/);
assert.match(workerWorkflow, /branches: \[main, master\]/);

// The security headers must support the first-party QR scanner without granting
// microphone or geolocation access.
const worker = read('cloudflare/production-headers-worker.js');
const netlify = read('netlify.toml');
const attendance = read('js/attendance.js');
assert.match(attendance, /navigator\.mediaDevices\.getUserMedia/);
assert.match(worker, /Permissions-Policy.*camera=\(self\), microphone=\(\), geolocation=\(\)/);
assert.match(netlify, /Permissions-Policy = "camera=\(self\), microphone=\(\), geolocation=\(\)"/);
const scriptPolicy = worker.match(/"script-src " \+ SCRIPT_SOURCES\.join\(" "\) \+ "([^"]+)"/);
assert.ok(scriptPolicy, 'Worker must build an explicit script-src policy');
assert.doesNotMatch(scriptPolicy[0], /unsafe-inline/i);
assert.match(worker, /frame-ancestors 'none'/);
assert.match(worker, /object-src 'none'/);
assert.match(worker, /X-Content-Type-Options/);
assert.match(worker, /Strict-Transport-Security/);

// Production PWA cache must not store authenticated, attendance, or admin routes.
const sw = read('sw.js');
assert.match(sw, /request\.headers\.has\('authorization'\)/);
assert.match(sw, /PRIVATE_PATH/);
assert.match(sw, /admin\|profile\|my-registrations\|attendance/);
assert.match(sw, /url\.origin !== self\.location\.origin/);
assert.match(sw, /key\.startsWith\(CACHE_PREFIX\)/);

// Privileged admin endpoints use exact Hapn origins, AAL2 and live-session checks.
for (const file of [
  'supabase/functions/super-admin-api/index.ts',
  'supabase/functions/send-event-push/index.ts'
]) {
  const source = read(file);
  assert.match(source, /https:\/\/hapn\.info/);
  assert.match(source, /https:\/\/www\.hapn\.info/);
  assert.doesNotMatch(source, /Access-Control-Allow-Origin["']?\s*[:=]\s*["']\*["']/i);
  assert.match(source, /getClaims/);
  assert.match(source, /is_live_auth_session/);
  assert.match(source, /aal2/);
}
for (const file of [
  'supabase/functions/college-staff/index.ts',
  'supabase/functions/college-verification/index.ts',
  'supabase/functions/submit-hapn-inbox/index.ts'
]) {
  const source = read(file);
  assert.match(source, /https:\/\/hapn\.info/);
  assert.match(source, /https:\/\/www\.hapn\.info/);
  assert.doesNotMatch(source, /Access-Control-Allow-Origin["']?\s*[:=]\s*["']\*["']/i);
}

// Migration version identifiers must be unique and monotonically ordered.
const migrations = fs.readdirSync(path.join(root, 'supabase/migrations'))
  .filter((file) => file.endsWith('.sql')).sort();
const fullVersions = migrations.map((file) => file.match(/^(\d{14})_/));
const legacyVersions = migrations.map((file) => file.match(/^(\d{8})_/));
assert.ok(migrations.every((file, index) => fullVersions[index] || legacyVersions[index]),
  'Every migration must have a timestamped version');
const fullIds = fullVersions.filter(Boolean).map((match) => match[1]);
assert.equal(new Set(fullIds).size, fullIds.length, '14-digit migration versions must be unique');
assert.deepEqual(fullIds, [...fullIds].sort(), '14-digit migration filenames must be ordered by version');
const legacyIds = legacyVersions.filter(Boolean).map((match) => match[1]);
const legacyCounts = new Map();
for (const id of legacyIds) legacyCounts.set(id, (legacyCounts.get(id) || 0) + 1);
const legacyCollisions = [...legacyCounts].filter(([, count]) => count > 1).map(([id]) => id).sort();
assert.deepEqual(legacyCollisions, ['20261010', '20261020', '20261021', '20261114', '20261119'],
  'Legacy date-only migration collisions must be explicitly tracked and reconciled before db push');

console.log('Phase 10 final security and deployment-readiness checks passed.');
