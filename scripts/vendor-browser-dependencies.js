const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");

const ROOT = path.resolve(__dirname, "..");
const ASSET = path.join(ROOT, "assets/vendor/supabase-js-2.118.0.min.js");
const REMOTE_PREFIX = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@";
const LOCAL_SRC = "/assets/vendor/supabase-js-2.118.0.min.js";

function listHtml(dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name.startsWith(".") || ["node_modules", "_site", "tests", "docs", "supabase", "cloudflare"].includes(entry.name)) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) listHtml(full, out);
    else if (entry.isFile() && entry.name.toLowerCase().endsWith(".html")) out.push(full);
  }
  return out;
}

function vendorSupabaseScripts(root = ROOT) {
  const assetPath = path.join(root, "assets/vendor/supabase-js-2.118.0.min.js");
  if (!fs.existsSync(assetPath)) throw new Error("Pinned local Supabase SDK asset is missing");
  const asset = fs.readFileSync(assetPath);
  const integrity = "sha384-" + crypto.createHash("sha384").update(asset).digest("base64");
  const files = listHtml(root);
  let replaced = 0;

  for (const file of files) {
    let html = fs.readFileSync(file, "utf8");
    const updated = html.replace(/<script\b[^>]*>/gi, tag => {
      const srcMatch = tag.match(/\bsrc\s*=\s*(["'])(https:\/\/cdn\.jsdelivr\.net\/npm\/@supabase\/supabase-js@[^"']*)\1/i);
      if (!srcMatch) return tag;
      const url = srcMatch[2];
      const version = url.slice(REMOTE_PREFIX.length).split(/[/?#]/, 1)[0];
      if (version !== "2" && !/^2\\.\\d+\\.\\d+$/.test(version)) {
        throw new Error("Unsupported Supabase JS major/version in " + file + ": " + url);
      }
      let next = tag.replace(srcMatch[0], 'src="' + LOCAL_SRC + '"');
      next = next.replace(/\s+integrity\s*=\s*(["'])[^"']*\1/i, "");
      next = next.replace(/\s+crossorigin\s*=\s*(["'])[^"']*\1/i, "");
      next = next.replace(/>$/, ' integrity="' + integrity + '" crossorigin="anonymous">');
      replaced++;
      return next;
    });
    if (updated !== html) fs.writeFileSync(file, updated);
  }
  console.log("[vendor-browser-dependencies] Rewrote " + replaced + " Supabase SDK script tags; " + integrity);
  return { replaced, integrity, files: files.length };
}

if (require.main === module) vendorSupabaseScripts();
module.exports = { vendorSupabaseScripts, listHtml };
