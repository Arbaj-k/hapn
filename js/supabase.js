/*
 * Creates the Supabase client (available everywhere as `sb`).
 * Needs the Supabase library (loaded from a CDN in each HTML page) and js/config.js.
 */
(function () {
  'use strict';
  const CE = (window.CE = window.CE || {});
  const cfg = window.CE_CONFIG || {};
  const combined = String(cfg.SUPABASE_URL || '') + String(cfg.SUPABASE_ANON_KEY || '');

  CE.configured = Boolean(cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY) && !/YOUR-/.test(combined);
  CE.libraryLoaded = Boolean(window.supabase && window.supabase.createClient);

  window.sb = null;
  window.sbPublic = null;
  if (CE.configured && CE.libraryLoaded) {
    window.sb = window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY, {
      auth: { persistSession: true, storage: window.localStorage, autoRefreshToken: true, detectSessionInUrl: false, storageKey: 'hapn-auth-session' }
    });
    // A pending college-verification token is tab-scoped and must not survive sign-out.
    window.sb.auth.onAuthStateChange(function (event) {
      if (event === 'SIGNED_OUT') {
        try { window.sessionStorage.removeItem('hapn-college-verification-token'); } catch (_) { /* Storage may be unavailable. */ }
      }
    });
    // Public pages always use an anonymous client, even when a College Admin is signed in
    // in the same browser tab. This keeps public event discovery separate from tenant RLS.
    window.sbPublic = window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY, {
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false, storageKey: 'hapn-public-anon-session' }
    });
  }

  /* Human-friendly explanation when the site can't talk to Supabase. */
  CE.setupProblem = function () {
    if (!CE.libraryLoaded) return 'The Supabase library could not be loaded. Check your internet connection and try again.';
    if (!CE.configured) return 'Supabase is not configured yet. The deployment is missing its public Supabase configuration. Ask the site administrator to check the SUPABASE_URL and SUPABASE_ANON_KEY deployment variables.';
    return '';
  };
})();
