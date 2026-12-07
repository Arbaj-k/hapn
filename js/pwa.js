(function () {
  'use strict';
  if (window.__hapnPwaInitialized) return;
  window.__hapnPwaInitialized = true;

  var deferredInstallPrompt = null;
  var waitingWorker = null;
  var reloadOnControllerChange = false;

  function showUpdateNotice() {
    var dismissed = false;
    try { dismissed = window.sessionStorage.getItem('hapn-pwa-update-dismissed-v5') === '1'; } catch (_) {}
    if (!waitingWorker || dismissed || document.getElementById('hapn-update-notice')) return;
    var notice = document.createElement('aside');
    notice.id = 'hapn-update-notice';
    notice.className = 'hapn-pwa-update';
    notice.setAttribute('role', 'status');
    notice.setAttribute('aria-live', 'polite');
    notice.innerHTML = '<span>A new Hapn version is ready.</span><button type="button" id="hapn-update-now">Update</button><button type="button" id="hapn-update-later" aria-label="Dismiss update notice">×</button>';
    document.body.appendChild(notice);
    document.getElementById('hapn-update-now').addEventListener('click', function () {
      if (!waitingWorker) return;
      reloadOnControllerChange = true;
      var button = document.getElementById('hapn-update-now');
      if (button) { button.disabled = true; button.textContent = 'Updating…'; }
      function reloadAfterActivation() {
        if (!reloadOnControllerChange) return;
        reloadOnControllerChange = false;
        window.location.reload();
      }
      // A worker can finish activating between the notice appearing and the
      // user pressing Update. In that case controllerchange has already fired,
      // so listen to the worker state as well as the page-level event.
      function onWorkerStateChange() {
        if (waitingWorker && waitingWorker.state === 'activated') reloadAfterActivation();
        if (waitingWorker && waitingWorker.state === 'redundant' && reloadOnControllerChange) {
          reloadOnControllerChange = false;
          if (button) { button.disabled = false; button.textContent = 'Retry update'; }
          var label = notice.querySelector('span');
          if (label) label.textContent = 'Update could not start. Please retry.';
        }
      }
      if (waitingWorker && typeof waitingWorker.addEventListener === 'function') {
        waitingWorker.addEventListener('statechange', onWorkerStateChange);
      }
      waitingWorker.postMessage({ type: 'HAPN_SKIP_WAITING' });
      onWorkerStateChange();
      // Bounded fallback for browsers that miss both worker statechange and
      // controllerchange. If reload is blocked, restore a usable retry button.
      window.setTimeout(function () {
        if (!reloadOnControllerChange) return;
        window.location.reload();
        window.setTimeout(function () {
          if (!reloadOnControllerChange) return;
          reloadOnControllerChange = false;
          if (button) { button.disabled = false; button.textContent = 'Retry update'; }
          var label = notice.querySelector('span');
          if (label) label.textContent = 'Update is taking longer than expected. Reload the page to finish.';
        }, 1500);
      }, 8000);
    });
    document.getElementById('hapn-update-later').addEventListener('click', function () {
      try { window.sessionStorage.setItem('hapn-pwa-update-dismissed-v5', '1'); } catch (_) {}
      notice.remove();
    });
  }

  function watchRegistration(registration) {
    if (registration.waiting && navigator.serviceWorker.controller) {
      waitingWorker = registration.waiting;
      showUpdateNotice();
    }
    registration.addEventListener('updatefound', function () {
      var installing = registration.installing;
      if (!installing) return;
      installing.addEventListener('statechange', function () {
        if (installing.state === 'installed' && navigator.serviceWorker.controller) {
          waitingWorker = registration.waiting || installing;
          showUpdateNotice();
        }
      });
    });
    // Ask for an update on each page load; updateViaCache:'none' prevents
    // an intermediary browser cache from masking a newly published sw.js.
    registration.update().catch(function () {});
  }

  if ('serviceWorker' in navigator) {
    function registerServiceWorker() {
      navigator.serviceWorker.register('/sw.js', { scope: '/', updateViaCache: 'none' })
        .then(watchRegistration)
        .catch(function (error) {
          console.warn('Hapn offline support could not be registered:', error && (error.name || error.code) || 'unknown');
        });
    }
    if (document.readyState === 'complete') registerServiceWorker();
    else window.addEventListener('load', registerServiceWorker, { once: true });

    navigator.serviceWorker.addEventListener('controllerchange', function () {
      if (!reloadOnControllerChange) return;
      reloadOnControllerChange = false;
      window.location.reload();
    });
  }

  var style = document.createElement('style');
  style.textContent = [
    '.hapn-pwa-update{position:fixed;left:16px;right:16px;bottom:calc(16px + env(safe-area-inset-bottom));z-index:1200;display:flex;align-items:center;gap:12px;max-width:520px;margin:0 auto;padding:12px 14px;border:1px solid #dce2ff;border-radius:16px;background:#fff;color:#172044;box-shadow:0 10px 32px rgba(18,30,90,.18);font:600 14px/1.4 system-ui,-apple-system,Segoe UI,sans-serif}',
    '.hapn-pwa-update span{flex:1}.hapn-pwa-update button{border:0;border-radius:999px;padding:9px 14px;background:#2f45ff;color:#fff;font:700 13px system-ui;cursor:pointer}',
    '.hapn-pwa-update button:disabled{opacity:.65;cursor:wait}.hapn-pwa-update #hapn-update-later{padding:4px 8px;background:transparent;color:#505a7b;font-size:20px}',
    '.hapn-install-button{display:inline-flex;align-items:center;justify-content:center;flex:0 0 auto;width:52px;height:52px;margin-left:auto;padding:0;border:0;border-radius:18px;background:#eef1ff;color:#2f45ff;cursor:pointer;-webkit-tap-highlight-color:transparent}',
    '.hapn-install-button svg{width:26px;height:26px;display:block}.hapn-install-button:focus-visible{outline:3px solid #2f45ff;outline-offset:3px}',
    '@media(max-width:600px){.hapn-install-button{width:48px;height:48px;border-radius:16px;margin-right:10px}}',
    '@media(prefers-reduced-motion:reduce){.hapn-pwa-update{scroll-behavior:auto}}'
  ].join('');
  document.head.appendChild(style);

  function addInstallButton() {
    var header = document.querySelector('.site-header .header-inner');
    var menuButton = header && header.querySelector('.nav-toggle');
    if (!header || !menuButton || document.getElementById('hapn-install-button')) return;
    var standalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
    if (standalone) return;

    var button = document.createElement('button');
    button.type = 'button';
    button.id = 'hapn-install-button';
    button.className = 'hapn-install-button';
    button.setAttribute('aria-label', 'Install Hapn on your device');
    button.title = 'Install Hapn';
    button.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 17v3h14v-3"/></svg>';
    button.addEventListener('click', async function () {
      if (deferredInstallPrompt) {
        deferredInstallPrompt.prompt();
        var choice = await deferredInstallPrompt.userChoice;
        deferredInstallPrompt = null;
        if (choice && choice.outcome === 'accepted') button.hidden = true;
        return;
      }
      var isIOS = /iphone|ipad|ipod/i.test(window.navigator.userAgent) && !window.MSStream;
      window.alert(isIOS
        ? 'To install Hapn: tap the Share button in Safari, then choose “Add to Home Screen”.'
        : 'To install Hapn, open your browser menu and choose “Install app” or “Add to Home screen” if available.');
    });
    header.insertBefore(button, menuButton);
  }

  window.addEventListener('beforeinstallprompt', function (event) {
    event.preventDefault();
    deferredInstallPrompt = event;
  });
  window.addEventListener('appinstalled', function () {
    var button = document.getElementById('hapn-install-button');
    if (button) button.hidden = true;
    deferredInstallPrompt = null;
  });
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', addInstallButton, { once: true });
  else addInstallButton();
})();
