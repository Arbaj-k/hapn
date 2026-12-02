/* Isolate names when imported into the existing OneSignal root worker. */
(() => {
/* Hapn PWA service worker.
   Cache only public shell routes and static same-origin assets. Never cache authenticated
   or personalized pages, admin pages, Supabase responses, or private user data. */
const CACHE_NAME = 'hapn-shell-v5';
const CACHE_PREFIX = 'hapn-shell-';
const APP_SHELL = ['/', '/offline.html', '/assets/images/logo.svg', '/assets/images/pwa-icon.svg'];
const PUBLIC_NAVIGATION = new Set(['/', '/events/', '/about/', '/help/', '/terms/', '/fests/', '/clubs/']);
const PRIVATE_PATH = /^\/(?:admin|profile|my-registrations|attendance|login|signup|auth|verify|reset-password|chat|anonchat|inbox|campus-board|campus-connect|notifications)(?:\/|$)/i;
const PRIVATE_ASSET = /^\/(?:js\/(?:config|supabase|auth|student-auth|student-profile|admin[^/]*|accept-staff-invite|my-registrations)\.js|admin\/)/i;

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then((cache) => cache.addAll(APP_SHELL))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys
        .filter((key) => key.startsWith(CACHE_PREFIX) && key !== CACHE_NAME)
        .map((key) => caches.delete(key))))
      .then(() => self.clients.claim())
      .then(async () => {
        const clients = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
        clients.forEach((client) => client.postMessage({ type: 'HAPN_SW_ACTIVATED', version: CACHE_NAME }));
      })
  );
});

self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'HAPN_SKIP_WAITING') self.skipWaiting();
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET' || request.headers.has('authorization')) return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin || PRIVATE_PATH.test(url.pathname)) return;

  if (request.mode === 'navigate') {
    // Only fixed public pages may be cached. Event detail, account and all other
    // dynamic routes stay network-only and fall back to a generic offline page.
    event.respondWith((async () => {
      const pwaLaunch = url.pathname === '/' && url.searchParams.size === 1 && url.searchParams.get('source') === 'pwa';
      if (!PUBLIC_NAVIGATION.has(url.pathname) || (url.search && !pwaLaunch)) {
        try { return await fetch(request); }
        catch (_) { return (await caches.match('/offline.html')) || Response.error(); }
      }
      try {
        const response = await fetch(request);
        if (response && response.ok && response.type !== 'opaque' &&
            !/private|no-store/i.test(response.headers.get('Cache-Control') || '')) {
          const cache = await caches.open(CACHE_NAME);
          await cache.put(url.pathname, response.clone());
        }
        return response;
      } catch (_) {
        return (await caches.match(url.pathname)) ||
          (await caches.match('/offline.html')) || Response.error();
      }
    })());
    return;
  }

  if (!/\.(?:css|js|svg|png|webp|jpg|jpeg|woff2?)$/i.test(url.pathname) ||
      PRIVATE_ASSET.test(url.pathname)) return;

  event.respondWith((async () => {
    const cache = await caches.open(CACHE_NAME);
    const cached = await cache.match(request);
    const network = fetch(request).then(async (response) => {
      if (response && response.ok && response.type !== 'opaque' &&
          !/private|no-store/i.test(response.headers.get('Cache-Control') || '')) {
        await cache.put(request, response.clone());
      }
      return response;
    });
    if (cached) {
      event.waitUntil(network.catch(() => null));
      return cached;
    }
    try { return await network; }
    catch (_) { return Response.error(); }
  })());
});

})();
