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

## Implemented remediation

- Cloudflare Worker strips upstream `Access-Control-Allow-Origin`, credentials, methods, allowed headers, and exposed headers from Hapn responses. Hapn's browser application is same-origin; its application API calls use the Supabase origin.
- Supabase JS v2 CDN usage was found across 44 script tags. The build now pins these to the repository-vendored `assets/vendor/supabase-js-2.118.0.min.js` asset and calculates SHA-384 SRI from the exact committed bytes. It rewrites the tags to same-origin with `integrity` and `crossorigin=anonymous`.
- The Supabase UMD distribution's CDN response itself says not to use SRI on the dynamically generated CDN file. Self-hosting the immutable versioned asset avoids that limitation.
- Existing Cloudflare Insights beacon already has an SRI attribute. Google Tag Manager is dynamic and is not pinned with a brittle SRI hash.
- The Cloudflare Worker CSP is the authoritative deployed policy for GitHub Pages. The Netlify config is not the live hosting control.
- HSTS, MIME-sniffing, frame, referrer and permissions policies are active at the edge.

## Verification

- `scripts/vendor-browser-dependencies.js` rewrites 44 SDK tags during the Pages build, after sitemap/event page generation.
- Free GitHub Actions Pages build and WEB-01 tests passed: run `47813031843` (build and deploy jobs successful). The Cloudflare Worker smoke workflow also passed: run `47813031931`.
- The build generated SHA-384 SRI `sha384-UagCvVPT5XXA0Hx+nJYUAGBFseHT9zBgpJMSebsAxl9lciTwbT+39j5VfRjdP5Tp` from the committed local SDK bytes.
- Live checks after deployment covered `/`, `/submit-event/`, `/profile/`, `/chat/`, `/connect/board/`, `/send-message/`, `/admin/login.html`, a 404 route, `www.hapn.info`, and the vendored SDK asset. All sampled Hapn-host responses had CSP, HSTS and `nosniff`; wildcard CORS headers were absent. The SDK asset returned HTTP 200 as JavaScript, and live HTML used the local SDK with the same SRI hash.
- Cloudflare Worker `college-event-site` was updated on 2026-12-07 (latest Worker upload at 11:50:53Z). Live responses no longer expose the sampled wildcard CORS header and now include `X-Permitted-Cross-Domain-Policies: none`. Fastly debug headers from the report were not present in current sampled responses.

## Residual compatibility decisions

- `script-src` has a per-response nonce and does not allow `unsafe-inline`. However, `style-src` still permits `unsafe-inline`, and `img-src` still permits `https:` because legacy inline styling and externally hosted event posters/profile imagery have not been fully inventoried/refactored. Therefore ZAP-01 is **partially remediated**, not fully eliminated.
- The PDF handoff does not list the exact ZAP-02 URLs. Wildcard CORS was removed from Hapn-host responses; public Supabase API CORS must be assessed separately because the browser app calls Supabase directly. Do not remove those API headers without endpoint-specific evidence.
- Google Tag Manager is dynamic and was not pinned with a brittle SRI hash. Cloudflare Insights already has SRI.
- No HSTS `includeSubDomains` or preload: complete subdomain readiness was not established.
- No COEP/COOP/CORP isolation headers: compatibility with Google/Firebase/OneSignal and embedded third-party resources has not been established. The lower-priority `X-Permitted-Cross-Domain-Policies: none` header was added to the Worker and confirmed on live responses.
- No blanket restriction on external images or connections was introduced.

## Status

CORS stripping, pinned SDK SRI, and live security-header coverage are deployed and verified. WEB-01's CSP finding remains partially open until inline style usage and image-host requirements are inventoried and narrowed without breaking the site. A fresh passive ZAP baseline using the retained HTML/JSON scanner setup is still required for full finding-by-finding closure.
