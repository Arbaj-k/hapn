const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const config = fs.readFileSync('netlify.toml', 'utf8');
const match = config.match(/Content-Security-Policy\s*=\s*"([^"]+)"/);
assert.ok(match, 'global Content-Security-Policy header must exist');
const policy = match[1];
const directives = new Map();
for (const item of policy.split(';').map(x => x.trim()).filter(Boolean)) {
  const [name, ...values] = item.split(/\s+/);
  assert.ok(!directives.has(name), `duplicate CSP directive: ${name}`);
  directives.set(name, values);
}
const has = (directive, value) => (directives.get(directive) || []).includes(value);

test('required browser security directives are present', () => {
  for (const [directive, value] of [
    ['default-src', "'self'"], ['object-src', "'none'"],
    ['base-uri', "'self'"], ['frame-ancestors', "'none'"],
    ['script-src', "'self'"], ['worker-src', 'blob:']
  ]) assert.ok(has(directive, value), `${directive} must include ${value}`);
  assert.ok(has('connect-src', 'https://*.supabase.co'));
  assert.ok(has('connect-src', 'wss://*.supabase.co'));
});

test('known first-party integrations are not blocked by the global policy', () => {
  for (const origin of [
    'https://cdn.jsdelivr.net', 'https://www.googletagmanager.com',
    'https://www.google-analytics.com', 'https://static.cloudflareinsights.com',
    'https://cdn.onesignal.com', 'https://www.gstatic.com',
    'https://challenges.cloudflare.com'
  ]) assert.ok(has('script-src', origin), `script-src missing ${origin}`);
  for (const origin of [
    'https://fonts.googleapis.com', 'https://fonts.gstatic.com'
  ]) assert.ok(has(origin.includes('fonts.googleapis') ? 'style-src' : 'font-src', origin));
  assert.ok(has('frame-src', 'https://challenges.cloudflare.com'));
  assert.ok(has('connect-src', 'https://firebaselogging.googleapis.com'));
  assert.ok(has('connect-src', 'https://*.onesignal.com'));
});

test('no unrestricted wildcard source is allowed', () => {
  for (const [name, values] of directives) {
    assert.ok(!values.includes('*'), `${name} must not allow wildcard *`);
  }
});

test('transport and MIME hardening headers remain configured', () => {
  assert.match(config, /Strict-Transport-Security\s*=\s*"max-age=31536000"/);
  assert.match(config, /X-Content-Type-Options\s*=\s*"nosniff"/);
  assert.match(config, /X-Frame-Options\s*=\s*"DENY"/);
  assert.match(config, /Referrer-Policy\s*=\s*"strict-origin-when-cross-origin"/);
});
