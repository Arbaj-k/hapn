const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const crypto = require("node:crypto").webcrypto;

async function loadWorker(contentType, options = {}) {
  const workerPath = path.join(__dirname, "..", "cloudflare", "production-headers-worker.js");
  const source = fs.readFileSync(workerPath, "utf8");
  const calls = [];
  const fetch = async (input, init) => {
    const target = typeof input === "string" ? input : input.url;
    calls.push({ target, init });
    if (target.startsWith("https://xeablvxtlxdwuiiawsgq.supabase.co/")) {
      return new Response(JSON.stringify(options.events || []), {
        status: options.supabaseStatus || 200,
        headers: { "content-type": "application/json" }
      });
    }
    return new Response(contentType.toLowerCase().startsWith("text/html")
      ? '<!doctype html><script nonce="origin-stale-nonce">window.inlineAllowed = true;</script><script src="/app.js"></script>'
      : "origin-body", {
        status: 202,
        headers: {
          "content-type": contentType,
          "x-powered-by": "origin",
          "access-control-allow-origin": "*",
          "access-control-allow-credentials": "true",
          "access-control-allow-methods": "GET, POST, OPTIONS",
          "access-control-allow-headers": "authorization, content-type",
          "access-control-expose-headers": "content-range"
        }
      });
  };
  const sandbox = {
    module: { exports: {} },
    fetch,
    Headers,
    Response,
    Request,
    URL,
    Uint8Array,
    crypto,
    console
  };
  vm.runInNewContext(source.replace("export default", "module.exports ="), sandbox, {
    filename: workerPath
  });
  return { worker: sandbox.module.exports, calls };
}

