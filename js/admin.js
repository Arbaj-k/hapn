/*
 * Admin dashboard and the add / edit event form.
 * Every write below (insert, update, delete, upload) is checked by the database:
 * Row Level Security refuses it unless the signed-in user is in the "admins" table.
 */
(function () {
  'use strict';

  const CE = window.CE;
  const page = document.body.getAttribute('data-page');

  const MAX_POSTER_BYTES = 5 * 1024 * 1024;
  const POSTER_TYPES = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };
  const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  const $ = (id) => document.getElementById(id);

  /* ---------- helpers ---------- */
  function friendlyError(err) {
    console.warn('[admin] operation failed:', err && (err.code || err.status) || 'unknown');
    const text = (err && err.message) || '';
    if (/two-step verification|aal2|multi.factor|mfa/i.test(text)) return 'Two-step verification is required by your college security settings. Complete MFA, then try publishing again.';
    if (/live (admin )?session|required session/i.test(text)) return 'Your admin session is no longer valid. Sign out, sign in again, and retry.';
    if (/active college admin|college admin access|required.*college/i.test(text)) return 'Your account must have an active College Admin role and an assigned active college.';
    if ((err && err.code === '42501') || /row-level security|permission denied/i.test(text)) return 'Hapn blocked this action because the current account or session does not have the required event permissions. Refresh your admin session and try again.';
    if (err && (err.status === 401 || /jwt|token/i.test(text))) return 'Your session has expired. Please log in again.';
    if (err && err.code === '23514') return 'Some values are not allowed (check the dates, category and Google Form link).';
    if (err && err.code === '23503') return 'This event has registration history and cannot be deleted. Unpublish it instead to preserve student records.';
    return text || 'Something went wrong. Please try again.';
  }

  /* Storage path of a poster that lives in our bucket, or null (e.g. for sample images). */
  function posterPath(url) {
    if (!url) return null;
    const marker = '/storage/v1/object/public/' + CE.BUCKET + '/';
    const i = url.indexOf(marker);
    return i === -1 ? null : decodeURIComponent(url.slice(i + marker.length).split('?')[0]);
  }

  async function removePoster(url) {
    const path = posterPath(url);
    if (!path) return;
    const { error } = await sb.storage.from(CE.BUCKET).remove([path]);
    if (error) console.warn('Could not remove old poster:', error.code || 'unknown');
  }

  function statusOf(ev) {
    if (ev.club_review_status === 'pending') return { key: 'draft', label: 'Awaiting approval' };
    if (ev.club_review_status === 'rejected') return { key: 'draft', label: 'Rejected' };
    if (!ev.is_published) return { key: 'draft', label: 'Draft' };
    return CE.eventStatus(ev) === 'past' ? { key: 'past', label: 'Past' } : (CE.eventStatus(ev) === 'ended' ? { key: 'past', label: 'Ended' } : { key: 'upcoming', label: 'Upcoming' });
  }

  /* =====================================================
     DASHBOARD
     ===================================================== */
  let events = [];
  let pendingDelete = null;

  function renderStats() {
    const today = CE.todayStr();
    $('stat-total').textContent = events.length;
    $('stat-upcoming').textContent = events.filter((e) => e.date >= today).length;
    $('stat-past').textContent = events.filter((e) => e.date < today).length;
  }

  function renderRows() {
    const body = $('events-body');
    if (!events.length) {
      body.innerHTML = '<tr><td class="table-empty" colspan="6">No events yet. Click “+ Add New Event” to publish your first one.</td></tr>';
      return;
    }
    body.innerHTML = events.map((ev) => {
      const s = statusOf(ev);
      return '<tr>' +
        '<td data-label="Poster"><img class="thumb poster-img" src="' + CE.esc(CE.posterSrc(ev.poster_url)) + '" alt="" loading="lazy"></td>' +
        '<td data-label="Event"><span class="event-name">' + CE.esc(ev.title) + '</span></td>' +
        '<td data-label="Date">' + CE.esc(CE.formatDate(ev.date)) + (ev.end_date ? ' – ' + CE.esc(CE.formatDate(ev.end_date)) : '') + '</td>' +
        '<td data-label="Category">' + CE.esc(ev.category) + '</td>' +
        '<td data-label="Status"><span class="status status-' + s.key + '">' + s.label + '</span></td>' +
        '<td data-label="Actions"><div class="row-actions">' +
          '<a class="btn btn-sm btn-outline" href="add-event.html?id=' + encodeURIComponent(ev.id) + '">Edit</a>' +
          '<button type="button" class="btn btn-sm btn-danger-outline" data-delete="' + CE.esc(ev.id) + '">Delete</button>' +
        '</div></td>' +
      '</tr>';
    }).join('');
  }

  async function loadDashboardFests() {
    const list = $('dashboard-fests');
    if (!list) return;
    if (CE.currentProfile && CE.currentProfile.role === 'student') {
      const section = list.closest('section');
      if (section) section.hidden = true;
      return;
    }
    const collegeId = CE.currentProfile && CE.currentProfile.college_id;
    if (!collegeId) {
      list.innerHTML = '<p class="muted">Fest editing is available to an active College Admin account assigned to a college.</p>';
      return;
    }
    list.innerHTML = '<p class="muted">Loading fests…</p>';
    const { data, error } = await sb.from('fests')
      .select('id,title,college_name,start_date,end_date,is_published,created_at')
      .eq('college_id', collegeId)
      .order('created_at', { ascending: false });
    if (error) {
      list.innerHTML = '<p class="error-text">Could not load fests. Please refresh or check your admin access.</p>';
      console.warn('[admin] fest list load failed:', error.code || 'unknown');
      return;
    }
    if (!data || !data.length) {
      list.innerHTML = '<p class="muted">No fests yet. Use “Create Fest” to add one.</p>';
      return;
    }
    list.innerHTML = data.map((fest) =>
      '<article class="activity-manager-item"><div class="activity-manager-copy">' +
      '<h3>' + CE.esc(fest.title) + '</h3>' +
      '<p>' + CE.esc(fest.college_name || '') + ' · ' +
      CE.esc(fest.start_date ? CE.formatDate(fest.start_date) : 'Date not set') +
      (fest.end_date ? ' – ' + CE.esc(CE.formatDate(fest.end_date)) : '') +
      ' · ' + (fest.is_published ? 'Published' : 'Draft') + '</p>' +
      '<div class="form-actions"><a class="btn btn-outline btn-sm" href="manage-fest-activities.html?id=' +
      encodeURIComponent(fest.id) + '">Edit fest</a>' +
      '<a class="btn btn-outline btn-sm" href="../fest/?id=' +
      encodeURIComponent(fest.id) + '" target="_blank" rel="noopener">View page</a></div>' +
      '</div></article>'
    ).join('');
  }

  async function loadEvents() {
    const { data, error } = await sb.from('events')
      .select('id,title,poster_url,date,time,end_date,end_time,category,is_published,club_id,club_review_status')
      .order('date', { ascending: false });
    if (error) {
      CE.showNotice($('dash-error'), friendlyError(error));
      return;
    }
    events = data || [];
    renderStats();
    renderRows();
  }

  async function confirmDelete() {
    if (!pendingDelete) return;
    const btn = $('confirm-delete');
    btn.disabled = true;
    btn.textContent = 'Deleting…';
    try {
      // .select() returns the deleted rows, so we can tell if the database really deleted something.
      const { data, error } = await sb.from('events').delete().eq('id', pendingDelete.id).select('id,poster_url');
      if (error) throw error;
      if (!data || !data.length) throw new Error('The event was not deleted. You may not have permission.');
      await removePoster(data[0].poster_url);
      $('delete-dialog').close();
      CE.toast('Event deleted successfully!');
      pendingDelete = null;
      await loadEvents();
    } catch (err) {
      $('delete-dialog').close();
      CE.toast(friendlyError(err), 'error');
    } finally {
      btn.disabled = false;
      btn.textContent = 'Delete';
    }
  }

  function initDashboard() {
    const dialog = $('delete-dialog');
    $('events-body').addEventListener('click', (e) => {
      const btn = e.target.closest('[data-delete]');
      if (!btn) return;
      pendingDelete = events.find((ev) => ev.id === btn.getAttribute('data-delete'));
      if (!pendingDelete) return;
      $('delete-title').textContent = pendingDelete.title;
      dialog.showModal();
    });
    $('cancel-delete').addEventListener('click', () => dialog.close());
    $('confirm-delete').addEventListener('click', confirmDelete);
    loadEvents();
    loadDashboardFests();
  }

  /* =====================================================
     ADD / EDIT EVENT FORM
     ===================================================== */
  let editing = null;   // the event being edited (null when adding)
  let attendanceRefreshTimer = null;
  let managedClubs = [];


  function selectedInternship() { return Array.from(document.querySelectorAll('input[name="event-category"]:checked')).some((el) => el.value.toLowerCase() === 'internship'); }

  function syncInternshipForm() {
    const internship = selectedInternship();
    const mode = $('registration_mode');
    const internalOption = mode.querySelector('option[value="internal"]');
    if (internalOption) internalOption.disabled = internship;
    if (internship && mode.value === 'internal') mode.value = 'external';
    $('deadline-label').textContent = internship ? 'Application Deadline' : 'Registration Deadline';
    $('deadline-hint').textContent = internship ? 'Optional. Applications close after this date.' : 'Optional. After this date the Register Now button is turned off.';
    $('registration_link').placeholder = internship ? 'https://company.com/careers/apply' : 'https://...';
    $('application-link-label').textContent = internship ? 'Application Link' : 'Registration Link';
    $('registration_link').required = internship;
    $('application-link-hint').textContent = internship
      ? 'Required. Students will be sent to this application form or careers page.'
      : 'Optional. Leave blank to publish without a registration button.';
    $('registration-mode-label').textContent = internship ? 'Application method' : 'Registration method';
    mode.options[0].textContent = internship ? 'External application link' : 'External link (Google Forms, etc.)';
    mode.options[1].textContent = internship ? 'Hapn registration unavailable for internships' : 'Register on Hapn (verified students)';
    $('registration_capacity').disabled = internship;
    $('internal_registration_deadline').disabled = internship;
    $('registration-roster-panel').hidden = internship || !editing || mode.value !== 'internal';
    $('attendance-panel').hidden = internship || !editing || mode.value !== 'internal' || (CE.currentProfile && CE.currentProfile.role === 'student');
  }

  function readForm() {
    const v = (id) => $(id).value.trim();
    return {
      title: v('title') || null,
      date: v('date') || null,
      time: v('time').slice(0, 5) || null,
      end_date: v('end_date') || null,
      end_time: v('end_time') || null,
      is_featured: $('is_featured').checked,
      is_pinned: $('is_pinned').checked,
      visibility_scope: $('visibility_scope').value === 'all' ? 'all' : 'college',
      venue: v('venue') || null,
      organizer: v('organizer') || null,
      category: Array.from(document.querySelectorAll('input[name="event-category"]:checked')).map((el) => el.value === 'Other' ? v('category_other') : el.value).filter(Boolean).join(', '),
      short_description: v('short_description') || null,
      description: v('description') || null,
      registration_deadline: v('registration_deadline') || null,
      registration_link: v('registration_link') ? CE.httpsUrl(v('registration_link')) : null,
      registration_mode: $('registration_mode').value === 'internal' ? 'internal' : 'external',
      registration_capacity: v('registration_capacity') ? Number(v('registration_capacity')) : null,
      internal_registration_deadline: v('internal_registration_deadline') ? new Date(v('internal_registration_deadline') + ':00+05:30').toISOString() : null,
      is_published: $('is_published').checked
    };
  }

  // Phase 8 registration columns are not present in every production schema yet.
  // Keep ordinary external-link event publishing working until that migration is activated.
  function isMissingRegistrationColumn(error) {
    if (!error || !['42703', 'PGRST204'].includes(error.code)) return false;
    const message = [error.message, error.details, error.hint]
      .filter(Boolean).join(' ');
    return /Could not find the ['"]?(registration_mode|registration_capacity|internal_registration_deadline)['"]? column/i.test(message) ||
      /column ['"]?(registration_mode|registration_capacity|internal_registration_deadline)['"]? .*does not exist/i.test(message);
  }

  function withoutPhase8RegistrationFields(payload) {
    const legacyPayload = Object.assign({}, payload);
    delete legacyPayload.registration_mode;
    delete legacyPayload.registration_capacity;
    delete legacyPayload.internal_registration_deadline;
    return legacyPayload;
  }

  async function persistEvent(payload, isEdit, eventId, registrationMode) {
    let result = isEdit
      ? await sb.from('events').update(payload).eq('id', eventId).select('id')
      : await sb.from('events').insert(payload).select('id').single();

    if (!result.error || !isMissingRegistrationColumn(result.error)) return result;
    if (registrationMode === 'internal') {
      throw new Error('Hapn registration is not enabled on this database yet. Choose External link to publish this event; internal registration will be available after the registration database update.');
    }

    // Retry only the legacy/external registration mode. Never silently discard
    // a requested internal-registration configuration.
    const legacyPayload = withoutPhase8RegistrationFields(payload);
    result = isEdit
      ? await sb.from('events').update(legacyPayload).eq('id', eventId).select('id')
      : await sb.from('events').insert(legacyPayload).select('id').single();
    return result;
  }

  function validate(values, file) {
    const internship = String(values.category || '').split(',').some((c) => c.trim().toLowerCase() === 'internship');
    if (internship && !values.registration_link) return 'Add an application link for this internship before publishing.';
    if (values.registration_link && !CE.httpsUrl(values.registration_link)) return 'Enter a valid ' + (internship ? 'application' : 'registration') + ' link starting with https://, or leave it blank.';
    if (values.end_date && values.date && values.end_date < values.date) return 'The end date cannot be before the start date.';
    if (values.date && values.end_date === values.date && values.end_time && values.time && values.end_time < values.time) return 'For an event ending on the same date, the end time cannot be before the start time.';
    if (values.registration_deadline && values.date && values.registration_deadline > values.date) return 'The ' + (internship ? 'application' : 'registration') + ' deadline cannot be after the event start date.';
    if (internship && values.registration_mode === 'internal') return 'Internships use an external application link, not Hapn registration.';
    if (values.registration_mode === 'internal' && !values.date) return 'Set the event start date before enabling Hapn registration.';
    if (values.registration_capacity !== null && (!Number.isInteger(values.registration_capacity) || values.registration_capacity < 1 || values.registration_capacity > 1000000)) return 'Enter a valid seat capacity, or leave it blank for unlimited seats.';
    if (values.internal_registration_deadline && Number.isNaN(Date.parse(values.internal_registration_deadline))) return 'Enter a valid Hapn registration closing time.';
    if (file) {
      if (!POSTER_TYPES[file.type]) return 'The poster must be a JPG, PNG or WebP image.';
      if (file.size > MAX_POSTER_BYTES) return 'The poster is too large. Please use an image under 5 MB.';
    }
    return '';
  }

  async function uploadPoster(file) {
    const id = (window.crypto && crypto.randomUUID) ? crypto.randomUUID() : String(Date.now()) + Math.random().toString(16).slice(2);
    const selectedClub = CE.currentProfile && CE.currentProfile.role === 'student'
      ? managedClubs.find((club) => club.club_id === $('club-event-id').value) : null;
    const collegeId = selectedClub ? selectedClub.college_id : (CE.currentProfile && CE.currentProfile.college_id);
    const folder = collegeId ? collegeId + '/' : '';
    const path = folder + id + '.' + POSTER_TYPES[file.type];   // extension comes from the verified type, not the file name
    const { error } = await sb.storage.from(CE.BUCKET).upload(path, file, { contentType: file.type, cacheControl: '31536000', upsert: false });
    if (error) throw error;
    const { data } = sb.storage.from(CE.BUCKET).getPublicUrl(path);
    return { path: path, url: data.publicUrl };
  }

  function fillForm(ev) {
    ['title', 'date', 'end_date', 'end_time', 'venue', 'organizer', 'short_description', 'description', 'registration_deadline', 'registration_link']
      .forEach((f) => { $(f).value = ev[f] || ''; });
    $('registration_mode').value = ev.registration_mode === 'internal' ? 'internal' : 'external';
    $('registration_capacity').value = ev.registration_capacity == null ? '' : String(ev.registration_capacity);
    if (ev.internal_registration_deadline) {
      const deadline = new Date(new Date(ev.internal_registration_deadline).getTime() + 330 * 60000);
      $('internal_registration_deadline').value = deadline.toISOString().slice(0, 16);
    } else $('internal_registration_deadline').value = '';
    const categories = String(ev.category || '').split(',').map((c) => c.trim()).filter(Boolean);
    document.querySelectorAll('input[name="event-category"]').forEach((el) => {
      const exact = categories.includes(el.value);
      const other = el.value === 'Other' && categories.some((c) => !CE.CATEGORIES.includes(c));
      el.checked = exact || other;
    });
    const otherValue = categories.find((c) => !CE.CATEGORIES.includes(c));
    $('category_other').value = otherValue || '';
    const otherSelected = document.querySelector('input[name="event-category"][value="Other"]').checked;
    $('category-other-wrap').hidden = !otherSelected;
    $('category-other-required').hidden = !otherSelected;
    $('time').value = (ev.time || '').slice(0, 5);
    $('is_published').checked = ev.is_published !== false;
    $('is_featured').checked = ev.is_featured === true;
    $('is_pinned').checked = ev.is_pinned === true;
    $('visibility_scope').value = ev.visibility_scope === 'all' ? 'all' : 'college';
    if (ev.poster_url) {
      $('poster-preview').src = CE.posterSrc(ev.poster_url);
      $('poster-preview').hidden = false;
    }
  }

  async function submitForm(e) {
    e.preventDefault();
    const errorBox = $('form-error');
    const button = $('submit-btn');
    errorBox.hidden = true;

    const values = readForm();
    const file = $('poster').files[0] || null;
    const problem = validate(values, file);
    if (problem) {
      CE.showNotice(errorBox, problem);
      errorBox.scrollIntoView({ behavior: 'smooth', block: 'center' });
      return;
    }

    button.disabled = true;
    button.textContent = editing ? 'Saving…' : 'Publishing…';
    let uploaded = null;

    try {
      const payload = Object.assign({}, values);
      const currentProfile = CE.currentProfile;
      if (!currentProfile || !['super_admin', 'college_admin', 'student'].includes(currentProfile.role)) {
        throw new Error('Your active Hapn profile could not be verified. Please sign in again.');
      }
      const isSuperAdmin = currentProfile.role === 'super_admin';
      const isClubLead = currentProfile.role === 'student';
      if (isClubLead) {
        const club = managedClubs.find((item) => item.club_id === $('club-event-id').value);
        if (!club) throw new Error('Choose a club you are an active lead of.');
        if (editing && editing.club_id !== club.club_id) throw new Error('You can only edit events belonging to your own club.');
        payload.club_id = club.club_id;
        payload.college_id = club.college_id;
        payload.is_published = club.direct_publish === true;
        payload.club_review_status = club.direct_publish === true ? 'approved' : 'pending';
        payload.is_featured = false;
        payload.is_pinned = false;
        payload.visibility_scope = 'college';
      } else {
        if (!isSuperAdmin && !currentProfile.college_id) {
          throw new Error('Your College Admin account must be assigned to an active college before uploading events.');
        }
        if (!editing) {
          payload.college_id = currentProfile.college_id;
          // College Admin events belong directly to the college; club ownership is optional.
          payload.club_id = null;
          payload.club_review_status = 'approved';
          payload.club_review_note = null;
        }
        if (editing && !isSuperAdmin && editing.college_id !== currentProfile.college_id) {
          throw new Error('You can only edit events assigned to your college.');
        }
      }
      if (file) {
        uploaded = await uploadPoster(file);
        payload.poster_url = uploaded.url;
      }

      if (editing) {
        const { data, error } = await persistEvent(payload, true, editing.id, values.registration_mode);
        if (error) throw error;
        if (!data || !data.length) throw new Error('The event was not updated. You may not have permission.');
        if (uploaded) await removePoster(editing.poster_url);   // replace old poster
        CE.toast('Event updated successfully!');
      } else {
        const { data: insertedEvent, error } = await persistEvent(payload, false, null, values.registration_mode);
        if (error) throw error;
        CE.toast(payload.club_id && !payload.is_published ? 'Event submitted for College Admin approval.' : 'Event published successfully!');

        // Notify subscribers for important published categories. Push failure must
        // never undo a successful event publication.
        if (payload.is_published && insertedEvent && insertedEvent.id) {
          try {
            const { data: sessionData } = await sb.auth.getSession();
            const accessToken = sessionData && sessionData.session && sessionData.session.access_token;
            if (accessToken) {
              const { data: pushResult, error: pushError } = await sb.functions.invoke('send-event-push', {
                body: { eventId: insertedEvent.id },
                headers: { Authorization: 'Bearer ' + accessToken }
              });
              if (pushError) console.warn('Event was published, but push notification failed:', pushError && (pushError.code || pushError.status) || 'unknown');
              else if (pushResult && pushResult.sent) CE.toast('Push notification sent to subscribers!', 'success');
              else if (pushResult && pushResult.error) console.warn('Event was published, but push notification was not sent:', pushResult.code || 'unknown');
            }
          } catch (pushError) {
            console.warn('Event was published, but push notification could not be triggered:', pushError);
          }
        }
      }
      setTimeout(() => { location.href = 'dashboard.html'; }, 1200);
    } catch (err) {
      if (uploaded) await removePoster(uploaded.url);           // don't leave an unused upload behind
      CE.showNotice(errorBox, friendlyError(err));
      errorBox.scrollIntoView({ behavior: 'smooth', block: 'center' });
      button.disabled = false;
      button.textContent = editing ? 'Save Changes' : 'Publish Event';
    }
  }

  async function loadRegistrationRoster(eventId) {
    const panel = $('registration-roster-panel');
    const target = $('registration-roster');
    if (!panel || !target) return;
    panel.hidden = false;
    target.textContent = 'Loading registrations…';
    try {
      const { data, error } = await sb.rpc('college_event_registration_roster', { p_event_id: eventId });
      if (error) throw error;
      const rows = Array.isArray(data) ? data : [];
      const active = rows.filter((row) => row.registration_status === 'registered').length;
      if (!rows.length) {
        target.textContent = 'No students have registered yet.';
        return;
      }
      target.innerHTML = '<p><strong>' + active + ' registered</strong> · ' + rows.length + ' total records</p>' +
        '<div class="table-wrap"><table><thead><tr><th>Student</th><th>Department</th><th>Status</th><th>Registered</th></tr></thead><tbody>' +
        rows.map((row) => '<tr><td>' + CE.esc(row.student_name || 'Hapn student') + '</td><td>' + CE.esc(row.department || '—') +
          '</td><td>' + (row.registration_status === 'registered' ? 'Registered' : 'Cancelled') +
          '</td><td>' + CE.esc(new Date(row.registered_at).toLocaleString()) + '</td></tr>').join('') +
        '</tbody></table></div>';
    } catch (error) {
      target.textContent = 'Could not load the roster. Check your College Admin access and refresh the page.';
      console.warn('[admin] event registration roster unavailable:', error && error.code || 'unknown');
    }
  }

  function stopAttendanceQrRefresh() {
    if (attendanceRefreshTimer) window.clearInterval(attendanceRefreshTimer);
    attendanceRefreshTimer = null;
  }

  async function refreshAttendanceQr(eventId) {
    const tokenNode = $('attendance-qr-token');
    const expiryNode = $('attendance-qr-expiry');
    const qrWrap = $('attendance-qr-wrap');
    const { data, error } = await sb.rpc('issue_event_attendance_qr', { p_event_id: eventId });
    if (error) throw error;
    const row = Array.isArray(data) ? data[0] : data;
    if (!row || !row.qr_token || !row.expires_at) throw new Error('No current QR challenge was returned.');
    tokenNode.textContent = row.qr_token;
    expiryNode.textContent = 'Current code expires at ' + new Date(row.expires_at).toLocaleTimeString() + '.';
    if (window.QRCode && typeof window.QRCode.toCanvas === 'function') {
      await window.QRCode.toCanvas($('attendance-qr'), row.qr_token, { width: 240, margin: 2, errorCorrectionLevel: 'M' });
    } else {
      $('attendance-qr').hidden = true;
      expiryNode.textContent += ' QR image library unavailable; students can enter the fallback code manually.';
    }
    qrWrap.hidden = false;
  }

  async function loadAttendanceSummary(eventId) {
    const summaryNode = $('attendance-summary');
    const rosterNode = $('attendance-roster');
    try {
      const [summaryResult, rosterResult] = await Promise.all([
        sb.rpc('college_event_attendance_summary', { p_event_id: eventId }),
        sb.rpc('college_event_attendance_roster', { p_event_id: eventId })
      ]);
      if (summaryResult.error) throw summaryResult.error;
      if (rosterResult.error) throw rosterResult.error;
      const summary = Array.isArray(summaryResult.data) ? summaryResult.data[0] : summaryResult.data;
      const rows = Array.isArray(rosterResult.data) ? rosterResult.data : [];
      if (summary) {
        summaryNode.textContent = (summary.checked_in_count || 0) + ' checked in · ' +
          (summary.pending_count || 0) + ' not yet checked in · ' +
          (summary.registered_count || 0) + ' active registrations · ' +
          (summary.attendance_rate || 0) + '% attendance';
      }
      if (!rows.length) {
        rosterNode.textContent = 'No active Hapn registrations for this event yet.';
        return;
      }
      rosterNode.innerHTML = '<table><thead><tr><th>Student</th><th>Department</th><th>Registered</th><th>Attendance</th></tr></thead><tbody>' +
        rows.map((row) => '<tr><td>' + CE.esc(row.student_name || 'Hapn student') +
          '</td><td>' + CE.esc(row.department || '—') +
          '</td><td>' + CE.esc(new Date(row.registered_at).toLocaleString()) +
          '</td><td>' + (row.checked_in_at ? 'Checked in · ' + CE.esc(new Date(row.checked_in_at).toLocaleTimeString()) : 'Pending') +
          '</td></tr>').join('') + '</tbody></table>';
    } catch (error) {
      summaryNode.textContent = 'Attendance metrics are unavailable. Check your College Admin access and refresh.';
      rosterNode.textContent = '';
      console.warn('[admin] attendance summary unavailable:', error && error.code || 'unknown');
    }
  }

  async function loadAttendancePanel(eventId) {
    const panel = $('attendance-panel');
    if (!panel || !eventId) return;
    panel.hidden = false;
    $('attendance-session-status').textContent = 'Checking attendance session…';
    try {
      const { data, error } = await sb.rpc('college_event_attendance_session_status', { p_event_id: eventId });
      if (error) throw error;
      const session = Array.isArray(data) ? data[0] : data;
      await loadAttendanceSummary(eventId);
      if (!session || !session.session_id) {
        stopAttendanceQrRefresh();
        $('attendance-session-status').textContent = 'Attendance is not open. Start a session when students are ready to check in.';
        $('start-attendance-session').hidden = false;
        $('close-attendance-session').hidden = true;
        $('attendance-qr-wrap').hidden = true;
        return;
      }
      $('attendance-session-status').textContent = 'Attendance is open · started ' + new Date(session.opened_at).toLocaleString();
      $('start-attendance-session').hidden = true;
      $('close-attendance-session').hidden = false;
      await refreshAttendanceQr(eventId);
      stopAttendanceQrRefresh();
      attendanceRefreshTimer = window.setInterval(async () => {
        try {
          await refreshAttendanceQr(eventId);
          await loadAttendanceSummary(eventId);
        } catch (error) {
          $('attendance-qr-expiry').textContent = 'Could not refresh the QR. Check your connection and reload this page.';
          console.warn('[admin] QR rotation failed:', error && error.code || 'unknown');
        }
      }, 30000);
    } catch (error) {
      $('attendance-session-status').textContent = 'Attendance controls are unavailable. Check your College Admin access and refresh.';
      console.warn('[admin] attendance session status unavailable:', error && error.code || 'unknown');
    }
  }

  async function startAttendanceSession(eventId) {
    const button = $('start-attendance-session');
    button.disabled = true;
    try {
      const { error } = await sb.rpc('open_event_attendance', { p_event_id: eventId });
      if (error) throw error;
      CE.toast('Attendance session opened. Show the rotating QR to students.');
      await loadAttendancePanel(eventId);
    } catch (error) {
      CE.toast(friendlyError(error), 'error');
    } finally { button.disabled = false; }
  }

  async function closeAttendanceSession(eventId) {
    const button = $('close-attendance-session');
    button.disabled = true;
    try {
      const { error } = await sb.rpc('close_event_attendance', { p_event_id: eventId });
      if (error) throw error;
      stopAttendanceQrRefresh();
      CE.toast('Attendance session closed.');
      await loadAttendancePanel(eventId);
    } catch (error) {
      CE.toast(friendlyError(error), 'error');
    } finally { button.disabled = false; }
  }

  async function loadManagedClubOptions() {
    const scope = $('club-event-scope');
    const select = $('club-event-id');
    if (!scope || !select || !CE.currentProfile || CE.currentProfile.role !== 'student') return;
    const { data, error } = await sb.rpc('my_managed_clubs');
    if (error || !Array.isArray(data) || !data.length) {
      throw new Error('Club event access is unavailable. An approved club and active Club Lead membership are required.');
    }
    managedClubs = data;
    select.required = true;
    scope.hidden = false;
    select.replaceChildren();
    data.forEach((club) => {
      const option = document.createElement('option');
      option.value = club.club_id;
      option.textContent = club.club_name;
      select.append(option);
    });
    select.addEventListener('change', updateClubPublishHint);
    updateClubPublishHint();
  }

  function updateClubPublishHint() {
    const club = managedClubs.find((item) => item.club_id === $('club-event-id').value);
    $('club-event-publish-hint').textContent = club && club.direct_publish
      ? 'College Admin has enabled direct publishing for this club.'
      : 'This club must submit events for College Admin approval before they appear publicly.';
    $('is_published').disabled = true;
    $('is_published').checked = Boolean(club && club.direct_publish);
  }

  async function initForm() {
    const id = new URLSearchParams(location.search).get('id');
    if (CE.currentProfile && CE.currentProfile.role === 'student') {
      try { await loadManagedClubOptions(); }
      catch (error) {
        CE.showNotice($('form-error'), error.message);
        $('event-form').hidden = true;
        return;
      }
      $('is_published').disabled = true;
      $('is_featured').disabled = true;
      $('is_pinned').disabled = true;
      $('visibility_scope').disabled = true;
    }

    $('poster').addEventListener('change', (e) => {
      const file = e.target.files[0];
      const preview = $('poster-preview');
      if (!file) { preview.hidden = !editing || !editing.poster_url; return; }
      preview.src = URL.createObjectURL(file);
      preview.hidden = false;
    });

    if (id) {
      if (!UUID_RE.test(id)) { CE.showNotice($('form-error'), 'That event link is not valid.'); $('event-form').hidden = true; return; }
      const { data, error } = await sb.from('events').select('*').eq('id', id).maybeSingle();
      if (error || !data) {
        CE.showNotice($('form-error'), error ? friendlyError(error) : 'Event not found. It may have been deleted.');
        $('event-form').hidden = true;
        return;
      }
      editing = data;
      if (CE.currentProfile && CE.currentProfile.role === 'student' &&
          !managedClubs.some((club) => club.club_id === data.club_id)) {
        CE.showNotice($('form-error'), 'You can only edit events belonging to a club where you are an active lead.');
        $('event-form').hidden = true;
        return;
      }
      if (CE.currentProfile && CE.currentProfile.role === 'student') {
        $('club-event-id').value = data.club_id;
        updateClubPublishHint();
      }
      $('form-heading').textContent = 'Edit event';
      $('submit-btn').textContent = 'Save Changes';
      $('poster-hint').textContent = 'Leave empty to keep the current poster. JPG, PNG or WebP, up to 5 MB.';
      document.title = 'Edit event – Hapn';
      fillForm(data);
      syncInternshipForm();
      if (data.registration_mode === 'internal' && !selectedInternship()) {
        await loadRegistrationRoster(data.id);
        if (!CE.currentProfile || CE.currentProfile.role !== 'student') await loadAttendancePanel(data.id);
      }
    }

    $('registration_mode').addEventListener('change', () => {
      const internal = $('registration_mode').value === 'internal';
      $('registration-roster-panel').hidden = !internal || !editing;
      $('attendance-panel').hidden = !internal || !editing;
      if (internal && editing && (!CE.currentProfile || CE.currentProfile.role !== 'student')) loadAttendancePanel(editing.id);
      else stopAttendanceQrRefresh();
    });
    $('start-attendance-session').addEventListener('click', () => {
      if (editing) startAttendanceSession(editing.id);
    });
    $('close-attendance-session').addEventListener('click', () => {
      if (editing) closeAttendanceSession(editing.id);
    });
    window.addEventListener('pagehide', stopAttendanceQrRefresh);

    document.querySelectorAll('input[name="event-category"]').forEach((el) => el.addEventListener('change', () => {
      const otherSelected = document.querySelector('input[name="event-category"][value="Other"]').checked;
      $('category-other-wrap').hidden = !otherSelected;
      $('category-other-required').hidden = !otherSelected;
      syncInternshipForm();
    }));
    syncInternshipForm();
    $('event-form').addEventListener('submit', submitForm);
  }

  /* ---------- start ---------- */
  async function start() {
    const user = await CE.auth.requireAdmin();    // stops here unless the user is an admin
    if (!user) return;
    if (page === 'dashboard') initDashboard();
    if (page === 'event-form') initForm();
  }

  if (page === 'dashboard' || page === 'event-form') start();
})();
