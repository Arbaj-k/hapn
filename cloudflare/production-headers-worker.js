/**
 * Hapn production security headers for Cloudflare.
 * Deploy this Worker and attach routes hapn.info/* and www.hapn.info/*.
 * GitHub Pages does not read a Netlify-style _headers file.
 */
const SCRIPT_SOURCES = [
  "'self'",
  "https://cdn.jsdelivr.net",
  "https://www.googletagmanager.com",
  "https://www.google-analytics.com",
  "https://static.cloudflareinsights.com",
  "https://cdn.onesignal.com",
  "https://api.onesignal.com",
  "https://onesignal.com",
  "https://www.gstatic.com",
  "https://challenges.cloudflare.com"

];

// Event link previews are served only to social crawlers and only for public events.
// The key is a Supabase publishable (anon) key, not a service-role secret.
const SUPABASE_URL = "https://xeablvxtlxdwuiiawsgq.supabase.co";
const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_tZ8LD25PjM-U-CB0tp3fYA_TtoAFKRD";
const EVENT_CRAWLER = /WhatsApp|facebookexternalhit|Facebot|Twitterbot|LinkedInBot|TelegramBot|Discordbot|Slackbot|Pinterest/i;

function escapeHtml(value = "") {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function absoluteImageUrl(value = "") {
  if (!value) return "";
  try {
    const image = new URL(value, "https://hapn.info/");
    return image.protocol === "https:" || image.protocol === "http:" ? image.href : "";
  } catch {
    return "";
  }
}

async function createEventPreview(request) {
  if (request.method !== "GET" && request.method !== "HEAD") return null;

  const url = new URL(request.url);
  const userAgent = request.headers.get("user-agent") || "";
  if (!EVENT_CRAWLER.test(userAgent)) return null;
  // Support both legacy query URLs and current SEO-friendly /event/<slug>-<uuid>/ links.
  const pathIdMatch = url.pathname.match(/^\/event\/(?:[^/]+-)?([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/?$/i);
  const queryId = url.pathname === "/event" || url.pathname === "/event/"
    ? url.searchParams.get("id")
    : "";
  const eventId = pathIdMatch ? pathIdMatch[1] : queryId;
  if (!eventId) return null;

  try {
    const apiUrl = new URL(SUPABASE_URL + "/rest/v1/events");
    apiUrl.searchParams.set("id", "eq." + eventId);
    apiUrl.searchParams.set("is_published", "eq.true");
    // College-scoped events must never be exposed through public social previews.
    apiUrl.searchParams.set("visibility_scope", "eq.all");
    apiUrl.searchParams.set("select", "id,title,poster_url,date,time,venue,short_description,visibility_scope");
    apiUrl.searchParams.set("limit", "1");

    const response = await fetch(apiUrl.toString(), {
      headers: {
        apikey: SUPABASE_PUBLISHABLE_KEY,
        Authorization: "Bearer " + SUPABASE_PUBLISHABLE_KEY,
        Accept: "application/json"
      }
    });
    if (!response.ok) return null;

    const events = await response.json();
    const event = events && events[0];
    if (!event || event.visibility_scope !== "all" || event.is_published === false) return null;

    const title = event.title || "College Event";
    const details = [event.date, event.time, event.venue].filter(Boolean).join(" · ");
    const description = event.short_description || [title, details].filter(Boolean).join(" — ");
    const image = absoluteImageUrl(event.poster_url);
    const canonicalUrl = pathIdMatch ? url.origin + url.pathname : "https://hapn.info/event/?id=" + encodeURIComponent(event.id);
    const imageTags = image ? `
  <meta property="og:image" content="${escapeHtml(image)}">
  <meta property="og:image:secure_url" content="${escapeHtml(image)}">
  <meta property="og:image:alt" content="${escapeHtml(title)} poster">
  <meta name="twitter:image" content="${escapeHtml(image)}">` : "";

    const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${escapeHtml(title)} | Hapn.info</title>
  <meta name="description" content="${escapeHtml(description)}">
  <link rel="canonical" href="${escapeHtml(canonicalUrl)}">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="Hapn.info">
  <meta property="og:title" content="${escapeHtml(title)}">
  <meta property="og:description" content="${escapeHtml(description)}">
  <meta property="og:url" content="${escapeHtml(canonicalUrl)}">${imageTags}
  <meta name="twitter:card" content="${image ? "summary_large_image" : "summary"}">
  <meta name="twitter:title" content="${escapeHtml(title)}">
  <meta name="twitter:description" content="${escapeHtml(description)}">
  <meta http-equiv="refresh" content="0;url=${escapeHtml(canonicalUrl)}">
</head>
<body><p>Opening <a href="${escapeHtml(canonicalUrl)}">${escapeHtml(title)}</a>…</p></body>
</html>`;

    const headers = new Headers({
      "content-type": "text/html; charset=UTF-8",
      "cache-control": "private, max-age=300",
      "vary": "User-Agent",
      "x-content-type-options": "nosniff",
      "x-frame-options": "DENY",
      "x-permitted-cross-domain-policies": "none",
      "strict-transport-security": "max-age=31536000",
      "referrer-policy": "strict-origin-when-cross-origin",
      "permissions-policy": "camera=(self), microphone=(), geolocation=()",
      "content-security-policy": buildCsp("static-response-no-inline")
    });
    return new Response(request.method === "HEAD" ? null : html, { status: 200, headers });
  } catch (error) {
    console.error("Event preview error:", error);
    return null;
  }
}

function createNonce() {
  const bytes = new Uint8Array(18);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, value => value.toString(16).padStart(2, "0")).join("");
}

function buildCsp(nonce) {
  return [
    "default-src 'self'",
    "worker-src 'self' blob:",
    "base-uri 'self'",
    "object-src 'none'",
    "frame-ancestors 'none'",
    "form-action 'self' https:",
    "upgrade-insecure-requests",
    "script-src " + SCRIPT_SOURCES.join(" ") + " 'nonce-" + nonce + "'",
    "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com",
    "font-src 'self' data: https://fonts.gstatic.com",
    "img-src 'self' data: blob: https:",
    "connect-src 'self' https://challenges.cloudflare.com https://xeablvxtlxdwuiiawsgq.supabase.co wss://xeablvxtlxdwuiiawsgq.supabase.co https://www.google-analytics.com https://analytics.google.com https://region1.google-analytics.com https://firebaselogging.googleapis.com https://firebaseperfm.com https://firebaseinstallations.googleapis.com https://firebaseremoteconfig.googleapis.com https://fcmregistrations.googleapis.com https://fcm.googleapis.com https://onesignal.com https://*.onesignal.com https://*.onesignal.net https://*.os.tc",
    "frame-src https://accounts.google.com https://challenges.cloudflare.com"
  ].join("; ");
}

export default {
  async fetch(request) {
    const upstream = await fetch(request);
    const eventPreview = await createEventPreview(request);
    if (eventPreview) return eventPreview;

    const headers = new Headers(upstream.headers);
    // Hapn's browser app is same-origin and its APIs are hosted on Supabase.
    // Do not publish wildcard CORS on HTML or other origin responses; the
    // site has no cross-origin public API that needs this permission.
    headers.delete("Access-Control-Allow-Origin");
    headers.delete("Access-Control-Allow-Credentials");
    headers.delete("Access-Control-Allow-Methods");
    headers.delete("Access-Control-Allow-Headers");
    headers.delete("Access-Control-Expose-Headers");
    headers.set("X-Content-Type-Options", "nosniff");
    headers.set("X-Frame-Options", "DENY");
    headers.set("X-Permitted-Cross-Domain-Policies", "none");
    headers.set("Strict-Transport-Security", "max-age=31536000");
    headers.set("Referrer-Policy", "strict-origin-when-cross-origin");
    headers.set("Permissions-Policy", "camera=(self), microphone=(), geolocation=()");
    headers.delete("X-Powered-By");

    const contentType = headers.get("content-type") || "";
    if (contentType.toLowerCase().includes("text/html") && upstream.body) {
      const nonce = createNonce();
      headers.set("Content-Security-Policy", buildCsp(nonce));
      headers.delete("content-length");
      headers.delete("content-encoding");
      headers.delete("content-md5");
      headers.delete("etag");
      const html = await upstream.text();
      const securedHtml = html.replace(/<script\b([^>]*)>/gi, (_tag, attributes) => {
        // Replace origin-provided nonces so every script matches this response's CSP.
        const cleanAttributes = attributes.replace(/\snonce\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/i, "");
        return "<script nonce=\"" + nonce + "\"" + cleanAttributes + ">";
      });
      return new Response(securedHtml, {
        status: upstream.status,
        statusText: upstream.statusText,
        headers
      });
    }

    headers.set("Content-Security-Policy", buildCsp("static-response-no-inline"));
    return new Response(upstream.body, {
      status: upstream.status,
      statusText: upstream.statusText,
      headers
    });
  }
};
