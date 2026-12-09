(function () {
  'use strict';
  const page = document.body.getAttribute('data-club-page');
  const $ = (id) => document.getElementById(id);
  const message = $('club-message');
  const BUCKET = (window.CE && window.CE.BUCKET) || 'event-posters';
  function show(text, kind) {
    if (!message) return;
    message.hidden = false;
    message.className = 'notice ' + (kind || '');
    message.textContent = text;
  }
  let invitationToken = '';
  function tokenFromUrl() {
    if (!invitationToken) invitationToken = new URLSearchParams(location.search).get('token') || '';
    return invitationToken;
  }
  async function completeInvitation() {
    const { data, error } = await sb.functions.invoke('club-account', { body: { action: 'accept', token: tokenFromUrl() } });
    if (error || !data || data.accepted !== true) {
      let detail = data && data.error;
      if (!detail && error && error.context && typeof error.context.clone === 'function') {
        try { const payload = await error.context.clone().json(); detail = payload && payload.error; } catch (_) {}
      }
      throw new Error(detail || 'Invitation could not be accepted. Confirm the email address and try again.');
    }
    show('Invitation accepted. Your club account is active.', 'success');
    location.replace('dashboard.html');
  }

  async function initLogin() {
    const { data: sessionData } = await sb.auth.getSession();
    if (sessionData.session) { location.replace('dashboard.html'); return; }
    $('club-login-form').addEventListener('submit', async (event) => {
      event.preventDefault();
      const button = $('club-login-button');
      button.disabled = true; button.textContent = 'Signing in…';
      try {
        const email = $('club-email').value.trim().toLowerCase();
        const password = $('club-password').value;
        const { error } = await sb.auth.signInWithPassword({ email, password });
        if (error) throw new Error('Email or password is incorrect. If you have not accepted an invitation yet, open the invitation link first.');
        location.replace('dashboard.html');
      } catch (error) {
        show(error.message || 'Could not sign in. Please try again.', 'warn');
      } finally { button.disabled = false; button.textContent = 'Sign in'; }
    });
  }

  async function initAccept() {
    const token = tokenFromUrl();
    if (!/^[a-f0-9]{64}$/.test(token)) { show('This invitation link is invalid or incomplete.', 'warn'); $('club-accept-form').hidden = true; return; }

    // Keep the one-time token only in memory; remove it from browser history and
    // the address bar before any external resource or user navigation can see it.
    // Supabase email confirmation returns tokens in the URL fragment. The shared
    // client intentionally disables automatic URL detection, so read them before
    // clearing the one-time invitation token and Auth tokens from browser history.
    const hash = new URLSearchParams(location.hash.replace(/^#/, ''));
    const accessToken = hash.get('access_token');
    const refreshToken = hash.get('refresh_token');
    history.replaceState(null, '', location.pathname);
    if (accessToken && refreshToken) {
      const { error } = await sb.auth.setSession({ access_token: accessToken, refresh_token: refreshToken });
      if (error) { show('Email confirmation succeeded but the session could not be opened. Please sign in and reopen this invitation.', 'warn'); }
      else {
        try { await completeInvitation(); } catch (error) { show(error.message || 'Invitation could not be accepted.', 'warn'); }
        return;
      }
    }

    const { data: current } = await sb.auth.getSession();
    if (current.session) {
      try { await completeInvitation(); } catch (error) { show(error.message || 'Invitation could not be accepted.', 'warn'); }
      $('club-accept-form').hidden = true;
      return;
    }

    $('club-accept-form').addEventListener('submit', async (event) => {
      event.preventDefault();
      const button = $('club-accept-button');
      const email = $('club-email').value.trim().toLowerCase();
      const password = $('club-password').value;
      button.disabled = true; button.textContent = 'Checking invitation…';
      try {
        const signIn = await sb.auth.signInWithPassword({ email, password });
        if (!signIn.error) {
          await completeInvitation();
          return;
        }
        const signUp = await sb.auth.signUp({
          email, password,
          options: { emailRedirectTo: location.origin + location.pathname + '?token=' + encodeURIComponent(tokenFromUrl()) }
        });
        if (signUp.error) {
          throw new Error(/already registered|already been registered|user exists/i.test(signUp.error.message || '')
            ? 'This email already has a Hapn account. Use its correct password, then reopen this invitation.'
            : 'Could not create the account. Check the email and password, then retry.');
        }
        if (signUp.data.session) {
          await completeInvitation();
        } else {
          show('Account created. Check your inbox and confirm your email. The confirmation link will return here and activate your club access.', 'success');
          button.textContent = 'Verification email sent';
        }
      } catch (error) {
        show(error.message || 'Could not accept the invitation.', 'warn');
      } finally {
        if (button.textContent !== 'Verification email sent') {
          button.disabled = false; button.textContent = 'Create account / Sign in and accept';
        }
      }
    });
  }

  let clubs = [];
  let selectedClub = null;
  let editingEvent = null;
  async function loadEvents() {
    const list = $('club-events-list');
    list.textContent = 'Loading events…';
    const { data, error } = await sb.from('events')
      .select('id,title,date,time,venue,organizer,category,poster_url,description,registration_link,club_review_status,is_published,created_at')
      .eq('club_id', selectedClub.club_id)
      .order('created_at', { ascending: false });
    if (error) { list.textContent = 'Could not load this club\'s events. Refresh and try again.'; return; }
    list.replaceChildren();
    if (!data || !data.length) { list.textContent = 'No events yet. Submit your first event above.'; return; }
    data.forEach((ev) => {
      const item = document.createElement('article'); item.className = 'card';
      const title = document.createElement('h3'); title.textContent = ev.title || 'Untitled event';
      const status = ev.club_review_status === 'approved' && ev.is_published
        ? 'Approved and published'
        : ev.club_review_status === 'rejected' ? 'Rejected — edit and resubmit' : 'Waiting for College Admin approval';
      const meta = document.createElement('p'); meta.className = 'hint';
      meta.textContent = (ev.date || 'Date not set') + ' · ' + status;
      const edit = document.createElement('button'); edit.type = 'button'; edit.className = 'btn btn-outline';
      edit.textContent = 'Edit and resubmit';
      edit.addEventListener('click', () => {
        editingEvent = ev;
        $('club-event-id').value = ev.id;
        $('club-event-title').value = ev.title || '';
        $('club-event-date').value = ev.date || '';
        $('club-event-time').value = ev.time || '';
        $('club-event-venue').value = ev.venue || '';
        $('club-event-organizer').value = ev.organizer || '';
        $('club-event-poster').value = '';
        $('club-event-description').value = ev.description || '';
        $('club-event-link').value = ev.registration_link || '';
        $('club-form-title').textContent = 'Edit event and resubmit';
        $('club-event-save').textContent = 'Resubmit for approval';
        $('club-event-title').focus();
      });
      item.append(title, meta, edit); list.append(item);
    });
  }

  async function saveEvent(event) {
    event.preventDefault();
    const button = $('club-event-save');
    button.disabled = true; button.textContent = 'Submitting…';
    let uploadedPath = null;
    try {
      const title = $('club-event-title').value.trim();
      const link = $('club-event-link').value.trim();
      if (!title) throw new Error('Enter an event name.');
      if (link && !/^https:\/\//i.test(link)) throw new Error('Registration link must start with https://.');
      const file = $('club-event-poster').files[0] || null;
      if (file && !['image/jpeg','image/png','image/webp'].includes(file.type)) throw new Error('Poster must be JPG, PNG or WebP.');
      if (file && file.size > 5 * 1024 * 1024) throw new Error('Poster must be smaller than 5 MB.');
      let posterUrl = editingEvent && editingEvent.poster_url ? editingEvent.poster_url : null;
      if (file) {
        const id = crypto.randomUUID();
        uploadedPath = selectedClub.college_id + '/' + selectedClub.club_id + '/' + id + '.' + ({'image/jpeg':'jpg','image/png':'png','image/webp':'webp'}[file.type]);
        const { error: uploadError } = await sb.storage.from(BUCKET).upload(uploadedPath, file, { contentType: file.type, cacheControl: '31536000', upsert: false });
        if (uploadError) throw uploadError;
        posterUrl = sb.storage.from(BUCKET).getPublicUrl(uploadedPath).data.publicUrl;
      }
      const payload = {
        title, date: $('club-event-date').value || null, time: $('club-event-time').value || null,
        venue: $('club-event-venue').value.trim() || null,
        organizer: $('club-event-organizer').value.trim() || selectedClub.club_name,
        description: $('club-event-description').value.trim() || null,
        short_description: null,
        registration_link: link || null, poster_url: posterUrl,
        category: editingEvent && editingEvent.category ? editingEvent.category : 'General',
        visibility_scope: 'college', college_id: selectedClub.college_id,
        club_id: selectedClub.club_id, is_published: false,
        club_review_status: 'pending', club_review_note: null
      };
      const result = editingEvent
        ? await sb.from('events').update(payload).eq('id', editingEvent.id).select('id')
        : await sb.from('events').insert(payload).select('id');
      if (result.error) throw result.error;
      if (!result.data || !result.data.length) throw new Error('Event was not saved. Your club may not have permission.');
      show('Event submitted for College Admin approval. It is not public yet.', 'success');
      resetEventForm(); await loadEvents();
    } catch (error) {
      if (uploadedPath) await sb.storage.from(BUCKET).remove([uploadedPath]).catch(() => {});
      show(error && error.message ? error.message : 'Could not submit this event.', 'warn');
    } finally { button.disabled = false; button.textContent = editingEvent ? 'Resubmit for approval' : 'Submit for approval'; }
  }

  function resetEventForm() {
    $('club-event-form').reset();
    const picker = $('club-account-picker');
    if (picker && selectedClub) picker.value = selectedClub.club_id;
    $('club-event-id').value = '';
    $('club-form-title').textContent = 'Add an event';
    $('club-event-save').textContent = 'Submit for approval';
    editingEvent = null;
  }

  async function initDashboard() {
    const { data: authData, error: authError } = await sb.auth.getUser();
    if (authError || !authData.user) { location.replace('index.html'); return; }
    $('club-user-email').textContent = authData.user.email || '';
    $('club-logout').addEventListener('click', async () => { await sb.auth.signOut(); location.replace('index.html'); });
    const { data, error } = await sb.rpc('my_club_accounts');
    if (error || !Array.isArray(data) || !data.length) {
      show('This account has no active club access. Ask your College Admin to send a new invitation.', 'warn');
      return;
    }
    clubs = data;
    const picker = document.createElement('div'); picker.className = 'field';
    const label = document.createElement('label'); label.textContent = 'Manage club';
    const select = document.createElement('select'); select.id = 'club-account-picker';
    clubs.forEach((club) => {
      const option = document.createElement('option'); option.value = club.club_id; option.textContent = club.club_name; select.append(option);
    });
    label.append(select); $('club-event-form').prepend(picker); picker.append(label);
    selectedClub = clubs[0];
    select.addEventListener('change', async () => {
      selectedClub = clubs.find((club) => club.club_id === select.value) || clubs[0];
      resetEventForm(); await loadEvents();
    });
    $('club-event-form').addEventListener('submit', saveEvent);
    $('club-event-reset').addEventListener('click', resetEventForm);
    await loadEvents();
  }

  document.addEventListener('DOMContentLoaded', async () => {
    if (!window.sb) { show('Hapn could not connect to Supabase. Please refresh.', 'warn'); return; }
    if (page === 'login') await initLogin();
    else if (page === 'accept') await initAccept();
    else if (page === 'dashboard') await initDashboard();
  });
})();