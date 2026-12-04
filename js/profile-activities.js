(function () {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const sb = window.sb;
  let user = null;

  function setMessage(id, message, kind) {
    const el = $(id);
    if (!el) return;
    el.textContent = message || '';
    el.className = 'account-small profile-activity-message' + (kind ? ' ' + kind : '');
  }

  function make(tag, className, text) {
    const el = document.createElement(tag);
    if (className) el.className = className;
    if (text !== undefined && text !== null) el.textContent = String(text);
    return el;
  }

  function formatDate(value) {
    if (!value) return 'Date to be announced';
    const d = new Date(value.length === 10 ? value + 'T12:00:00' : value);
    return Number.isNaN(d.getTime()) ? String(value) : d.toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
  }

  function renderRegistrations(rows) {
    const root = $('profile-registrations-list');
    root.replaceChildren();
    if (!rows.length) {
      root.append(make('p', 'account-small', 'No event registrations yet. Explore events to find something to join.'));
      return;
    }
    rows.slice(0, 5).forEach((row) => {
      const card = make('article', 'profile-activity-item');
      const main = make('div', 'profile-activity-main');
      main.append(make('h3', '', row.event_title || 'Campus event'));
      main.append(make('p', 'account-small', formatDate(row.event_date) + ' · ' + (row.event_venue || 'Venue to be announced')));
      const status = row.registration_status === 'registered' ? 'Confirmed' : 'Cancelled';
      card.append(main, make('span', 'profile-activity-status ' + (row.registration_status === 'registered' ? 'is-active' : 'is-muted'), status));
      root.append(card);
    });
    if (rows.length > 5) root.append(make('p', 'account-small', 'Showing the latest 5 of ' + rows.length + ' registrations.'));
  }

  function safeImageUrl(value) {
    try {
      const url = new URL(value);
      return url.protocol === 'https:' || url.protocol === 'http:' ? url.href : '';
    } catch (_) { return ''; }
  }

  function renderPosts(rows) {
    const root = $('profile-campus-posts-list');
    root.replaceChildren();
    if (!rows.length) {
      root.append(make('p', 'account-small', 'You have not published any Campus Board posts yet.'));
      return;
    }
    rows.forEach((post) => {
      const card = make('article', 'profile-activity-item profile-post-item');
      const content = make('div', 'profile-activity-main');
      content.append(make('h3', '', post.post_type || 'Campus Board post'));
      content.append(make('p', 'profile-post-body', post.body || ''));
      content.append(make('p', 'account-small', formatDate(post.created_at) + ' · ' + (post.status || 'active')));
      const imageUrl = safeImageUrl(post.image_url);
      if (imageUrl) {
        const image = make('img', 'profile-post-image');
        image.src = imageUrl;
        image.alt = 'Your Campus Board post image';
        image.loading = 'lazy';
        content.append(image);
      }
      const actions = make('div', 'profile-post-actions');
      const edit = make('details', 'profile-post-edit');
      const summary = make('summary', '', 'Edit post');
      const form = make('form', 'profile-post-edit-form');
      const textarea = make('textarea', 'profile-post-editor');
      textarea.maxLength = 1200;
      textarea.required = true;
      textarea.value = post.body || '';
      textarea.setAttribute('aria-label', 'Edit post text');
      const save = make('button', 'account-btn', 'Save changes');
      save.type = 'submit';
      form.append(textarea, save);
      form.addEventListener('submit', (event) => savePost(event, post.id, textarea, save, card));
      edit.append(summary, form);
      const remove = make('button', 'account-btn light', 'Delete');
      remove.type = 'button';
      remove.addEventListener('click', () => deletePost(post.id, remove, card));
      actions.append(edit, remove);
      card.append(content, actions);
      root.append(card);
    });
  }

  async function savePost(event, postId, textarea, button, card) {
    event.preventDefault();
    const body = textarea.value.trim();
    if (!body || body.length > 1200) {
      setMessage('profile-posts-message', 'Post text must be between 1 and 1,200 characters.', 'error');
      return;
    }
    button.disabled = true;
    button.textContent = 'Saving…';
    try {
      const { data, error } = await sb.from('campus_posts')
        .update({ body })
        .eq('id', postId)
        .eq('user_id', user.id)
        .select('id')
        .maybeSingle();
      if (error) throw error;
      if (!data) throw new Error('This post could not be updated. It may no longer be available.');
      card.querySelector('.profile-post-body').textContent = body;
      card.querySelector('details').open = false;
      setMessage('profile-posts-message', 'Your post has been updated.', 'success');
    } catch (error) {
      setMessage('profile-posts-message', error.message || 'Could not update your post.', 'error');
    } finally {
      button.disabled = false;
      button.textContent = 'Save changes';
    }
  }

  async function deletePost(postId, button, card) {
    if (!window.confirm('Delete this Campus Board post? This cannot be undone.')) return;
    button.disabled = true;
    button.textContent = 'Deleting…';
    try {
      const { data, error } = await sb.from('campus_posts')
        .delete()
        .eq('id', postId)
        .eq('user_id', user.id)
        .select('id')
        .maybeSingle();
      if (error) throw error;
      if (!data) throw new Error('This post could not be deleted. It may no longer be available.');
      card.remove();
      if (!$('profile-campus-posts-list').children.length) {
        $('profile-campus-posts-list').append(make('p', 'account-small', 'You have not published any Campus Board posts yet.'));
      }
      setMessage('profile-posts-message', 'Your post has been deleted.', 'success');
    } catch (error) {
      setMessage('profile-posts-message', error.message || 'Could not delete your post.', 'error');
      button.disabled = false;
      button.textContent = 'Delete';
    }
  }

  async function loadRegistrations() {
    const root = $('profile-registrations-list');
    try {
      const { data, error } = await sb.rpc('my_event_registrations');
      if (error) throw error;
      renderRegistrations(Array.isArray(data) ? data : []);
    } catch (error) {
      root.replaceChildren(make('p', 'account-small', 'Registrations are temporarily unavailable. Please open My Registrations or try again later.'));
      setMessage('profile-registrations-message', error.message || 'Could not load registrations.', 'error');
    }
  }

  async function loadPosts() {
    const root = $('profile-campus-posts-list');
    try {
      const { data, error } = await sb.from('campus_posts')
        .select('id,post_type,body,created_at,status,image_url')
        .eq('user_id', user.id)
        .order('created_at', { ascending: false })
        .limit(30);
      if (error) throw error;
      renderPosts(Array.isArray(data) ? data : []);
    } catch (error) {
      root.replaceChildren(make('p', 'account-small', 'Your Campus Board posts could not be loaded right now.'));
      setMessage('profile-posts-message', error.message || 'Could not load your posts.', 'error');
    }
  }

  async function init() {
    if (!sb) {
      setMessage('profile-registrations-message', 'Hapn account service is unavailable.', 'error');
      setMessage('profile-posts-message', 'Hapn account service is unavailable.', 'error');
      return;
    }
    try {
      const { data, error } = await sb.auth.getUser();
      if (error) throw error;
      user = data && data.user;
      if (!user) return;
      if (window.HapnStudentProfileAuthorized !== true) {
        await new Promise((resolve) => window.addEventListener('hapn:student-profile-authorized', resolve, { once: true }));
      }
      if (window.HapnStudentProfileAuthorized !== true) return;
      const { data: profile, error: profileError } = await sb.from('profiles')
        .select('role,is_active').eq('user_id', user.id).maybeSingle();
      if (profileError || !profile || profile.role !== 'student' || profile.is_active !== true) return;
      await Promise.all([loadRegistrations(), loadPosts()]);
    } catch (error) {
      setMessage('profile-registrations-message', error.message || 'Could not verify your Hapn session.', 'error');
      setMessage('profile-posts-message', error.message || 'Could not verify your Hapn session.', 'error');
    }
  }

  document.addEventListener('DOMContentLoaded', init);
})();
