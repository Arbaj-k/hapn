# WEB-01 — Security headers and external URL hardening

Date: 2026-12-07

## Production baseline observed (read-only)

The public site was fetched over HTTPS. The root page and `/send-message/` returned:
- `Strict-Transport-Security: max-age=31536000`
- `X-Content-Type-Options: nosniff`
- `X-Frame-Options: DENY`
- `Referrer-Policy: strict-origin-when-cross-origin`
- A Cloudflare Worker-generated CSP with a per-response script nonce, restrictive `default-src`, `object-src 'none'`, `base-uri 'self'`, `frame-ancestors 'none'`, and no `unsafe-inline` in `script-src`.

The sampled HTML responses also returned `Access-Control-Allow-Origin: *`. These are public static HTML pages, not authenticated API payloads. The wildcard was not treated as proof of private-data exposure.

## Branch remediation

- Cloudflare Worker strips upstream `Access-Control-Allow-Origin`, credentials, methods, allowed headers, and exposed headers from Hapn responses. Hapn's browser application is same-origin; its application API calls use the Supabase origin.
- Supabase JS v2 CDN usage was found across 44 script tags. The build now pins these to the repository-vendored `assets/vendor/supabase-js-2.118.0.min.js` asset and calculates SHA-384 SRI from the exact committed bytes. It rewrites the tags to same-origin with `integrity` and `crossorigin=anonymous`.
- The Supabase UMD distribution's CDN response itself says not to use SRI on the dynamically generated CDN file. Self-hosting the immutable versioned asset avoids that limitation.
- Existing Cloudflare Insights beacon already has an SRI attribute. Google Tag Manager is dynamic and is not pinned with a brittle SRI hash.
- The Cloudflare Worker CSP is the authoritative deployed policy for GitHub Pages. The Netlify config is not used as the live Pages hosting control and was left unchanged.
- Existing HSTS, MIME-sniffing, frame, referrer and permissions policy controls are preserved.

## Verification

- `scripts/vendor-browser-dependencies.js` rewrites the SDK tags during the Pages build, after sitemap/event page generation.
- `tests/web01-security-headers.test.cjs` verifies Worker policy, absence of cross-origin response headers, and SRI on every rewritten SDK script tag.
- `tests/cloudflare-worker-smoke.cjs` exercises the Worker and verifies that upstream wildcard CORS headers are removed.
- GitHub Actions runs the above on the free hosted runner.

## Deliberately not changed

- No `includeSubDomains` or HSTS preload: subdomain coverage was not comprehensively established.
- No COEP/COOP/CORP isolation headers: compatibility with Google/Firebase/OneSignal and embedded third-party resources has not been established.
- No blanket restrictions on external images or connections.
- No production deployment, merge, or Cloudflare setting change. The Cloudflare Worker deploy workflow retains its explicit manual production approval input.
- A post-deploy live scan is required to confirm the new CORS-stripping Worker is active and that no cross-origin integration depends on wildcard CORS.

## Status

Code and free CI remediation are prepared on `security/web01-csp-headers-hardening`. Production rollout and post-deploy verification remain gated on explicit approval.
