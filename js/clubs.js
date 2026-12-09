(function () {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const state = { clubs: [], category: 'All', query: '', collegeId: '' };
  const db = window.sbPublic || window.sb;
  function notice(text, kind, retry) {
    const node = $('clubs-notice');
    node.hidden = !text; node.className = 'clubs-notice' + (kind ? ' ' + kind : '');
    node.replaceChildren();
    if (!text) return;
    const copy = document.createElement('span'); copy.textContent = text; node.append(copy);
    if (retry) { const button = document.createElement('button'); button.type = 'button'; button.className = 'btn btn-outline'; button.textContent = 'Retry'; button.addEventListener('click', retry, { once: true }); node.append(button); }
  }
  function safeImage(value) {
    try { const url = new URL(value); return url.protocol === 'https:' ? url.href : ''; } catch (_) { return ''; }
  }
  function collegeName() { return window.HapnCollegeSelection?.getName?.() || 'your college'; }
  function filtered() {
    const query = state.query.trim().toLowerCase();
    return state.clubs.filter(club =>
      (state.category === 'All' || String(club.category || 'General').trim() === state.category) &&
      (!query || [club.name, club.category, club.description].some(value => String(value || '').toLowerCase().includes(query)))
    );
  }
  function renderCategories() {
    const root = $('clubs-categories'); root.replaceChildren();
    const categories = ['All', ...new Set(state.clubs.map(club => String(club.category || 'General').trim()).filter(Boolean))];
    categories.forEach(category => {
      const button = document.createElement('button'); button.type = 'button'; button.className = 'chip';
      button.textContent = category; button.setAttribute('aria-pressed', String(state.category === category));
      button.addEventListener('click', () => { state.category = category; renderCategories(); renderClubs(); });
      root.append(button);
    });
  }
  function renderClubs() {
    const root = $('clubs-grid'), items = filtered();
    root.setAttribute('aria-busy', 'false');
    $('clubs-count').textContent = state.clubs.length + ' approved ' + (state.clubs.length === 1 ? 'club' : 'clubs') + ' · ' + collegeName();
    root.replaceChildren();
    if (!items.length) {
      const empty = document.createElement('div'); empty.className = 'clubs-empty';
      const heading = document.createElement('h3'); heading.textContent = state.clubs.length ? 'No clubs match your search' : 'No approved clubs yet';
      const detail = document.createElement('p'); detail.className = 'muted';
      detail.textContent = state.clubs.length ? 'Try another name or category.' : 'College-approved clubs will appear here when they are published.';
      empty.append(heading, detail); root.append(empty); return;
    }
    items.forEach(club => {
      const card = document.createElement('article'); card.className = 'club-card';
      const head = document.createElement('div'); head.className = 'club-card-head';
      const logo = document.createElement('div'); logo.className = 'club-logo';
      const imageUrl = safeImage(club.logo_url);
      if (imageUrl) { const image = document.createElement('img'); image.src = imageUrl; image.alt = ''; image.loading = 'lazy'; image.referrerPolicy = 'no-referrer'; logo.append(image); }
      else logo.textContent = String(club.name || 'C').trim().charAt(0).toUpperCase();
      const details = document.createElement('div');
      const title = document.createElement('h3'); title.textContent = club.name;
      const category = document.createElement('p'); category.className = 'club-category'; category.textContent = club.category || 'General';
      details.append(title, category); head.append(logo, details);
      const description = document.createElement('p'); description.className = 'club-description';
      description.textContent = club.description || 'A campus community at ' + collegeName() + '.';
      const eventsLink = document.createElement('a'); eventsLink.className = 'btn btn-outline';
      eventsLink.href = '/events/?club=' + encodeURIComponent(club.slug); eventsLink.textContent = 'Explore events';
      card.append(head, description, eventsLink); root.append(card);
    });
  }
  async function loadClubs() {
    const root = $('clubs-grid'); root.setAttribute('aria-busy', 'true');
    if (!state.collegeId) {
      state.clubs = []; renderCategories(); renderClubs();
      notice('Choose your college above to discover its approved clubs.'); return;
    }
    notice('');
    const { data, error } = await db.from('clubs')
      .select('id,college_id,name,slug,description,category,logo_url,created_at')
      .eq('college_id', state.collegeId).eq('status', 'approved').order('name', { ascending: true });
    if (error) {
      root.setAttribute('aria-busy', 'false'); root.replaceChildren();
      const heading = document.createElement('h3'); heading.textContent = 'Clubs are temporarily unavailable';
      const detail = document.createElement('p'); detail.className = 'muted';
      detail.textContent = 'We could not reach the Clubs service. Your account has not been changed.';
      root.append(heading, detail); notice('Could not load clubs. Please retry.', 'error', loadClubs); return;
    }
    state.clubs = data || []; renderCategories(); renderClubs();
  }
  async function init() {
    if (!db) { notice(window.CE?.setupProblem?.() || 'Hapn is temporarily unavailable.', 'error'); return; }
    await window.HapnCollegeSelection?.ready;
    state.collegeId = window.HapnCollegeSelection?.get?.() || '';
    document.addEventListener('hapn:collegechange', async event => {
      state.collegeId = event.detail?.collegeId || ''; await loadClubs();
    });
    $('club-search').addEventListener('input', event => { state.query = event.target.value; renderClubs(); });
    await loadClubs();
  }
  document.addEventListener('DOMContentLoaded', () => init().catch(() => notice('Clubs could not be loaded. Please refresh the page.', 'error')));
})();