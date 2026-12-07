const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const { listHtml } = require("../scripts/vendor-browser-dependencies");

const root = path.resolve(__dirname, "..");
const worker = fs.readFileSync(path.join(root, "cloudflare/production-headers-worker.js"), "utf8");
const assetPath = path.join(root, "assets/vendor/supabase-js-2.118.0.min.js");
const asset = fs.readFileSync(assetPath);
const expectedIntegrity = "sha384-" + crypto.createHash("sha384").update(asset).digest("base64");

assert.match(worker, /headers\.delete\(["']Access-Control-Allow-Origin["']\)/i,
  "Cloudflare Worker must remove wildcard CORS from same-origin site responses");
for (const header of [
  "Access-Control-Allow-Credentials", "Access-Control-Allow-Methods",
  "Access-Control-Allow-Headers", "Access-Control-Expose-Headers"
]) assert.ok(worker.includes('headers.delete("' + header + '")'), "Worker must strip " + header);
assert.match(worker, /"object-src 'none'"/);
assert.match(worker, /"base-uri 'self'"/);
assert.match(worker, /"frame-ancestors 'none'"/);
assert.match(worker, /"strict-transport-security": "max-age=31536000"/);
assert.match(worker, /"x-content-type-options": "nosniff"/);
assert.match(worker, /"x-permitted-cross-domain-policies": "none"/);

const htmlFiles = listHtml(root);
let sdkTags = 0;
for (const file of htmlFiles) {
  const html = fs.readFileSync(file, "utf8");
  assert.ok(
    !html.includes('src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@') &&
    !html.includes("src='https://cdn.jsdelivr.net/npm/@supabase/supabase-js@"),
    "Supabase JS script tags must be self-hosted after build: " + path.relative(root, file)
  );
  for (const tag of html.match(/<script\b[^>]*>/gi) || []) {
    if (!tag.includes("/assets/vendor/supabase-js-2.118.0.min.js")) continue;
    sdkTags++;
    assert.ok(tag.includes('integrity="' + expectedIntegrity + '"'), "SDK SRI hash mismatch in " + path.relative(root, file));
    assert.ok(tag.includes('crossorigin="anonymous"'), "SDK must use anonymous CORS mode for SRI");
  }
}
assert.ok(sdkTags > 0, "at least one Supabase SDK script must be rewritten with SRI");
console.log("WEB-01 CSP, CORS, HSTS, MIME and self-hosted SDK SRI checks passed (" + sdkTags + " SDK tags).");
