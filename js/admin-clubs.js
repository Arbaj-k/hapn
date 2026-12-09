(function () {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const form = $('club-form');
  const notice = $('clubs-notice');
  const list = $('clubs-list');
  let currentUser = null;
  let currentCollegeId = null;
  let isCollegeAdmin = false;

  function show(message, kind) {
    notice.hidden = false;
    notice.className = 'notice ' + (kind || '');
    notice.textContent = message;
  }
  function reset() {
    form.reset();
    $('club-id').value = '';
    $('club-category').value = 'General';
    $('club-status').value = 'pending';
    $('club-form-title').textContent = 'Add a club';
    $('club-save').textContent = 'Save club';
  }
  async function loadClubs() {
    list.textContent = 'Loading clubs…';
    const { data, error } = await sb.from('clubs')
      .select('id,name,slug,description,category,logo_url,status,created_at')
      .eq('college_id', currentCollegeId)
      .order('created_at', { ascending: false });
    if (error) {
      list.textContent = 'Could not load clubs. Refresh and try again.';
      show('Club data is unavailable. Your permissions have not been changed.', 'warn');
      return;
    }
    list.replaceChildren();
    if (!data || !data.length) {
      const empty = document.createElement('p');
      empty.className = 'muted'; empty.textContent = 'No clubs yet. Add the first club above.';
      list.append(empty); return;
    }
    data.forEach((club) => {
      const article = document.createElement('article');
      article.className = 'card';
      const heading = document.createElement('h3'); heading.textContent = club.name;
      const meta = document.createElement('p'); meta.className = 'hint';
      meta.textContent = club.category + ' · ' + club.status + ' · /clubs/' + club.slug;
      const desc = document.createElement('p'); desc.textContent = club.description || 'No description yet.';
      const actions = document.createElement('div'); actions.className = 'row-actions';
      const edit = document.createElement('button'); edit.type = 'button'; edit.className = 'btn btn-outline'; edit.textContent = 'Edit';
      edit.addEventListener('click', () => {
        $('club-id').value = club.id; $('club-name').value = club.name; $('club-slug').value = club.slug;
        $('club-category').value = club.category; $('club-logo').value = club.logo_url || '';
        $('club-description').value = club.description || ''; $('club-status').value = club.status;
        $('club-form-title').textContent = 'Edit club'; $('club-save').textContent = 'Update club';
        $('club-name').focus();
      });
      const remove = document.createElement('button'); remove.type = 'button'; remove.className = 'btn btn-outline'; remove.textContent = 'Delete';
      remove.addEventListener('click', async () => {
        if (!window.confirm('Delete "' + club.name + '"? This also revokes its club login assignments.')) return;
        const { error: deleteError } = await sb.from('clubs').delete().eq('id', club.id);
        if (deleteError) { show('Could not delete this club. Check its status and try again.', 'warn'); return; }
        show('Club deleted.', 'success'); await loadClubs();
      });
      actions.append(edit, remove);
      article.append(heading, meta, desc, actions);
      if (isCollegeAdmin && club.status === 'approved') {
        const inviteForm = document.createElement('form');
        inviteForm.className = 'form-grid';
        inviteForm.style.marginTop = '1rem';
        const emailField = document.createElement('div'); emailField.className = 'field';
        const emailLabel = document.createElement('label'); emailLabel.textContent = 'Club login email';
        const emailInput = document.createElement('input'); emailInput.type = 'email'; emailInput.required = true;
        emailInput.maxLength = 254; emailInput.autocomplete = 'email';
        emailInput.placeholder = 'club.manager@example.com';
        emailInput.setAttribute('aria-label', 'Club login email for ' + club.name);
        emailLabel.append(emailInput); emailField.append(emailLabel);
        const inviteButton = document.createElement('button'); inviteButton.type = 'submit';
        inviteButton.className = 'btn btn-primary'; inviteButton.textContent = 'Send club invitation';
        inviteForm.append(emailField, inviteButton);
        inviteForm.addEventListener('submit', async (event) => {
          event.preventDefault();
          const email = emailInput.value.trim().toLowerCase();
          inviteButton.disabled = true; inviteButton.textContent = 'Sending…';
          try {
            const { data: result, error } = await sb.functions.invoke('club-account', {
              body: { action: 'invite', club_id: club.id, email }
            });
            if (error || !result || result.sent !== true) {
              let message = result && result.error;
              const context = error && error.context;
              if (!message && context && typeof context.clone === 'function') {
                try { const payload = await context.clone().json(); message = payload && payload.error; } catch (_) {}
              }
              throw new Error(message || 'Could not send the club invitation. Check your AAL2 session and email configuration.');
            }
            inviteForm.reset();
            show('Club invitation sent to ' + email + '. It expires in 7 days.', 'success');
          } catch (error) {
            show(error && error.message ? error.message : 'Could not send the club invitation.', 'warn');
          } finally { inviteButton.disabled = false; inviteButton.textContent = 'Send club invitation'; }
        });
        article.append(inviteForm);
      } else if (isCollegeAdmin) {
        const hint = document.createElement('p'); hint.className = 'hint';
        hint.textContent = 'Approve this club before sending its login invitation.';
        article.append(hint);
      }
      list.append(article);
    });
  }
  async function loadClubEventControls() {
    if (!isCollegeAdmin) return;
    const reviewList = $('club-event-review-list');
    $('club-event-controls').hidden = false;
    reviewList.textContent = 'Loading pending events…';
    const { data: pending, error: pendingError } = await sb.from('events')
      .select('id,title,date,clubs(name)')
      .eq('club_review_status','pending').not('club_id','is',null)
      .order('created_at',{ascending:false});
    if (pendingError) {
      reviewList.textContent='Pending event approvals are unavailable until the club event migration is activated.';
      return;
    }
    reviewList.replaceChildren();
    if (!pending || !pending.length) { reviewList.textContent='No club events are waiting for approval.'; return; }
    pending.forEach((event) => {
      const item=document.createElement('article'); item.className='card';
      const title=document.createElement('h3'); title.textContent=event.title || 'Untitled event';
      const meta=document.createElement('p'); meta.className='hint';
      meta.textContent=(event.clubs && event.clubs.name ? event.clubs.name : 'Club') + ' · ' + (event.date || 'Date not set');
      const actions=document.createElement('div'); actions.className='row-actions';
      [['Approve',true,'btn btn-primary'],['Reject',false,'btn btn-outline']].forEach(([textValue,approved,cls]) => {
        const button=document.createElement('button'); button.type='button'; button.className=cls; button.textContent=textValue;
        button.addEventListener('click',async()=>{
          button.disabled=true;
          const { error }=await sb.rpc('review_club_event',{p_event_id:event.id,p_approved:approved,p_note:null});
          if(error){button.disabled=false;show('Could not review this event. Check your AAL2 session.', 'warn');return;}
          show(approved?'Club event approved and published.':'Club event rejected.', 'success');
          await loadClubEventControls();
        });
        actions.append(button);
      });
      item.append(title,meta,actions); reviewList.append(item);
    });
  }

  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const id = $('club-id').value;
    const payload = {
      name: $('club-name').value.trim(),
      slug: $('club-slug').value.trim().toLowerCase(),
      category: $('club-category').value.trim(),
      logo_url: $('club-logo').value.trim() || null,
      description: $('club-description').value.trim(),
      status: $('club-status').value
    };
    if (!payload.name || !payload.slug || !payload.category) { show('Complete the required fields.', 'warn'); return; }
    $('club-save').disabled = true;
    try {
      const result = id
        ? await sb.from('clubs').update(payload).eq('id', id)
        : await sb.from('clubs').insert({ ...payload, created_by: currentUser.id, college_id: currentCollegeId });
      if (result.error) throw result.error;
      show(id ? 'Club updated.' : 'Club created.', 'success'); reset(); await loadClubs();
    } catch (error) {
      show(error && error.code === '23505' ? 'This club URL slug is already in use in your college.' : 'Could not save the club. Check the details and your access, then try again.', 'warn');
    } finally { $('club-save').disabled = false; }
  });
  $('club-reset').addEventListener('click', reset);
  async function loadStaffManagement() {
    const staffList = $('college-staff-list');
    const inviteList = $('staff-invitations-list');
    const { data, error } = await sb.rpc('list_college_staff_management');
    if (error || !data) {
      staffList.textContent = 'Staff access details are unavailable.';
      inviteList.textContent = 'Invitation details are unavailable.';
      return;
    }
    staffList.replaceChildren();
    const staff = Array.isArray(data.staff) ? data.staff : [];
    if (!staff.length) {
      const empty = document.createElement('p'); empty.className = 'muted';
      empty.textContent = 'No staff members have accepted an invitation yet.'; staffList.append(empty);
    }
    staff.forEach((person) => {
      const item = document.createElement('article'); item.className = 'card';
      const title = document.createElement('h3'); title.textContent = person.email || 'Hapn staff member';
      const meta = document.createElement('p'); meta.className = 'hint';
      meta.textContent = person.status + ' · Clubs management';
      const actions = document.createElement('div'); actions.className = 'row-actions';
      if (person.status !== 'revoked') {
        const toggle = document.createElement('button'); toggle.type = 'button'; toggle.className = 'btn btn-outline';
        toggle.textContent = person.status === 'active' ? 'Suspend access' : 'Reactivate access';
        toggle.addEventListener('click', () => updateStaffStatus(person.id, person.status === 'active' ? 'suspended' : 'active'));
        actions.append(toggle);
        const revoke = document.createElement('button'); revoke.type = 'button'; revoke.className = 'btn btn-outline';
        revoke.textContent = 'Revoke permanently';
        revoke.addEventListener('click', () => {
          if (window.confirm('Permanently revoke Clubs access for ' + (person.email || 'this staff member') + '?')) updateStaffStatus(person.id, 'revoked');
        });
        actions.append(revoke);
      }
      item.append(title, meta, actions); staffList.append(item);
    });

    inviteList.replaceChildren();
    const invites = Array.isArray(data.invitations) ? data.invitations : [];
    if (!invites.length) {
      const empty = document.createElement('p'); empty.className = 'muted';
      empty.textContent = 'No recent invitations.'; inviteList.append(empty);
    }
    invites.forEach((invite) => {
      const item = document.createElement('article'); item.className = 'card';
      const title = document.createElement('h3'); title.textContent = invite.email;
      const meta = document.createElement('p'); meta.className = 'hint';
      meta.textContent = invite.status + (invite.status === 'pending' && invite.expires_at ? ' · Expires ' + new Date(invite.expires_at).toLocaleString() : '');
      const actions = document.createElement('div'); actions.className = 'row-actions';
      if (invite.status === 'pending') {
        const revoke = document.createElement('button'); revoke.type = 'button'; revoke.className = 'btn btn-outline';
        revoke.textContent = 'Cancel invitation';
        revoke.addEventListener('click', async () => {
          if (!window.confirm('Cancel the invitation for ' + invite.email + '?')) return;
          const { data: revokeData, error: revokeError } = await sb.functions.invoke('college-staff', { body: { action: 'revoke_invitation', invitation_id: invite.id } });
          if (revokeError || !revokeData || revokeData.revoked !== true) { show(await staffFunctionErrorMessage(revokeError, revokeData), 'warn'); return; }
          show('Invitation cancelled.', 'success'); await loadStaffManagement();
        });
        actions.append(revoke);
      }
      item.append(title, meta, actions); inviteList.append(item);
    });
  }

  async function updateStaffStatus(id, status) {
    const { error } = await sb.functions.invoke('college-staff', { body: { action: 'set_status', staff_id: id, status } });
    if (error) { show('Could not update staff access. Refresh and try again.', 'warn'); return; }
    show(status === 'revoked' ? 'Staff access permanently revoked.' : 'Staff access updated.', 'success');
    await loadStaffManagement();
  }

  async function staffFunctionErrorMessage(error, data) {
    if (data && typeof data.error === 'string' && data.error.trim()) return data.error.trim();
    const response = error && error.context;
    if (response && typeof response.clone === 'function') {
      try {
        const payload = await response.clone().json();
        if (payload && typeof payload.error === 'string' && payload.error.trim()) return payload.error.trim();
      } catch (_) { /* The response may not contain JSON. */ }
      if (response.status) return 'Invitation request failed (HTTP ' + response.status + '). Please retry or contact Hapn support.';
    }
    const message = error && typeof error.message === 'string' ? error.message : '';
    if (/fetch|network|failed to send/i.test(message)) return 'Hapn could not reach the invitation service. Check your connection and retry.';
    return message && message.length <= 180 ? message : 'Invitation request failed. Please retry or contact Hapn support.';
  }

  $('staff-invite-form').addEventListener('submit', async (event) => {
    event.preventDefault();
    const email = $('staff-invite-email').value.trim().toLowerCase();
    const button = $('staff-invite-submit');
    if (!email) return;
    button.disabled = true; button.textContent = 'Sending…';
    try {
      const { data, error } = await sb.functions.invoke('college-staff', { body: { action: 'invite', email } });
      if (error || !data || data.sent !== true) throw error || new Error('Invitation was not sent');
      $('staff-invite-form').reset();
      show('Invitation sent. It expires in 7 days and can be accepted once by the matching verified account.', 'success');
      await loadStaffManagement();
    } catch (error) {
      show(await staffFunctionErrorMessage(error), 'warn');
    } finally { button.disabled = false; button.textContent = 'Send invitation'; }
  });

  document.addEventListener('DOMContentLoaded', async () => {
    const { data: authData, error: authError } = await sb.auth.getUser();
    if (authError || !authData.user) { location.replace('login.html'); return; }
    currentUser = authData.user;
    const profile = await CE.auth.getProfile(currentUser.id).catch(() => null);
    if (!profile || profile.is_active !== true) {
      $('gate').hidden = false;
      $('gate').textContent = 'An active Hapn account is required.';
      return;
    }

    if (profile.role === 'college_admin') {
      isCollegeAdmin = true;
      currentUser = await CE.auth.requireAdmin();
      if (!currentUser) return;
      const collegeResult = await sb.rpc('current_college_id');
      if (collegeResult.error || !collegeResult.data) {
        show('Your assigned college could not be verified. Club management is unavailable.', 'warn');
        $('gate').hidden = true; $('admin-content').hidden = false; form.hidden = true; return;
      }
      currentCollegeId = collegeResult.data;
      await loadStaffManagement();
    } else {
      const { data: assurance, error: assuranceError } = await sb.auth.mfa.getAuthenticatorAssuranceLevel();
      if (assuranceError || assurance.currentLevel !== 'aal2') {
        $('gate').textContent = 'Two-step verification (MFA) is required before delegated staff can manage Clubs. Sign in with an AAL2 session after enabling MFA.';
        return;
      }
      const { data: staffContext, error: staffError } = await sb.rpc('current_college_staff_clubs_context');
      if (staffError || !staffContext || !staffContext.college_id) {
        $('gate').textContent = 'You do not have active Clubs management access for a college.';
        return;
      }
      currentCollegeId = staffContext.college_id;
      $('staff-management').hidden = true;
      const email = $('admin-email'); if (email) email.textContent = currentUser.email || '';
      document.querySelectorAll('.brand, .back-link, a[href="dashboard.html"]').forEach((link) => { link.href = '../index.html'; });
      const logout = $('logout-btn');
      const signOutStaff = async () => { await sb.auth.signOut(); location.replace('../index.html'); };
      if (logout) logout.addEventListener('click', signOutStaff);
      let idleTimer = null;
      const refreshIdleTimer = () => {
        if (idleTimer) clearTimeout(idleTimer);
        idleTimer = setTimeout(signOutStaff, 15 * 60 * 1000);
      };
      ['pointerdown','keydown','scroll','touchstart'].forEach((eventName) => document.addEventListener(eventName, refreshIdleTimer, { passive: true }));
      document.addEventListener('visibilitychange', () => { if (!document.hidden) refreshIdleTimer(); });
      refreshIdleTimer();
    }

    $('gate').hidden = true; $('admin-content').hidden = false;
    await loadClubs();
    await loadClubEventControls();
  });
})();