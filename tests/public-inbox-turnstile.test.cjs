const fs = require('node:fs');
const assert = require('node:assert/strict');

const html = fs.readFileSync('send-message/index.html', 'utf8');
const client = fs.readFileSync('js/send-message.js', 'utf8');
const edge = fs.readFileSync('supabase/functions/submit-hapn-inbox/index.ts', 'utf8');
const requestBody = fs.readFileSync('supabase/functions/_shared/inbox-request-body.ts', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20261130180000_inbox_turnstile_server_verification.sql', 'utf8');
const idempotencyMigration = fs.readFileSync('supabase/migrations/20261202100000_hapn_inbox_idempotency.sql', 'utf8');
const turnstileValidator = fs.readFileSync('supabase/functions/_shared/turnstile-verification.ts', 'utf8');
const worker = fs.readFileSync('cloudflare/production-headers-worker.js', 'utf8');

assert.match(html, /challenges\.cloudflare\.com\/turnstile\/v0\/api\.js/);
assert.match(html, /id="turnstile-widget"/);
assert.ok(html.indexOf('id="turnstile-api"') < html.indexOf("/js/send-message.js"), "Turnstile script element must exist before the client registers its load listener");
assert.doesNotMatch(html, /onload=/i, "Inline event handlers are blocked by the production CSP");
assert.match(client, /turnstile\.render/);
assert.match(client, /addEventListener/);
assert.match(client, /action:\s*["']hapn_contact["']/);
assert.match(client, /functions\.invoke\(["']submit-hapn-inbox["']/);
assert.doesNotMatch(client, /rpc\(["']submit_hapn_inbox["']/,
  'Browser must not call the privileged inbox RPC directly');
assert.match(edge, /Access-Control-Allow-Headers.*authorization, apikey, content-type, x-client-info, x-supabase-api-version/,
  'Supabase Edge Function preflight must allow the SDK request headers');
assert.match(edge, /Deno\.env\.get\(["']TURNSTILE_SECRET_KEY["']/);
assert.match(edge, /challenges\.cloudflare\.com\/turnstile\/v0\/siteverify/);
assert.ok(edge.includes("readInboxJsonBody(req.body, 16000)"), "Edge Function must enforce the 16KB request limit");
assert.match(requestBody, /getReader\(\)/,
  'Request body size must be enforced from the stream, even when Content-Length is absent');
assert.doesNotMatch(edge, /Number\(req\.headers\.get\(["']content-length["']\)/,
  'Content-Length must not be the sole request-size enforcement');
assert.ok(requestBody.includes('fatal: true') && requestBody.includes('new TextDecoder'), 'Request JSON must be decoded as strict UTF-8');
assert.match(edge, /classifyTurnstileResponse\(verifyResponse\)/);
assert.match(turnstileValidator, /result\.success === true/);
assert.match(turnstileValidator, /result\.hostname === "hapn\.info"/);
assert.match(turnstileValidator, /result\.hostname === "www\.hapn\.info"/);
assert.match(turnstileValidator, /result\.action === "hapn_contact"/);
assert.ok(edge.includes('adminClient.rpc("submit_hapn_inbox_idempotent"'));
assert.match(migration, /grant execute[\s\S]*to service_role/i);
assert.match(migration, /revoke all[\s\S]*from public, anon, authenticated/i);
assert.match(migration, /pg_advisory_xact_lock/);
assert.match(migration, /v_email_day >= 8/);
assert.match(migration, /v_user_day >= 12/);
assert.match(worker, /https:\/\/challenges\.cloudflare\.com/);
console.log('Public inbox Turnstile server-verification checks passed.');

assert.ok(client.includes('if(submissionInFlight)return;'), 'Repeated submit events must be ignored while a request is in flight');
assert.ok(client.includes('submissionInFlight=false'), 'Client must track an in-flight submission independently of button disabled state');
assert.ok(client.includes('submissionInFlight=true;submissionAttempted=true;button.disabled=true;'));
assert.ok(client.includes('finally{submissionInFlight=false;'), 'The in-flight lock must always release after success or failure');
assert.match(edge, /submit_hapn_inbox_idempotent/);
assert.ok(idempotencyMigration.includes("create table if not exists public.hapn_inbox_idempotency"));
assert.match(idempotencyMigration, /pg_advisory_xact_lock/);
assert.match(idempotencyMigration, /request_fingerprint bytea not null/);
assert.match(idempotencyMigration, /extensions\.digest\(convert_to\(v_request_payload::text, 'UTF8'\), 'sha256'\)/);
assert.doesNotMatch(idempotencyMigration, /^\\s*request_payload jsonb/im, 'Idempotency table must not persist raw personal data');
assert.match(idempotencyMigration, /i\.request_fingerprint[\s\S]*v_existing_fingerprint/);
assert.match(idempotencyMigration, /v_existing_fingerprint is distinct from v_request_fingerprint/);
assert.match(idempotencyMigration, /'college_id', p_college_id/);
assert.match(idempotencyMigration, /'source_label', nullif\(pg_catalog\.btrim\(p_source_label\), ''\)/);
assert.match(idempotencyMigration, /return v_submission_id/);
assert.match(idempotencyMigration, /already used for different details/);
assert.ok(idempotencyMigration.includes("to service_role"));
assert.ok(idempotencyMigration.includes("from public, anon, authenticated"));
assert.ok(client.includes("sessionStorage.setItem('hapn_inbox_submission',key)"), "Only the opaque idempotency key should persist across reloads");
assert.ok(client.includes("form.addEventListener('input'"), "Editing the form must invalidate a previous submission key");
assert.ok(client.includes("p_idempotency_key=submissionKeyFor()"), "Each request must carry a stable key");

assert.match(client, /function hasSubmissionKey\(\)[\s\S]*sessionStorage\.getItem\('hapn_inbox_submission'\)/, 'Reloaded retry keys must be detected before form edits');
assert.match(client, /form\.addEventListener\('input',[\s\S]*hasSubmissionKey\(\)/, 'Editing after reload must invalidate a stale retry key');
assert.match(client, /form\.addEventListener\('change',[\s\S]*hasSubmissionKey\(\)/, 'Changing a select after reload must invalidate a stale retry key');
