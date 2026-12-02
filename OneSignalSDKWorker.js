/* OneSignal Web Push service worker for Hapn.info. Keep this file at the site root. */
importScripts('https://cdn.onesignal.com/sdks/web/v16/OneSignalSDK.sw.js');

/* Share the root scope with PWA offline support; do not register a competing worker. */
importScripts('/sw.js');
