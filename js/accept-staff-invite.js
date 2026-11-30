(function () {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const token = new URLSearchParams(location.search).get('token') || '';
  const button = $('accept-invite');
  function show(message, kind) {
    const node = $('invite-message');
    node.hidden = false;
    node.className = 'notice ' + (kind || '');
    node.textContent = message;
  }
  button.addEventListener('click', async () => {
    if (button.dataset.accepted === 'true') { location.replace('/admin/mfa.html?next=' + encodeURIComponent('/admin/clubs.html')); return; }
    button.disabled = true;
    button.textContent = 'Checking…';
    try {
      if (!/^[a-f0-9]{64}$/.test(token)) throw new Error('This invitation link is invalid or incomplete.');
      const { data: sessionData, error: sessionError } = await sb.auth.getSession();
      if (sessionError || !sessionData.session) {
        $('invite-email-help').hidden = false;
        show('Please sign in to Hapn with the exact verified email address that received this invitation, then return and try again.', 'warn');
        button.disabled = false; button.textContent = 'Check sign-in and accept';
        return;
      }
      const { data: userData, error: userError } = await sb.auth.getUser();
      if (userError || !userData.user) throw new Error('Your Hapn session could not be verified. Sign in again.');
      const { data, error } = await sb.functions.invoke('college-staff', { body: { action: 'accept', token } });
      if (error || !data || data.accepted !== true) throw new Error(data && data.error ? data.error : 'This invitation could not be accepted.');
      show('Invitation accepted. Your Clubs management access is now active for the invited college.', 'success');
      $('invite-description').textContent = 'One more security step is required before you can manage Clubs.';
      button.dataset.accepted = 'true';
      button.textContent = 'Continue to two-step verification';
      button.disabled = false;
    } catch (error) {
      show(error && error.message ? error.message : 'Could not accept this invitation. Please try again.', 'warn');
      button.disabled = false;
      button.textContent = 'Try again';
    }
  });
})();
