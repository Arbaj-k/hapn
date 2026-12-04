/* Shared helpers – loaded on every page (public and admin). */
(function () {
  'use strict';

  // Keep public page URLs extensionless, including old bookmarks and generated event links.
  (function normalizePublicUrl() {
    const routes = {
      '/index.html': '/',
      '/events.html': '/events/',
      '/about.html': '/about/',
      '/help.html': '/help/',
      '/terms.html': '/terms/',
      '/submit-event.html': '/submit-event/',
      '/fests.html': '/fests/',
      '/event.html': '/event/',
      '/fest.html': '/fest/'
    };
    const path = location.pathname;
    const eventFile = path.match(/^\/event-([0-9a-f-]{36})\.html$/i);
    let cleanPath = routes[path];
    let query = location.search;
    if (eventFile) {
      cleanPath = '/event/';
      const params = new URLSearchParams(query);
      params.set('id', eventFile[1]);
      query = params.toString() ? '?' + params.toString() : '';
    }
    if (cleanPath && cleanPath !== path) {
      history.replaceState(null, document.title, cleanPath + query + location.hash);
    }

    // Rewrite legacy public links before users click them; leave admin tools/assets untouched.
    const cleanHref = (anchor) => {
      if (!anchor || !anchor.getAttribute) return;
      const raw = anchor.getAttribute('href');
      if (!raw || raw.startsWith('#') || /^(mailto:|tel:|javascript:)/i.test(raw)) return;
      let url;
      try { url = new URL(raw, location.href); } catch (_) { return; }
      if (url.origin !== location.origin) return;
      const p = url.pathname;
      if (routes[p]) {
        url.pathname = routes[p];
      } else {
        const match = p.match(/^\/event-([0-9a-f-]{36})\.html$/i);
        if (match) {
          url.pathname = '/event/';
          const params = url.searchParams;
          params.set('id', match[1]);
          url.search = params.toString();
        }
      }
      if (url.pathname !== p) anchor.setAttribute('href', url.pathname + url.search + url.hash);
    };
    document.querySelectorAll('a[href]').forEach(cleanHref);
    const observer = new MutationObserver((records) => records.forEach((record) =>
      record.addedNodes.forEach((node) => {
        if (node.nodeType !== 1) return;
        if (node.matches && node.matches('a[href]')) cleanHref(node);
        if (node.querySelectorAll) node.querySelectorAll('a[href]').forEach(cleanHref);
      })
    ));
    if (document.documentElement) observer.observe(document.documentElement, { childList: true, subtree: true });
  })();

  const CE = (window.CE = window.CE || {});
  const ROOT = document.body.getAttribute('data-root') || '';   // "" on public pages, "../" in /admin
  /* Firebase Performance Monitoring is deferred until load so it does not distort page-load metrics.
     Supabase remains the data/auth layer, OneSignal remains push, and existing Google Analytics is unchanged. */
  (function initHapnFirebasePerformance() {
    if (window.__hapnFirebasePerformanceRequested) return;
    window.__hapnFirebasePerformanceRequested = true;
    const firebaseConfig = {
      apiKey: "AIzaSyCNb0PlfSKGmVFI8ddEPZ2zTMtOgo68V_E",
      authDomain: "hapn-36557.firebaseapp.com",
      projectId: "hapn-36557",
      storageBucket: "hapn-36557.firebasestorage.app",
      messagingSenderId: "361525231901",
      appId: "1:361525231901:web:1a035182e1d2e0c6c721f4",
      measurementId: "G-MVF5183FQP"
    };
    function startPerformanceMonitoring() {
      if (window.HapnFirebasePerformance || !document.head) return;
      const sdk = document.createElement("script");
      sdk.src = "https://www.gstatic.com/firebasejs/13.4.0/firebase-performance-standalone.js";
      sdk.async = true;
      sdk.onload = function () {
        try {
          if (!window.firebase || typeof window.firebase.initializeApp !== "function") throw new Error("Firebase Performance SDK did not initialize");
          const firebaseApp = window.firebase.apps && window.firebase.apps.length
            ? window.firebase.app()
            : window.firebase.initializeApp(firebaseConfig);
          window.HapnFirebasePerformance = firebaseApp.performance();
          // Remote Config uses the same Firebase app; defaults keep the site working
          // if the network or Firebase service is unavailable.
          function startRemoteConfig() {
            if (window.HapnRemoteConfig || !window.firebase.remoteConfig) return;
            try {
              const remoteConfig = window.firebase.remoteConfig(firebaseApp);
              remoteConfig.settings = {
                minimumFetchIntervalMillis: 60 * 60 * 1000,
                fetchTimeoutMillis: 10000
              };
              remoteConfig.defaultConfig = {
                maintenance_mode: false,
                announcement_banner_enabled: false,
                announcement_banner_text: "",
                feature_hapnx_enabled: true,
                feature_anonchat_enabled: true
              };
              window.HapnRemoteConfig = remoteConfig;
              window.HapnRemoteConfigReady = remoteConfig.fetchAndActivate()
                .catch(function (remoteConfigError) {
                  console.warn("Hapn Firebase Remote Config fetch failed; using defaults or cached values.",
                    remoteConfigError && remoteConfigError.message ? remoteConfigError.message : "unknown");
                  return false;
                });
              window.HapnConfig = {
                getBoolean: function (key) {
                  return remoteConfig.getBoolean(String(key));
                },
                getString: function (key) {
                  return remoteConfig.getString(String(key));
                },
                getNumber: function (key) {
                  return remoteConfig.getNumber(String(key));
                },
                ready: window.HapnRemoteConfigReady
              };
            } catch (remoteConfigError) {
              console.warn("Hapn Firebase Remote Config initialization failed.",
                remoteConfigError && remoteConfigError.message ? remoteConfigError.message : "unknown");
            }
          }
          const remoteSdk = document.createElement("script");
          remoteSdk.src = "https://www.gstatic.com/firebasejs/13.4.0/firebase-remote-config-compat.js";
          remoteSdk.async = true;
          remoteSdk.onload = startRemoteConfig;
          remoteSdk.onerror = function () {
            console.warn("Hapn Firebase Remote Config SDK could not be loaded; site defaults remain active.");
          };
          document.head.appendChild(remoteSdk);
        } catch (error) {
          console.warn("Hapn Firebase Performance initialization failed.", error && error.message ? error.message : "unknown");
        }
      };
      sdk.onerror = function () { console.warn("Hapn Firebase Performance SDK could not be loaded."); };
      document.head.appendChild(sdk);
    }
    if (document.readyState === "complete") window.setTimeout(startPerformanceMonitoring, 0);
    else window.addEventListener("load", startPerformanceMonitoring, { once: true });
  })();

  CE.ROOT = ROOT;
  // Load the student account dropdown on public pages without changing the
  // existing navigation or admin portal.
  if (!location.pathname.startsWith('/admin/')) {
    const studentHeaderScript = document.createElement('script');
    studentHeaderScript.src = ROOT + 'js/student-header.js?v=20261201profilescompat1';
    studentHeaderScript.defer = true;
    document.head.appendChild(studentHeaderScript);

    // Register the PWA and expose install/update controls on every public route.
    const pwaScript = document.createElement('script');
    pwaScript.src = '/js/pwa.js?v=20261130phase9';
    pwaScript.async = false;
    document.head.appendChild(pwaScript);
  }
  CE.BUCKET = 'event-posters';
  CE.CATEGORIES = ['Technical', 'Workshop', 'Hackathon', 'Cultural', 'Sports', 'Career', 'Internship', 'Other'];
  CE.PLACEHOLDER = ROOT + 'assets/images/placeholder-poster.svg';

  /* Escape text before inserting it into HTML (protects against XSS). */
  CE.esc = function (value) {
    const map = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
    return String(value == null ? '' : value).replace(/[&<>"']/g, function (c) { return map[c]; });
  };

  /* Returns a safe external HTTPS URL, rejecting credentials and non-HTTPS schemes. */
  CE.httpsUrl = function (value) {
    try {
      const u = new URL(String(value || '').trim());
      if (u.protocol !== 'https:' || !u.hostname || u.username || u.password) return null;
      return u.href;
    } catch (e) { return null; }
  };

  /* Poster address: https URL (Supabase Storage) or a local path such as assets/images/x.svg. */
  CE.posterSrc = function (url) {
    if (!url) return CE.PLACEHOLDER;
    if (/^https:\/\//i.test(url)) return url;
    if (/^[\w\-./]+$/.test(url) && url.indexOf('..') === -1 && url.charAt(0) !== '/') return ROOT + url;
    return CE.PLACEHOLDER;
  };

  /* ---------- dates and times ---------- */
  CE.todayStr = function () {
    const d = new Date();
    return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
  };

  CE.formatDate = function (str) {            // "2026-09-28" -> "28 September 2026"
    if (!str) return '';
    const p = str.split('-').map(Number);
    return new Date(p[0], p[1] - 1, p[2]).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' });
  };

  CE.formatTime = function (str) {            // "14:00:00" -> "2:00 PM"
    if (!str) return '';
    const p = str.split(':').map(Number);
    return new Date(2000, 0, 1, p[0], p[1] || 0).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });
  };

  CE.daysUntil = function (str) {
    const p = str.split('-').map(Number);
    const t = new Date();
    const a = new Date(p[0], p[1] - 1, p[2]);
    const b = new Date(t.getFullYear(), t.getMonth(), t.getDate());
    return Math.round((a - b) / 86400000);
  };

  CE.nowLocalParts = function () {
    const d = new Date();
    return { date: CE.todayStr(), time: String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0') };
  };

  CE.eventStatus = function (ev) {
    const now = CE.nowLocalParts();
    const endDate = ev.end_date || ev.date;
    const endTime = ev.end_time || null;
    if (endDate < now.date || (endDate === now.date && endTime && endTime <= now.time)) return 'ended';
    return 'upcoming';
  };

  CE.registrationOpen = function (ev) {
    const now = CE.nowLocalParts();
    const beforeEnd = CE.eventStatus(ev) === 'upcoming';
    const beforeDeadline = !ev.registration_deadline || ev.registration_deadline >= now.date;
    return beforeEnd && beforeDeadline;
  };

  /* ---------- small UI helpers ---------- */
  CE.toast = function (message, type) {
    let box = document.getElementById('toast-box');
    if (!box) {
      box = document.createElement('div');
      box.id = 'toast-box';
      box.setAttribute('aria-live', 'polite');
      document.body.appendChild(box);
    }
    const t = document.createElement('div');
    t.className = 'toast toast-' + (type || 'success');
    t.textContent = message;
    box.appendChild(t);
    setTimeout(function () {
      t.style.transition = 'opacity .25s ease, transform .25s ease';
      t.style.opacity = '0';
      t.style.transform = 'translateY(8px) scale(.98)';
      setTimeout(function () { t.remove(); }, 250);
    }, 4200);
  };

  CE.showNotice = function (el, message, kind) {
    if (!el) return;
    el.className = 'notice notice-' + (kind || 'error');
    el.textContent = message;
    el.hidden = false;
  };

  /* Accessible mobile menu: keyboard escape, outside click and clear labels. */
  const toggle = document.querySelector('.nav-toggle');
  const nav = document.getElementById('site-nav');
  if (toggle && nav) {
    function setMenuOpen(open, returnFocus) {
      nav.classList.toggle('open', open);
      toggle.setAttribute('aria-expanded', String(open));
      toggle.setAttribute('aria-label', open ? 'Close menu' : 'Open menu');
      toggle.textContent = open ? '✕' : '☰';
      if (!open && returnFocus) toggle.focus();
    }

    toggle.setAttribute('aria-label', 'Open menu');
    toggle.addEventListener('click', function () {
      setMenuOpen(toggle.getAttribute('aria-expanded') !== 'true', false);
    });

    nav.addEventListener('click', function (event) {
      if (event.target.closest('a') && window.matchMedia('(max-width: 767px)').matches) {
        setMenuOpen(false, false);
      }
    });

    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape' && toggle.getAttribute('aria-expanded') === 'true') {
        setMenuOpen(false, true);
      }
    });

    document.addEventListener('click', function (event) {
      if (toggle.getAttribute('aria-expanded') === 'true' &&
          !nav.contains(event.target) && !toggle.contains(event.target)) {
        setMenuOpen(false, false);
      }
    });

    window.addEventListener('resize', function () {
      if (window.matchMedia('(min-width: 768px)').matches) setMenuOpen(false, false);
    });
  }

  /* Share event details and attach the actual poster file when sharing an event. */
  document.addEventListener('click', async function (event) {
    const button = event.target.closest('.share-button');
    if (!button) return;
    event.preventDefault();

    const url = new URL(button.getAttribute('data-share-url') || location.href, location.href).href;
    const title = button.getAttribute('data-share-title') || document.title;
    const imageValue = button.getAttribute('data-share-image') || '';
    const imageUrl = imageValue ? new URL(imageValue, location.href).href : '';
    const description = button.getAttribute('data-share-text') || 'Check this out on Hapn:';
    const text = description + '\n\n' + url;

    // Event poster shares must contain the image file. Never silently downgrade
    // an event-poster share to a link-only share.
    if (imageUrl) {
      if (!navigator.share || !navigator.canShare || !window.File) {
        CE.toast('This browser cannot share poster images. Try Chrome on Android or download the poster.', 'error');
        return;
      }
      try {
        const response = await fetch(imageUrl, { mode: 'cors', credentials: 'omit' });
        if (!response.ok) throw new Error('Poster download failed: ' + response.status);
        const blob = await response.blob();
        if (!blob.type || !blob.type.startsWith('image/')) throw new Error('Poster is not a supported image');
        const extension = blob.type.indexOf('png') !== -1 ? 'png' :
          blob.type.indexOf('webp') !== -1 ? 'webp' :
          blob.type.indexOf('gif') !== -1 ? 'gif' : 'jpg';
        const file = new File([blob], 'hapn-event-poster.' + extension, { type: blob.type });
        const shareData = { files: [file], title: title, text: text, url: url };
        if (!navigator.canShare(shareData)) {
          CE.toast('This browser cannot attach the poster image. Try Chrome on Android or download the poster.', 'error');
          return;
        }
        await navigator.share(shareData);
      } catch (error) {
        if (error && error.name === 'AbortError') return;
        console.warn('Hapn poster-file sharing failed:', error);
        CE.toast('Poster could not be attached. Please try again or download the poster.', 'error');
      }
      return;
    }

    // Non-event share buttons (for example Share N Care) retain normal sharing.
    if (navigator.share) {
      try {
        await navigator.share({ title: title, text: text, url: url });
        return;
      } catch (error) {
        if (error && error.name === 'AbortError') return;
        console.warn('Hapn link sharing failed:', error);
      }
    }

    try {
      if (navigator.clipboard && window.isSecureContext) await navigator.clipboard.writeText(text);
      else {
        const input = document.createElement('textarea');
        input.value = text; input.setAttribute('readonly', ''); input.style.position = 'fixed'; input.style.opacity = '0';
        document.body.appendChild(input); input.select();
        const copied = document.execCommand('copy'); input.remove();
        if (!copied) throw new Error('Copy failed');
      }
      CE.toast('Event link and details copied.', 'success');
    } catch (error) {
      CE.toast('Could not copy the event link. Please copy the page URL from your browser.', 'error');
    }
  });

  /* If a poster image fails to load, show the placeholder instead. */
  document.addEventListener('error', function (e) {
    const el = e.target;
    if (el && el.tagName === 'IMG' && el.classList.contains('poster-img') && el.dataset.fallback !== 'done') {
      el.dataset.fallback = 'done';
      el.src = CE.PLACEHOLDER;
    }
  }, true);
  /* Firebase Cloud Messaging runs on a separate /fcm/ worker scope so it never
     replaces or interferes with OneSignal's root-scoped service worker. */
  async function registerHapnFcm(userId) {
    if (!userId || !("serviceWorker" in navigator) || !("Notification" in window) ||
        Notification.permission !== "granted") return false;
    const firebaseConfig = {
      apiKey: "AIzaSyCNb0PlfSKGmVFI8ddEPZ2zTMtOgo68V_E",
      authDomain: "hapn-36557.firebaseapp.com",
      projectId: "hapn-36557",
      storageBucket: "hapn-36557.firebasestorage.app",
      messagingSenderId: "361525231901",
      appId: "1:361525231901:web:1a035182e1d2e0c6c721f4"
    };
    const loadScript = (src) => new Promise((resolve, reject) => {
      const existing = document.querySelector('script[data-hapn-fcm-sdk="' + src + '"]');
      if (existing) {
        if (window.firebase && window.firebase.messaging) return resolve();
        existing.addEventListener("load", resolve, { once: true });
        existing.addEventListener("error", reject, { once: true });
        return;
      }
      const script = document.createElement("script");
      script.src = src;
      script.async = true;
      script.dataset.hapnFcmSdk = src;
      script.onload = resolve;
      script.onerror = reject;
      document.head.appendChild(script);
    });
    try {
      if (!window.firebase || typeof window.firebase.initializeApp !== "function") {
        await loadScript("https://www.gstatic.com/firebasejs/13.4.0/firebase-app-compat.js");
      }
      const app = window.firebase.apps && window.firebase.apps.length
        ? window.firebase.app()
        : window.firebase.initializeApp(firebaseConfig);
      if (!window.firebase.messaging) {
        await loadScript("https://www.gstatic.com/firebasejs/13.4.0/firebase-messaging-compat.js");
      }
      const registration = await navigator.serviceWorker.register("/fcm/firebase-messaging-sw.js", { scope: "/fcm/" });
      const messaging = window.firebase.messaging(app);
      const token = await messaging.getToken({
        vapidKey: "BFHxfZbzmissVI4KjSwZyOb84mNHBSTEsgBc9Rg5-5Gw47xt898DcvEGyHCFjFWQfHsZAhRsBa4bqAx0vJltv0Q",
        serviceWorkerRegistration: registration
      });
      if (!token) throw new Error("Firebase did not return a device token");
      if (!window.sb || !window.sb.functions) throw new Error("Hapn account service is unavailable");
      const result = await window.sb.functions.invoke("fcm-notifications", {
        body: { action: "register", token: token, deviceLabel: navigator.userAgent.slice(0, 80) }
      });
      if (result.error || result.data && !result.data.success) {
        throw result.error || new Error("FCM token registration failed");
      }
      window.HapnFcmMessaging = messaging;
      console.info("Hapn Firebase push device registered.");
      return true;
    } catch (error) {
      console.warn("Hapn Firebase push registration failed.", error && error.message ? error.message : "unknown");
      return false;
    }
  }

  /* ---------- OneSignal web push + lightweight Hapn popup ---------- */
  function initHapnNotifications() {
    if (location.pathname.startsWith('/admin/')) return;

    let resolveOneSignal, rejectOneSignal;
    const oneSignalReady = new Promise(function (resolve, reject) {
      resolveOneSignal = resolve;
      rejectOneSignal = reject;
    });
    window.HapnOneSignalReady = oneSignalReady;
    window.OneSignalDeferred = window.OneSignalDeferred || [];
    window.OneSignalDeferred.push(async function (OneSignal) {
      try {
        await OneSignal.init({
          appId: '876e30fb-b69f-49da-a8aa-e90bf0240723',
          serviceWorkerPath: '/OneSignalSDKWorker.js',
          serviceWorkerParam: { scope: '/' },
          notifyButton: { enable: false }
        });
        window.HapnOneSignal = OneSignal;
        resolveOneSignal(OneSignal);
      } catch (error) {
        console.warn('Hapn OneSignal initialization failed.', error);
        rejectOneSignal(error);
      }
    });

    if (!document.querySelector('script[data-hapn-onesignal]')) {
      const sdk = document.createElement('script');
      sdk.src = 'https://cdn.onesignal.com/sdks/web/v16/OneSignalSDK.page.js';
      sdk.defer = true;
      sdk.dataset.hapnOnesignal = 'true';
      sdk.onerror = function () {
        rejectOneSignal(new Error('OneSignal SDK failed to load'));
      };
      document.head.appendChild(sdk);
    }

    let dismissedUntil = 0;
    try { dismissedUntil = Number(localStorage.getItem('hapn-notice-dismissed-until') || 0); } catch (_) {}
    if (dismissedUntil > Date.now()) return;

    const popup = document.createElement('aside');
    popup.className = 'hapn-notice';
    popup.setAttribute('aria-label', 'Hapn notifications');
    popup.innerHTML = '<span class="hapn-notice-eyebrow">HAPN UPDATES</span><h2>Turn on notifications?</h2><p>Get important event and campus updates on this device. No Hapn account or registration is needed.</p><div class="hapn-notice-actions"><button class="btn btn-primary hapn-enable-push" type="button">Allow notifications</button><button class="btn btn-outline hapn-notice-off" type="button">Not now</button></div>';
    document.body.appendChild(popup);

    function closePopup() {
      popup.classList.remove('is-visible');
      try { localStorage.setItem('hapn-notice-dismissed-until', String(Date.now() + 3 * 86400000)); } catch (_) {}
      setTimeout(function () { popup.remove(); }, 180);
    }
    popup.querySelector('.hapn-notice-off').addEventListener('click', closePopup);
    popup.querySelector('.hapn-enable-push').addEventListener('click', async function () {
      const button = this;
      if (button.disabled) return;
      button.disabled = true;
      const originalText = button.textContent;
      button.textContent = 'Connecting…';
      try {
        // The SDK loads asynchronously. Wait for init rather than showing repeated
        // "still loading" errors when a visitor clicks soon after page load.
        const OneSignal = await Promise.race([
          oneSignalReady,
          new Promise(function (_, reject) {
            setTimeout(function () { reject(new Error('OneSignal initialization timed out')); }, 15000);
          })
        ]);
        if (!OneSignal.Notifications.isPushSupported()) {
          throw new Error('This browser or device does not support web push notifications.');
        }

        // Re-assert the signed-in Supabase identity immediately before subscribing.
        // This guarantees the OneSignal External ID matches auth.users.id for
        // college-targeted broadcasts, even if the initial auth callback raced SDK init.
        if (window.sb && window.sb.auth) {
          const sessionResult = await window.sb.auth.getSession();
          const session = sessionResult && sessionResult.data && sessionResult.data.session;
          if (session && session.user && session.user.id) {
            await OneSignal.login(session.user.id);
          }
        }

        // optIn() both requests browser permission (when needed) and creates the
        // actual OneSignal Push Subscription. requestPermission() alone is not enough.
        await OneSignal.User.PushSubscription.optIn();

        // OneSignal creates the subscription asynchronously after browser permission.
        // Confirm a real subscription ID exists before telling the student it worked.
        let subscription = OneSignal.User.PushSubscription;
        for (let attempt = 0; attempt < 20 && (!subscription.id || !subscription.optedIn); attempt++) {
          await new Promise(function (resolve) { setTimeout(resolve, 500); });
          subscription = OneSignal.User.PushSubscription;
        }
        if (!subscription.id || !subscription.optedIn) {
          throw new Error('Browser permission was granted, but Hapn could not register this device. Check that notifications are allowed for hapn.info and try again.');
        }

        // OneSignal is the guest-capable push channel: the subscription belongs to this
        // browser/device and does not require a Supabase account. FCM remains an
        // additional signed-in channel for account-specific notifications only.
        if (window.sb && window.sb.auth) {
          const current = await window.sb.auth.getSession();
          const currentUser = current && current.data && current.data.session && current.data.session.user;
          if (currentUser && currentUser.id) await registerHapnFcm(currentUser.id);
        }
        CE.toast('Notifications enabled on this device. No account needed!', 'success');
        closePopup();
      } catch (error) {
        console.warn('Could not enable Hapn notifications.', error);
        CE.toast('Notifications could not connect. Please refresh the page and try again.', 'error');
      } finally {
        button.disabled = false;
        button.textContent = originalText;
      }
    });
    if (popup.isConnected) popup.classList.add('is-visible');

    // Do not ask again on devices that already have a live OneSignal subscription.
    oneSignalReady.then(function (OneSignal) {
      const subscription = OneSignal.User && OneSignal.User.PushSubscription;
      if (subscription && subscription.id && subscription.optedIn && popup.isConnected) {
        popup.remove();
      }
    }).catch(function () {});
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', initHapnNotifications, { once: true });
  else initHapnNotifications();

  /* Link signed-in Supabase users to OneSignal External IDs for targeted campus pushes. */
  (function bindOneSignalIdentity() {
    const db = window.sb;
    if (!db || !db.auth || typeof db.auth.onAuthStateChange !== 'function') return;
    let activeExternalId = null;
    let identityQueue = Promise.resolve();
    const syncIdentity = (OneSignal, session) => {
      identityQueue = identityQueue.then(async () => {
        const nextId = session && session.user && session.user.id ? session.user.id : null;
        if (nextId === activeExternalId) return;
        if (nextId) {
          await OneSignal.login(nextId);
          activeExternalId = nextId;
          // Existing OneSignal subscribers should also receive an FCM token without
          // another permission prompt. The /fcm/ worker remains isolated from OneSignal.
          if ("Notification" in window && Notification.permission === "granted") {
            await registerHapnFcm(nextId);
          }
        } else if (activeExternalId) {
          await OneSignal.logout();
          activeExternalId = null;
        }
      }).catch((error) => console.warn('Hapn notification identity sync failed.', error && error.message ? error.message : 'unknown'));
      return identityQueue;
    };
    const applySession = (session) => {
      const ready = window.HapnOneSignalReady;
      if (ready && typeof ready.then === 'function') ready.then((OneSignal) => syncIdentity(OneSignal, session)).catch(() => {});
    };
    db.auth.onAuthStateChange((_event, session) => applySession(session));
    db.auth.getSession().then(({ data }) => applySession(data && data.session)).catch(() => {});
  })();

  /* Hapn PWA install experience. OneSignal owns the root service-worker scope;
     its worker imports /sw.js so push and offline support share one registration. */
  (function initHapnInstall() {
    let installPrompt = null;
    const isIOS = /iphone|ipad|ipod/i.test(navigator.userAgent) ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
    const isStandalone = window.matchMedia('(display-mode: standalone)').matches ||
      window.navigator.standalone === true;

    function mountInstallButton() {
      const nav = document.getElementById('site-nav');
      if (!nav || document.getElementById('hapn-install-app')) return;
      const button = document.createElement('button');
      button.id = 'hapn-install-app';
      button.type = 'button';
      button.className = 'mobile-primary-link';
      button.textContent = 'Install Hapn';
      button.setAttribute('aria-label', 'Install Hapn app');
      button.style.cssText = 'border:0;background:transparent;color:inherit;font:inherit;text-align:left;cursor:pointer;padding:10px 0';
      button.hidden = true;
      button.addEventListener('click', async function () {
        if (installPrompt) {
          installPrompt.prompt();
          const choice = await installPrompt.userChoice;
          if (choice && choice.outcome === 'accepted') button.hidden = true;
          installPrompt = null;
          return;
        }
        if (isIOS) {
          window.alert('To install Hapn: tap the Share button in Safari, then choose “Add to Home Screen”.');
        }
      });
      nav.appendChild(button);
      if (isIOS && !isStandalone) button.hidden = false;
    }

    function start() {
      mountInstallButton();
      if (isStandalone) return;
      window.addEventListener('beforeinstallprompt', function (event) {
        event.preventDefault();
        installPrompt = event;
        mountInstallButton();
        const button = document.getElementById('hapn-install-app');
        if (button) button.hidden = false;
      });
      window.addEventListener('appinstalled', function () {
        installPrompt = null;
        const button = document.getElementById('hapn-install-app');
        if (button) button.hidden = true;
        if (window.Hapn && typeof window.Hapn.toast === 'function') {
          window.Hapn.toast('Hapn is installed on your device.', 'success');
        }
      });
    }

    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', start, { once: true });
    } else start();
  })();

  /* Load the student bell on pages using the shared site header. */
  const studentBell = document.createElement('script');
  studentBell.src = '/js/student-notifications.js?v=20261126bell1';
  studentBell.defer = true;
  document.head.appendChild(studentBell);

})();