async function main() {
  const workerResult = await loadWorker("text/plain");
  const worker = workerResult.worker;
  assert.equal(typeof worker.fetch, "function", "Worker must export fetch()");
  const response = await worker.fetch(new Request("https://hapn.info/"));
  assert.equal(response.status, 202, "Worker must preserve the origin status");
  assert.equal(await response.text(), "origin-body", "Worker must preserve the origin body");
  assert.equal(response.headers.get("content-type"), "text/plain", "Worker must preserve origin headers");
  assert.equal(response.headers.get("x-powered-by"), null, "Worker must remove X-Powered-By");
  for (const name of [
    "access-control-allow-origin", "access-control-allow-credentials",
    "access-control-allow-methods", "access-control-allow-headers",
    "access-control-expose-headers"
  ]) assert.equal(response.headers.get(name), null, "Worker must strip unnecessary cross-origin header " + name);
  assert.equal(response.headers.get("x-content-type-options"), "nosniff");
  assert.equal(response.headers.get("x-frame-options"), "DENY");
  assert.equal(response.headers.get("x-permitted-cross-domain-policies"), "none");
  assert.equal(response.headers.get("strict-transport-security"), "max-age=31536000");
  assert.equal(response.headers.get("referrer-policy"), "strict-origin-when-cross-origin");
  assert.equal(response.headers.get("permissions-policy"), "camera=(self), microphone=(), geolocation=()", "same-origin QR scanner camera must remain available");

  const csp = response.headers.get("content-security-policy") || "";
  for (const directive of [
    "default-src 'self'", "base-uri 'self'", "object-src 'none'", "frame-ancestors 'none'",
    "upgrade-insecure-requests", "https://cdn.jsdelivr.net", "https://cdn.onesignal.com",
    "https://static.cloudflareinsights.com", "https://www.gstatic.com",
    "https://firebaselogging.googleapis.com", "https://firebaseperfm.com",
    "https://xeablvxtlxdwuiiawsgq.supabase.co"
  ]) assert.ok(csp.includes(directive), "CSP must include " + directive);
  const plainScriptPolicy = (csp.match(/(?:^|;\s*)script-src\s+([^;]+)/i) || [])[1] || "";
  assert.ok(!plainScriptPolicy.includes("'unsafe-inline'"), "script-src must not allow unsafe-inline");

  const htmlWorker = await loadWorker("text/html; charset=utf-8");
  const htmlResponse = await htmlWorker.worker.fetch(new Request("https://hapn.info/"));
  const htmlCsp = htmlResponse.headers.get("content-security-policy") || "";
  const html = await htmlResponse.text();
  const nonce = htmlCsp.match(/'nonce-([^']+)'/);
  assert.ok(nonce, "HTML CSP must include a fresh nonce");
  assert.ok(html.includes('nonce="' + nonce[1] + '"'), "inline and external scripts must receive the CSP nonce");
  assert.ok(html.includes("<script nonce="), "script tags must be nonce-rewritten");
  assert.ok(!html.includes('nonce="origin-stale-nonce"'), "origin-provided nonce must be replaced");
  const scriptNonces = [...html.matchAll(/<script\b[^>]*\bnonce="([^"]+)"/gi)].map(match => match[1]);
  assert.equal(scriptNonces.length, 2, "every script tag must carry a nonce");
  assert.ok(scriptNonces.every(value => value === nonce[1]), "all script nonces must match the response CSP");
  const htmlScriptPolicy = (htmlCsp.match(/(?:^|;\s*)script-src\s+([^;]+)/i) || [])[1] || "";
  assert.ok(!htmlScriptPolicy.includes("'unsafe-inline'"), "HTML script-src must not allow unsafe-inline");

  const event = {
    id: "11111111-1111-4111-8111-111111111111",
    title: "Hapn Campus Fest",
    short_description: "A public campus festival",
    poster_url: "/uploads/fest-poster.jpg",
    date: "2026-12-15",
    time: "10:00",
    venue: "Main Campus",
    visibility_scope: "all",
    is_published: true
  };
  const preview = await loadWorker("text/html", { events: [event] });
  const previewResponse = await preview.worker.fetch(new Request(
    "https://hapn.info/event/?id=" + event.id,
    { headers: { "user-agent": "WhatsApp/2.24.1" } }
  ));
  const previewHtml = await previewResponse.text();
  assert.equal(previewResponse.status, 200);
  assert.match(previewHtml, /og:title" content="Hapn Campus Fest"/);
  assert.match(previewHtml, /og:description" content="A public campus festival"/);
  assert.match(previewHtml, /og:image" content="https:\/\/hapn\.info\/uploads\/fest-poster\.jpg"/);
  assert.match(previewHtml, /twitter:card" content="summary_large_image"/);
  assert.match(previewHtml, /canonical" href="https:\/\/hapn\.info\/event\/\?id=/);

  const cleanPath = "/event/hapn-campus-fest-11111111-1111-4111-8111-111111111111/";
  const cleanPreview = await loadWorker("text/html", { events: [event] });
  const cleanResponse = await cleanPreview.worker.fetch(new Request(
    "https://hapn.info" + cleanPath,
    { headers: { "user-agent": "WhatsApp/2.24.1" } }
  ));
  const cleanHtml = await cleanResponse.text();
  assert.equal(cleanResponse.status, 200, "clean event URLs must receive server-side social metadata");
  assert.match(cleanHtml, /og:image" content="https:\/\/hapn\.info\/uploads\/fest-poster\.jpg"/);
  assert.match(cleanHtml, /og:title" content="Hapn Campus Fest"/);
  assert.match(cleanHtml, /canonical" href="https:\/\/hapn\.info\/event\/hapn-campus-fest-11111111-1111-4111-8111-111111111111\//);
  const cleanApiCall = cleanPreview.calls.find(call => call.target.startsWith("https://xeablvxtlxdwuiiawsgq.supabase.co/"));
  assert.ok(cleanApiCall, "clean event URLs must fetch the event poster metadata");
  assert.equal(new URL(cleanApiCall.target).searchParams.get("id"), "eq." + event.id);
  assert.equal(previewResponse.headers.get("permissions-policy"), "camera=(self), microphone=(), geolocation=()");
  assert.equal(previewResponse.headers.get("cache-control"), "private, max-age=300", "crawler HTML must not enter a shared cache");
  assert.equal(previewResponse.headers.get("vary"), "User-Agent", "crawler and human responses must be cache-separated");
  assert.ok(previewResponse.headers.get("content-security-policy").includes("object-src 'none'"));
  const supabaseCall = preview.calls.find(call => call.target.startsWith("https://xeablvxtlxdwuiiawsgq.supabase.co/"));
  assert.ok(supabaseCall, "social event crawler should fetch public event metadata");
  const apiUrl = new URL(supabaseCall.target);
  assert.equal(apiUrl.searchParams.get("visibility_scope"), "eq.all", "college-scoped events must not be exposed to crawlers");
  assert.equal(apiUrl.searchParams.get("is_published"), "eq.true");
  assert.equal(supabaseCall.init.headers.apikey.startsWith("sb_publishable_"), true, "only a public publishable key is used");

  const human = await loadWorker("text/html", { events: [event] });
  const humanResponse = await human.worker.fetch(new Request(
    "https://hapn.info/event/?id=" + event.id,
    { headers: { "user-agent": "Mozilla/5.0 Chrome/158" } }
  ));
  const humanHtml = await humanResponse.text();
  assert.ok(!humanHtml.includes("origin-stale-nonce"), "origin nonce must be replaced for normal visitors too");
  assert.equal(human.calls.some(call => call.target.startsWith("https://xeablvxtlxdwuiiawsgq.supabase.co/")), false,
    "normal visitors must pass through without a metadata API request");

  const privateEvent = await loadWorker("text/html", { events: [] });
  const privateResponse = await privateEvent.worker.fetch(new Request(
    "https://hapn.info/event/?id=" + event.id,
    { headers: { "user-agent": "facebookexternalhit/1.1" } }
  ));
  assert.equal(privateResponse.status, 202, "private/unavailable events must fall back to the secured origin page");
  assert.ok(privateResponse.headers.get("content-security-policy"), "fallback origin must retain security headers");

  const head = await loadWorker("text/html", { events: [event] });
  const headResponse = await head.worker.fetch(new Request(
    "https://hapn.info/event/?id=" + event.id,
    { method: "HEAD", headers: { "user-agent": "Twitterbot" } }
  ));
  assert.equal(headResponse.status, 200);
  assert.equal(await headResponse.text(), "", "HEAD previews must not include a response body");

  const deploymentWorkflow = fs.readFileSync(
    path.join(__dirname, "..", ".github", "workflows", "deploy-security-worker.yml"),
    "utf8"
  );
  assert.match(deploymentWorkflow, /confirm_production_deploy == 'yes'/,
    "Cloudflare production deployment must retain its explicit manual approval gate");
  const workerDeployIndex = deploymentWorkflow.indexOf("name: Deploy Worker to Cloudflare");
  const previewVerifyIndex = deploymentWorkflow.indexOf("name: Verify live social preview for a published public event");
  assert.ok(workerDeployIndex >= 0 && previewVerifyIndex > workerDeployIndex,
    "live social preview verification must run only after the Worker deploy step");
  for (const required of [
    'WhatsApp/2.24.1', "og:title", "og:url", "og:image", "twitter:card",
    "cache-control:.*private", "vary:.*user-agent", "permissions-policy:.*camera="
  ]) assert.ok(deploymentWorkflow.includes(required),
    "deployment workflow must verify live preview requirement: " + required);
  assert.ok(deploymentWorkflow.includes("visibility_scope=eq.all"),
    "live preview verification must select only public events");
  assert.ok(deploymentWorkflow.includes("poster_url=not.is.null"),
    "live preview verification must select an event with a poster");

  console.log("Cloudflare Worker security and public event-preview smoke tests passed.");
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
