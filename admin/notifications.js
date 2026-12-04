(function () {
  'use strict';

  const $ = (id) => document.getElementById(id);
  const FUNCTION_NAME = 'send-event-push';

  function notice(message, kind) {
    const el = $('notice');
    if (!el) return;
    el.hidden = false;
    el.className = 'notice notice-' + (kind || 'success');
    el.textContent = message;
  }

  function safeErrorMessage(error) {
    if (!error) return '';
    return String(error.message || error.error_description || error.error || '').slice(0, 240);
  }

  async function responseError(error) {
    const context = error && error.context;
    if (context && typeof context.clone === 'function') {
      try {
        const payload = await context.clone().json();
        if (payload && typeof payload.error === 'string') return payload.error;
        if (payload && typeof payload.message === 'string') return payload.message;
      } catch (_) { /* The response may not contain JSON. */ }
      if (context.status) return 'Notification service returned HTTP ' + context.status + '.';
    }
    return safeErrorMessage(error);
  }

  async function start() {
    const gate = $('gate');
    try {
      if (!window.sb || !window.sb.auth || !window.sb.functions) {
        throw new Error('Hapn could not connect to Supabase. Refresh the page and try again.');
      }

      const { data: sessionData, error: sessionError } = await window.sb.auth.getSession();
      if (sessionError) throw sessionError;
      const session = sessionData && sessionData.session;
      if (!session || !session.user) {
        location.replace('/admin/super-admin-login.html');
        return;
      }

      const { data: userData, error: userError } = await window.sb.auth.getUser();
      if (userError || !userData || !userData.user) {
        location.replace('/admin/super-admin-login.html');
        return;
      }

      const { data: profile, error: profileError } = await window.sb
        .from('profiles')
        .select('role,is_active,college_id')
        .eq('user_id', userData.user.id)
        .maybeSingle();
      if (profileError) throw new Error('Could not verify admin permissions (' + profileError.code + ').');

      const isSuper = !!profile && profile.role === 'super_admin' && profile.is_active === true;
      let assignedCollege = null;
      if (profile && profile.role === 'college_admin' && profile.is_active === true && profile.college_id) {
        const { data: currentCollege, error: collegeAccessError } = await window.sb.rpc('current_college_id');
        if (collegeAccessError) throw new Error('Could not verify your assigned college.');
        if (currentCollege === profile.college_id) assignedCollege = profile.college_id;
      }

      let isLegacyAdmin = false;
      if (!profile) {
        const { data: legacyAdmin, error: legacyError } = await window.sb
          .from('admins').select('user_id').eq('user_id', userData.user.id).eq('role', 'admin').maybeSingle();
        if (legacyError) throw new Error('Could not verify legacy admin access.');
        isLegacyAdmin = !!legacyAdmin;
      }

      if (!isSuper && !assignedCollege && !isLegacyAdmin) {
        if (gate) gate.textContent = 'Access denied. Active admin permission is required.';
        return;
      }

      let mfaRequired = true;
      if (assignedCollege) {
        const policy = await window.sb.rpc('is_my_college_admin_mfa_required');
        if (policy.error || typeof policy.data !== 'boolean') throw new Error('Could not verify your college MFA policy.');
        mfaRequired = policy.data;
      }
      if (mfaRequired) {
        const { data: assurance, error: assuranceError } = await window.sb.auth.mfa.getAuthenticatorAssuranceLevel();
        if (assuranceError) throw new Error('Could not verify your two-step security status.');
        if (assurance.currentLevel !== 'aal2') {
          location.replace('/admin/mfa.html?next=' + encodeURIComponent(location.pathname + location.search));
          return;
        }
      }

      if (gate) gate.hidden = true;
      $('admin-content').hidden = false;
      $('admin-email').textContent = userData.user.email || '';

      const audience = $('broadcast-audience');
      const collegeField = $('college-field');
      const college = $('broadcast-college');
      const form = $('broadcast-form');
      const button = $('send-broadcast');

      if (!isSuper) {
        audience.value = 'college';
        audience.disabled = true;
        collegeField.hidden = false;
        college.required = true;
      }

      audience.addEventListener('change', () => {
        const showCollege = audience.value === 'college';
        collegeField.hidden = !showCollege;
        college.required = showCollege;
      });

      try {
        const { data, error } = await window.sb.from('colleges')
          .select('id,name').eq('is_active', true).order('name');
        if (error) throw error;
        (data || []).filter((item) => !assignedCollege || item.id === assignedCollege).forEach((item) => {
          const option = document.createElement('option');
          option.value = item.id;
          option.textContent = item.name;
          college.appendChild(option);
        });
        if (assignedCollege) {
          college.value = assignedCollege;
          college.disabled = true;
        }
      } catch (error) {
        console.warn('[admin-notifications] college list unavailable:', error.code || 'unknown');
        notice('Could not load the college list. Refresh this page before sending.', 'error');
        button.disabled = true;
        return;
      }

      const testFcmButton = $('test-fcm-push');
      if (testFcmButton) {
        testFcmButton.addEventListener('click', async () => {
          if (testFcmButton.disabled) return;
          testFcmButton.disabled = true;
          const originalText = testFcmButton.textContent;
          testFcmButton.textContent = 'Sending test…';
          notice('Sending a private FCM test to your signed-in admin account…', 'info');
          try {
            const { data: currentSessionData, error: currentSessionError } = await window.sb.auth.getSession();
            if (currentSessionError) throw currentSessionError;
            const currentSession = currentSessionData && currentSessionData.session;
            if (!currentSession || !currentSession.access_token) {
              throw new Error('Your admin session has expired. Please sign in again.');
            }
            const { data, error } = await window.sb.functions.invoke('fcm-notifications', {
              body: { action: 'test' },
              headers: { Authorization: 'Bearer ' + currentSession.access_token }
            });
            if (error) {
              const detail = await responseError(error);
              throw new Error(detail || 'Firebase test notification could not be sent.');
            }
            if (!data || !data.success) throw new Error((data && data.error) || 'Firebase test failed.');
            if (!data.sent) {
              notice(data.message || 'No FCM device is registered for this admin account yet. Open Hapn, enable notifications, then retry.', 'warn');
            } else {
              notice('Firebase accepted a test notification for this device. Check your phone/desktop notification centre; delivery also depends on browser and OS notification settings.', 'success');
            }
          } catch (error) {
            console.warn('[admin-notifications] FCM test failed:', safeErrorMessage(error));
            notice(safeErrorMessage(error) || 'Could not send the Firebase test notification.', 'error');
          } finally {
            testFcmButton.disabled = false;
            testFcmButton.textContent = originalText;
          }
        });
      }

      form.addEventListener('submit', async (event) => {
        event.preventDefault();
        const title = $('broadcast-title').value.trim();
        const message = $('broadcast-message').value.trim();
        const url = $('broadcast-url').value.trim() || '/';
        const selectedAudience = audience.value;
        const collegeId = college.value || null;

        if (!title || !message) {
          notice('Add a title and message before sending.', 'error');
          return;
        }
        if (!url.startsWith('/') || url.startsWith('//') || url.includes('\\') || /[\r\n]/.test(url)) {
          notice('Enter a valid Hapn path beginning with /.', 'error');
          return;
        }
        if (selectedAudience === 'college' && !collegeId) {
          notice('Choose a college for this audience.', 'error');
          return;
        }
        if (!window.confirm('Send this notification to ' +
          (selectedAudience === 'all' ? 'all opted-in Hapn users' : 'verified members of the selected college') + '?')) return;

        button.disabled = true;
        button.textContent = 'Sending…';
        notice('Sending notification securely…', 'info');
        try {
          const { data: latestSessionData, error: latestSessionError } = await window.sb.auth.getSession();
          if (latestSessionError) throw latestSessionError;
          const latestSession = latestSessionData && latestSessionData.session;
          if (!latestSession || !latestSession.access_token) {
            const authError = new Error('Your admin session has expired. Log out and sign in again.');
            authError.status = 401;
            throw authError;
          }

          const { data, error } = await window.sb.functions.invoke(FUNCTION_NAME, {
            body: {
              action: 'broadcast',
              title,
              message,
              audience: selectedAudience,
              collegeId: selectedAudience === 'college' ? collegeId : null,
              url
            },
            headers: { Authorization: 'Bearer ' + latestSession.access_token }
          });

          if (error) {
            const detail = await responseError(error);
            const status = error.context && error.context.status ? error.context.status : error.status;
            if (status === 401) throw Object.assign(new Error('Your admin session has expired. Log out and sign in again.'), { status });
            if (status === 403) throw Object.assign(new Error(detail || 'Your account does not have permission to send this notification.'), { status });
            throw new Error(detail || 'The notification service could not complete the request.');
          }

          if (!data || data.sent !== true) {
            notice((data && data.message) || 'No eligible recipients were found. No push was sent.', 'warn');
            return;
          }

          const count = Number.isFinite(data.recipients)
            ? data.recipients + ' college members'
            : 'all opted-in Hapn subscribers';
          const requestId = data.request_id ? ' Reference: ' + data.request_id : '';
          const pushId = data.id ? ' OneSignal ID: ' + data.id : '';
          notice('OneSignal accepted the notification for ' + count + '.' + requestId + pushId +
            ' Device delivery still depends on the recipient having an active push subscription.', 'success');
          form.reset();
          if (assignedCollege) {
            audience.value = 'college';
            college.value = assignedCollege;
          }
          audience.dispatchEvent(new Event('change'));
        } catch (error) {
          const status = error.status || (error.context && error.context.status);
          console.warn('[admin-notifications] broadcast failed:', status || error.code || 'unknown', safeErrorMessage(error));
          notice(safeErrorMessage(error) || 'Could not send the notification. Please try again.', 'error');
        } finally {
          button.disabled = false;
          button.textContent = 'Send notification';
        }
      });
    } catch (error) {
      console.error('[admin-notifications] page initialization failed:', error);
      if (gate) gate.textContent = safeErrorMessage(error) || 'Could not load the notifications page. Refresh and try again.';
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', start, { once: true });
  } else {
    start();
  }
})();
