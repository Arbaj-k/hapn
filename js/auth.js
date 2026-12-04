/*
 * Admin authentication.
 *  - Login page: signs in with Supabase Auth, then checks the "admins" table.
 *  - Admin pages: CE.auth.requireAdmin() blocks the page unless the signed-in
 *    user's ID is in the "admins" table with role = 'admin'.
 *
 * NOTE: this is only the friendly front door. The real protection is Row Level
 * Security in the database (supabase/schema.sql): even if someone bypasses this
 * file, the database refuses inserts, updates and deletes from non-admins.
 */
(function () {
  'use strict';

  const CE = (window.CE = window.CE || {});
  const DENIED_MESSAGE = 'Access Denied — You do not have administrator permission.';
  // Defense in depth: end an unattended admin session after 15 minutes.
  // This does not replace server-side authorization or protect against active XSS.
  const IDLE_TIMEOUT_MS = 15 * 60 * 1000;
  let idleTimer = null;
  let lastActivityAt = 0;
  let idleListenersBound = false;

  function endIdleSession() {
    if (Date.now() - lastActivityAt < IDLE_TIMEOUT_MS) {
      scheduleIdleCheck();
      return;
    }
    void signOut().finally(() => location.replace('login.html'));
  }

  function scheduleIdleCheck() {
    if (idleTimer) clearTimeout(idleTimer);
    idleTimer = setTimeout(endIdleSession, IDLE_TIMEOUT_MS);
  }

  function recordActivity() {
    lastActivityAt = Date.now();
    scheduleIdleCheck();
  }

  function startIdleTimeout() {
    lastActivityAt = Date.now();
    scheduleIdleCheck();
    if (idleListenersBound) return;
    idleListenersBound = true;
    ['pointerdown', 'keydown', 'scroll', 'touchstart'].forEach((eventName) => {
      document.addEventListener(eventName, recordActivity, { passive: true });
    });
    document.addEventListener('visibilitychange', () => {
      if (!document.hidden && Date.now() - lastActivityAt >= IDLE_TIMEOUT_MS) endIdleSession();
    });
  }

  function stopIdleTimeout() {
    if (idleTimer) clearTimeout(idleTimer);
    idleTimer = null;
  }

  /* Is this user listed in the admins table? (RLS lets a user read only their own row.) */
  async function getProfile(userId) {
    const { data, error } = await sb.from('profiles')
      .select('role,college_id,is_active,full_name,email')
      .eq('user_id', userId).maybeSingle();

    if (error) {
      // The multi-college migration has not been applied yet on some deployments.
      // Until then, preserve the existing admins-table login without granting
      // Super Admin access or weakening the database's own RLS policies.
      const missingProfilesTable = error.code === '42P01' || error.code === 'PGRST205' ||
        /relation .*profiles.* does not exist|could not find the table .*profiles/i.test(error.message || '');
      if (!missingProfilesTable) throw error;

      const legacy = await sb.from('admins')
        .select('user_id,email,role')
        .eq('user_id', userId).maybeSingle();
      if (legacy.error) throw legacy.error;
      if (!legacy.data || legacy.data.role !== 'admin') return null;
      return {
        user_id: legacy.data.user_id,
        email: legacy.data.email,
        role: 'admin',
        is_active: true,
        college_id: undefined,
        _legacyAdmin: true
      };
    }
    return data;
  }

  async function isAdmin(userId) {
    const profile = await getProfile(userId);
    // Legacy College Admins remain supported only while profiles is absent.
    if (profile && profile._legacyAdmin === true) return true;
    if (!profile || profile.is_active !== true) return false;
    if (profile.role === 'college_admin' && profile.college_id) {
      const { data: activeCollegeId, error } = await sb.rpc('current_college_id');
      if (error) throw error;
      return Boolean(activeCollegeId && activeCollegeId === profile.college_id);
    }
    // Club leads can use the shared event dashboard only when the database
    // confirms an active lead membership in an approved club.
    if (profile.role === 'student') {
      const { data, error } = await sb.rpc('is_my_club_event_admin');
      if (error) {
        console.warn('[auth] club event permission check unavailable:', error.code || 'unknown');
        return false;
      }
      return data === true;
    }
    return false;
  }

  async function collegeAdminMfaRequired(profile) {
    // Missing policy/schema must fail closed: existing admins remain MFA-required.
    if (!profile || profile.role !== 'college_admin' || !profile.college_id) return true;
    const { data, error } = await sb.rpc('is_my_college_admin_mfa_required');
    if (error || typeof data !== 'boolean') {
      console.warn('[auth] college MFA policy unavailable; keeping MFA required.');
      return true;
    }
    return data;
  }

  async function signOut() {
    stopIdleTimeout();
    try { await sb.auth.signOut(); } catch (_) { /* Never log auth/session objects. */ }
  }

  function gateMessage(html) {
    const gate = document.getElementById('gate');
    if (gate) gate.innerHTML = html;
  }

  function bindLogout() {
    const btn = document.getElementById('logout-btn');
    if (btn) btn.addEventListener('click', async () => { await signOut(); location.replace('login.html'); });
  }

  /* Call at the start of every admin page. Returns the user, or null if access is refused. */
  async function requireAdmin() {
    bindLogout();

    const problem = CE.setupProblem();
    if (problem) {
      gateMessage('<div class="card"><h1>Setup needed</h1><p>' + CE.esc(problem) + '</p></div>');
      return null;
    }

    const { data: sessionData } = await sb.auth.getSession();
    if (!sessionData.session) { location.replace('login.html'); return null; }

    // getUser() re-validates the session with the Supabase server.
    const { data: userData, error: userError } = await sb.auth.getUser();
    if (userError || !userData.user) { await signOut(); location.replace('login.html'); return null; }
    const user = userData.user;

    let admin = false;
    try {
      CE.currentProfile = await getProfile(user.id);
      admin = await isAdmin(user.id);
    } catch (e) {
      console.warn('[auth] permission check failed:', e && e.code ? e.code : 'unknown');
      gateMessage('<div class="card"><h1>Something went wrong</h1><p>We could not check your permissions. Please refresh the page.</p></div>');
      return null;
    }

    // A Super Admin who lands on a College Admin route must be sent to the
    // separate platform control centre, never shown the generic Access Denied
    // screen or admitted through the College Admin guard.
    if (CE.currentProfile && CE.currentProfile.role === 'super_admin' &&
        CE.currentProfile.is_active === true) {
      const { data: superAssurance, error: superAssuranceError } =
        await sb.auth.mfa.getAuthenticatorAssuranceLevel();
      if (superAssuranceError) {
        gateMessage('<div class="card" role="alert"><h1>Security verification unavailable</h1><p>Please reload and try again.</p></div>');
        return null;
      }
      if (superAssurance.currentLevel !== 'aal2') {
        location.replace('/admin/mfa.html?next=' + encodeURIComponent('/admin/super-admin.html'));
        return null;
      }
      location.replace('/admin/super-admin.html');
      return null;
    }

    if (!admin) {
      gateMessage(
        '<div class="card" role="alert"><h1>Access Denied</h1><p>You do not have administrator permission.</p>' +
        '<div class="gate-actions"><button type="button" class="btn btn-primary" id="denied-signout">Sign out</button>' +
        '<a class="btn btn-outline" href="../index.html">Back to website</a></div></div>'
      );
      document.getElementById('denied-signout').addEventListener('click', async () => { await signOut(); location.replace('login.html'); });
      return null;
    }

    if (await collegeAdminMfaRequired(CE.currentProfile)) {
      const { data: assurance, error: assuranceError } = await sb.auth.mfa.getAuthenticatorAssuranceLevel();
      if (assuranceError) {
        gateMessage('<div class="card" role="alert"><h1>Security verification unavailable</h1><p>Please reload and try again.</p></div>');
        return null;
      }
      if (assurance.currentLevel !== 'aal2') {
        const next = location.pathname + location.search + location.hash;
        location.replace('/admin/mfa.html?next=' + encodeURIComponent(next));
        return null;
      }
    }

    const gate = document.getElementById('gate');
    const content = document.getElementById('admin-content');
    if (gate) gate.hidden = true;
    if (content) content.hidden = false;
    const emailEl = document.getElementById('admin-email');
    if (emailEl) emailEl.textContent = user.email || '';
    startIdleTimeout();
    return user;
  }

  /* ---------- login page ---------- */
  async function initLogin() {
    const form = document.getElementById('login-form');
    const msg = document.getElementById('login-msg');
    const btn = document.getElementById('login-btn');
    const forgot = document.getElementById('forgot-password');
    if (forgot) forgot.addEventListener('click', async (e) => {
      e.preventDefault();
      const email = document.getElementById('email').value.trim();
      if (!email) { CE.showNotice(msg, 'Enter your admin email first, then click Forgot password.'); return; }
      forgot.textContent = 'Sending…';
      try {
        const { error } = await sb.auth.resetPasswordForEmail(email, { redirectTo: 'https://hapn.info/admin/reset-password.html' });
        if (error) throw error;
        CE.showNotice(msg, 'If this email is registered, a password reset link has been sent. Check your inbox and spam folder.', 'success');
      } catch (err) { CE.showNotice(msg, 'Could not send reset email. Please try again later.', 'warn'); }
      finally { forgot.textContent = 'Forgot password?'; }
    });

    const problem = CE.setupProblem();
    if (problem) {
      CE.showNotice(msg, problem, 'warn');
      btn.disabled = true;
      return;
    }

    // Already signed in as an admin? Go straight to the dashboard.
    try {
      const { data } = await sb.auth.getSession();
      if (data.session) {
        const profile = await getProfile(data.session.user.id);
        if (profile?.is_active === true && profile.role === 'super_admin') {
          location.replace('/admin/super-admin-login.html'); return;
        }
        if (await isAdmin(data.session.user.id)) { location.replace('dashboard.html'); return; }
      }
    } catch (e) { /* show the normal form */ }

    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      msg.hidden = true;
      btn.disabled = true;
      btn.textContent = 'Logging in…';

      try {
        const email = document.getElementById('email').value.trim();
        const password = document.getElementById('password').value;

        // 1. Authenticate with Supabase Auth
        const { data, error } = await sb.auth.signInWithPassword({ email, password });
        if (error) {
          CE.showNotice(msg, /confirm/i.test(error.message) ? 'Please confirm your email address first.' : 'Incorrect email or password.');
          return;
        }

        // Resolve the database role before choosing any administrator destination.
        let loginProfile = null;
        let admin = false;
        try {
          loginProfile = await getProfile(data.user.id);
          if (loginProfile?.is_active === true && loginProfile.role === 'super_admin') {
            const { data: superAssurance, error: superAssuranceError } =
              await sb.auth.mfa.getAuthenticatorAssuranceLevel();
            if (superAssuranceError) throw superAssuranceError;
            if (superAssurance.currentLevel !== 'aal2') {
              location.replace('/admin/mfa.html?next=' + encodeURIComponent('/admin/super-admin.html'));
              return;
            }
            location.replace('/admin/super-admin.html');
            return;
          }
          admin = await isAdmin(data.user.id);
        } catch (checkError) {
          console.warn('[auth] admin verification failed:', checkError && checkError.code ? checkError.code : 'unknown');
          await signOut();
          CE.showNotice(msg, 'We could not verify your permissions. Please try again.');
          return;
        }

        // Student and inactive identities cannot enter the administrator area.
        if (!admin) {
          await signOut();
          CE.showNotice(msg, DENIED_MESSAGE);
          return;
        }

        if (await collegeAdminMfaRequired(loginProfile)) {
          const { data: assurance, error: assuranceError } = await sb.auth.mfa.getAuthenticatorAssuranceLevel();
          if (assuranceError) {
            await signOut();
            CE.showNotice(msg, 'We could not verify your two-step security status. Please try again.');
            return;
          }
          if (assurance.currentLevel !== 'aal2') {
            location.replace('/admin/mfa.html?next=' + encodeURIComponent('/admin/dashboard.html'));
            return;
          }
        }
        location.href = 'dashboard.html';
      } finally {
        btn.disabled = false;
        btn.textContent = 'Log in';
      }
    });
  }

  CE.auth = { isAdmin: isAdmin, getProfile: getProfile, signOut: signOut, requireAdmin: requireAdmin };

  if (document.body.getAttribute('data-page') === 'login') initLogin();
})();
