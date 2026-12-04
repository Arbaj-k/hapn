(function () {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const form = $('mfa-form');
  const button = $('mfa-submit');
  const codeInput = $('mfa-code');
  const message = $('mfa-message');
  let factorId = null;
  let challengeId = null;
  let mode = 'challenge';
  let verifiedFactors = [];
  let isStaffAccount = false;
  let isClubLeadAccount = false;
  let accountRole = null;

  async function selectFactor(id) {
    const selected = verifiedFactors.find((factor) => factor.id === id);
    if (!selected) throw new Error('Choose a registered authenticator.');
    factorId = selected.id;
    challengeId = null;
    const challenge = await sb.auth.mfa.challenge({ factorId });
    if (challenge.error) throw challenge.error;
    challengeId = challenge.data.id;
    codeInput.value = '';
    codeInput.focus();
  }

  function show(text, ok) {
    message.hidden = false;
    message.className = ok ? 'mfa-ok' : 'mfa-error';
    message.textContent = text;
  }
  function safeNext() {
    const defaultPath = accountRole === 'super_admin'
      ? '/admin/super-admin.html'
      : (isStaffAccount ? '/admin/clubs.html' : '/admin/dashboard.html');
    const requested = new URLSearchParams(location.search).get('next') || defaultPath;
    let safe = defaultPath;
    try {
      const target = new URL(requested, location.origin);
      // URL parsing normalizes dot segments before this check, preventing
      // /admin/../../... paths from escaping the protected route namespace.
      const allowedPath = accountRole === 'super_admin'
        ? target.pathname === '/admin/super-admin.html'
        : (isStaffAccount
          ? target.pathname === '/admin/clubs.html'
          : target.pathname.startsWith('/admin/') && target.pathname !== '/admin/super-admin.html');
      if (target.origin === location.origin &&
          allowedPath &&
          !target.pathname.includes(String.fromCharCode(92)) &&
          !/[\r\n]/.test(requested)) {
        safe = target.pathname + target.search + target.hash;
      }
    } catch (_) {
      // Invalid or cross-origin destinations fall back to the role's safe page.
    }
    $('mfa-back').href = isStaffAccount ? '/' :
      (accountRole === 'super_admin' ? '/admin/super-admin-login.html' : '/admin/login.html');
    return safe;
  }
  function goNext() { location.replace(safeNext()); }
  async function assurance() {
    const { data, error } = await sb.auth.mfa.getAuthenticatorAssuranceLevel();
    if (error) throw error;
    return data;
  }
  async function begin() {
    if (!window.sb) throw new Error('Authentication service is unavailable. Reload this page.');
    const { data: sessionData, error: sessionError } = await sb.auth.getSession();
    if (sessionError || !sessionData.session) {
      location.replace('/admin/login.html');
      return;
    }
    const { data: userData, error: userError } = await sb.auth.getUser();
    if (userError || !userData.user) {
      await sb.auth.signOut();
      location.replace('/admin/login.html');
      return;
    }
    const { data: profile, error: profileError } = await sb.from('profiles')
      .select('role,is_active,college_id').eq('user_id', userData.user.id).maybeSingle();
    const profilesTableMissing = profileError && (
      profileError.code === '42P01' || profileError.code === 'PGRST205' ||
      /relation .*profiles.* does not exist|could not find the table .*profiles/i.test(profileError.message || '')
    );
    if (profileError && !profilesTableMissing) throw profileError;

    let isAdminAccount = !!profile && profile.is_active === true &&
      ['super_admin', 'college_admin'].includes(profile.role) &&
      (profile.role !== 'college_admin' || !!profile.college_id);
    if (isAdminAccount) accountRole = profile.role;

    // Preserve the existing College Admin login only on deployments where the
    // profiles table genuinely does not exist. Never use this fallback for a
    // missing/inactive profile or for transient permission/network failures.
    if (profilesTableMissing || (!profileError && !profile)) {
      const { data: legacyAdmin, error: legacyError } = await sb.from('admins')
        .select('user_id,role').eq('user_id', userData.user.id).eq('role', 'admin').maybeSingle();
      if (legacyError) throw legacyError;
      isAdminAccount = !!legacyAdmin;
      if (isAdminAccount) accountRole = 'legacy_admin';
    }
    if (!isAdminAccount && profile && profile.role === 'student' && profile.is_active === true) {
      const { data: clubLead, error: clubLeadError } = await sb.rpc('is_my_club_event_admin');
      isClubLeadAccount = !clubLeadError && clubLead === true;
      if (isClubLeadAccount) {
        isAdminAccount = true;
        accountRole = 'club_lead';
      }
    }

    if (!isAdminAccount) {
      const { data: staffContext, error: staffError } = await sb.rpc('current_college_staff_clubs_context');
      isStaffAccount = !staffError && !!staffContext && !!staffContext.college_id;
      if (isStaffAccount) accountRole = 'college_staff';
    }
    if (!isAdminAccount && !isStaffAccount) {
      await sb.auth.signOut();
      throw new Error('This account is not an active Hapn administrator or delegated Clubs staff member.');
    }

    const level = await assurance();
    if (level.currentLevel === 'aal2') { goNext(); return; }

    const { data: factors, error: factorError } = await sb.auth.mfa.listFactors();
    if (factorError) throw factorError;
    verifiedFactors = (factors.totp || []).filter((factor) => factor.status === 'verified');
    if (verifiedFactors.length) {
      mode = 'challenge';
      $('mfa-title').textContent = 'Two-step verification';
      $('mfa-description').textContent = verifiedFactors.length > 1
        ? 'Choose one of your registered authenticator apps, then enter its current six-digit code.'
        : 'Enter the current six-digit code from your registered authenticator app.';
      const factorSelect = $('mfa-factor-select');
      if (verifiedFactors.length > 1) {
        factorSelect.hidden = false;
        $('mfa-factor-label').hidden = false;
        factorSelect.replaceChildren();
        verifiedFactors.forEach((factor, index) => {
          const option = document.createElement('option');
          option.value = factor.id;
          option.textContent = factor.friendly_name || ('Authenticator ' + (index + 1));
          factorSelect.appendChild(option);
        });
      }
      await selectFactor(verifiedFactors[0].id);
      return;
    }

    const pending = (factors.totp || []).find((factor) => factor.status !== 'verified');
    if (pending) {
      throw new Error('An unfinished authenticator setup already exists for this account. Contact a platform Super Admin to safely reset the pending setup.');
    }
    const enrolled = await sb.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'Hapn admin authenticator' });
    if (enrolled.error) {
      // A second tab or a concurrent login can win the friendly-name race
      // after listFactors() but before enroll(). Recover by using the factor
      // that Auth has already created instead of asking the user to retry.
      const duplicateName = /friendly name.*already exists|factor.*already exists|duplicate/i.test(enrolled.error.message || '');
      if (!duplicateName) throw enrolled.error;
      const { data: refreshedFactors, error: refreshedError } = await sb.auth.mfa.listFactors();
      if (refreshedError) throw refreshedError;
      const refreshedVerified = (refreshedFactors.totp || []).filter((factor) => factor.status === 'verified');
      if (refreshedVerified.length) {
        verifiedFactors = refreshedVerified;
        mode = 'challenge';
        $('mfa-title').textContent = 'Two-step verification';
        $('mfa-description').textContent = verifiedFactors.length > 1
          ? 'Choose one of your registered authenticator apps, then enter its current six-digit code.'
          : 'Enter the current six-digit code from your registered authenticator app.';
        const factorSelect = $('mfa-factor-select');
        if (verifiedFactors.length > 1) {
          factorSelect.hidden = false;
          $('mfa-factor-label').hidden = false;
          factorSelect.replaceChildren();
          verifiedFactors.forEach((factor, index) => {
            const option = document.createElement('option');
            option.value = factor.id;
            option.textContent = factor.friendly_name || ('Authenticator ' + (index + 1));
            factorSelect.appendChild(option);
          });
        }
        await selectFactor(verifiedFactors[0].id);
        show('An authenticator was already registered. Verify with your existing app.', true);
        return;
      }
      const pendingFactor = (refreshedFactors.totp || []).find((factor) => factor.status !== 'verified');
      if (pendingFactor) {
        throw new Error('An authenticator setup was started in another session. Finish that setup or contact a platform Super Admin for help.');
      }
      throw enrolled.error;
    }
    factorId = enrolled.data.id;
    mode = 'enrol';
    $('mfa-title').textContent = 'Set up two-step verification';
    $('mfa-description').textContent = isStaffAccount
      ? 'Delegated College Staff must register an authenticator app before managing Clubs.'
      : 'Admin accounts must register an authenticator app before accessing the dashboard.';
    $('mfa-enrolment').hidden = false;
    $('mfa-qr').src = enrolled.data.totp.qr_code;
    $('mfa-secret').textContent = enrolled.data.totp.secret;
  }

  $('mfa-factor-select').addEventListener('change', async () => {
    const select = $('mfa-factor-select');
    select.disabled = true;
    button.disabled = true;
    try {
      await selectFactor(select.value);
      show('Authenticator selected. Enter its current code.', true);
    } catch (error) {
      show(error && error.message ? error.message : 'Could not start authenticator verification.');
    } finally {
      select.disabled = false;
      button.disabled = false;
    }
  });

  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const code = codeInput.value.replace(/\s/g, '');
    if (!/^\d{6}$/.test(code) || !factorId) {
      show('Enter a valid six-digit code.');
      return;
    }
    button.disabled = true;
    button.textContent = 'Checking…';
    try {
      if (mode === 'enrol') {
        const challenge = await sb.auth.mfa.challenge({ factorId });
        if (challenge.error) throw challenge.error;
        challengeId = challenge.data.id;
      }
      const verified = await sb.auth.mfa.verify({ factorId, challengeId, code });
      if (verified.error) throw verified.error;
      const level = await assurance();
      if (level.currentLevel !== 'aal2') throw new Error('The second factor was not confirmed. Please try again.');
      show('Verification successful. Redirecting securely…', true);
      goNext();
    } catch (error) {
      show(error && error.message ? error.message : 'Verification failed. Check the code and try again.');
      codeInput.value = '';
      codeInput.focus();
      button.disabled = false;
      button.textContent = 'Verify and continue';
    }
  });

  begin().catch((error) => {
    show(error && error.message ? error.message : 'Could not start secure verification. Please reload and try again.');
    button.disabled = true;
  });
})();
