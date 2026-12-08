/*
 * Public pages: event list (home + events page), search, category filter,
 * "Next up" ticket, and the single-event details page.
 * Reads events with the public anon key; the database (RLS) only returns published events.
 */
(function () {
  'use strict';

  const CE = window.CE;
  const publicDb = window.sbPublic || window.sb;
  const LIST_COLUMNS = 'id,title,poster_url,date,time,end_date,end_time,venue,category,short_description,registration_deadline,registration_link,registration_mode,registration_capacity,internal_registration_deadline,is_featured,is_pinned,college_id,visibility_scope';
  const state = { events: [], colleges: [], category: 'All', query: '', selectedDate: '', college: '', showPast: false };
  let shareCareCache = { key: '', at: 0, data: null, error: false };
  let shareCarePending = null;
  let shareCareAutoTimer = null;

  const plane = '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m22 2-7 20-4-9-9-4Z"/><path d="M22 2 11 13"/></svg>';

  const byDateTime = (a, b) => (a.date + ' ' + (a.time || '')).localeCompare(b.date + ' ' + (b.time || ''));

  // College IDs can arrive as UUID strings with casing/whitespace differences.
  function sameCollege(a, b) {
    const left = String(a == null ? '' : a).trim().toLowerCase();
    const right = String(b == null ? '' : b).trim().toLowerCase();
    return !!left && !!right && left === right;
  }

  function isInternship(ev) { return String(ev && ev.category || '').split(',').some((c) => c.trim().toLowerCase() === 'internship'); }

  // Use one permanent dynamic route so newly published events work immediately,
  // without waiting for GitHub Pages to generate a title-based folder at build time.
  function eventPath(ev) {
    return '/event/?id=' + encodeURIComponent(String(ev.id || '').toLowerCase());
  }


  /* Upcoming events first (soonest first), then past events (most recent first). */
  function sortForDisplay(list) {
    const upcoming = list.filter((e) => CE.eventStatus(e) === 'upcoming').sort((a, b) => Number(b.is_pinned) - Number(a.is_pinned) || byDateTime(a, b));
    const past = list.filter((e) => CE.eventStatus(e) !== 'upcoming').sort(byDateTime).reverse();
    return upcoming.concat(past);
  }

  function cardHtml(ev, index) {
    const status = CE.eventStatus(ev);
    const link = CE.httpsUrl(ev.registration_link);
    const detailUrl = eventPath(ev);
    const canRegister = CE.registrationOpen(ev) && link;
    const internalOpen = ev.registration_mode === 'internal' && status === 'upcoming' &&
      (!ev.internal_registration_deadline || Date.parse(ev.internal_registration_deadline) > Date.now());
    const posterDate = ev.date ? new Date(String(ev.date).slice(0, 10) + 'T12:00:00') : null;
    const posterDateValid = posterDate && !Number.isNaN(posterDate.getTime());
    const posterDay = posterDateValid ? String(posterDate.getDate()) : '';
    const posterMonth = posterDateValid ? posterDate.toLocaleDateString('en', { month: 'short' }).toUpperCase() : '';

    const button = isInternship(ev)
      ? (canRegister
        ? '<a class="btn btn-primary btn-block" href="' + CE.esc(link) + '" target="_blank" rel="noopener noreferrer">Apply Now</a>'
        : '<span class="btn btn-block btn-disabled" aria-disabled="true">' + (status !== 'upcoming' ? 'Internship Closed' : (link ? 'Applications Closed' : 'Application Link Unavailable')) + '</span>')
      : (ev.registration_mode === 'internal'
        ? (internalOpen
          ? '<a class="btn btn-primary btn-block" href="' + detailUrl + '">View &amp; Register</a>'
          : '<span class="btn btn-block btn-disabled" aria-disabled="true">' + (status !== 'upcoming' ? 'Event Ended' : 'Registration Closed') + '</span>')
        : (canRegister
          ? '<a class="btn btn-primary btn-block" href="' + CE.esc(link) + '" target="_blank" rel="noopener noreferrer">Register Now</a>'
          : (link ? '<span class="btn btn-block btn-disabled" aria-disabled="true">' + (status !== 'upcoming' ? 'Event Ended' : 'Registration Closed') + '</span>' : ''))); 

    const stagger = 'style="--i:' + (index % 12) + '"';
    const page = document.body.getAttribute('data-page');
    const prioritizeCard = (page === 'home' || page === 'events') && index === 0;
    return '' +
      '<article class="event-card reveal' + (status !== 'upcoming' ? ' is-past' : '') + '" ' + stagger + '>' +
        '<div class="card-poster-wrap">' +
          '<a class="card-poster" href="' + detailUrl + '" tabindex="-1" aria-hidden="true">' +
            '<img class="poster-img" src="' + CE.esc(CE.posterSrc(ev.poster_url)) + '" alt="" loading="' + (prioritizeCard ? 'eager' : 'lazy') + '" decoding="async" fetchpriority="' + (prioritizeCard ? 'high' : 'low') + '" width="800" height="500">' +
            '<span class="badge">' + CE.esc(ev.category) + '</span>' +
            (posterDateValid ? '<span class="poster-date-overlay"><strong>' + CE.esc(posterDay) + '</strong><span class="poster-date-side"><span>' + CE.esc(posterMonth) + '</span></span></span>' : '') +
            (status !== 'upcoming' ? '<span class="badge badge-ended">Ended</span>' : '') +
          '</a>' +
          '<button class="poster-share-button share-button" type="button" data-share-url="' + detailUrl + '" data-share-title="' + CE.esc(ev.title) + ' – Hapn" data-share-image="' + CE.esc(CE.posterSrc(ev.poster_url)) + '" data-share-text="' + CE.esc('Check out ' + ev.title + ' on Hapn!') + '" aria-label="Share ' + CE.esc(ev.title) + '">' + plane + '</button>' +
        '</div>' +
        '<div class="card-body">' +
          '<h3 class="card-title"><a href="' + detailUrl + '">' + CE.esc(ev.title) + '</a></h3>' +
          '<ul class="meta">' +
            '<li>' + CE.esc(CE.formatDate(ev.date)) + (ev.end_date ? ' – ' + CE.esc(CE.formatDate(ev.end_date)) : '') + '</li>' +
            '<li>' + CE.esc(CE.formatTime(ev.time)) + (ev.end_time ? ' – ' + CE.esc(CE.formatTime(ev.end_time)) : '') + '</li>' +
            (ev.college_id && state.colleges.find(col => col.id === ev.college_id) ? '<li>' + CE.esc(state.colleges.find(col => col.id === ev.college_id).name) + '</li>' : '') +
            '<li>' + CE.esc(ev.venue || 'Venue to be announced') + '</li>' +
          '</ul>' +
          '<div class="card-actions">' + button + '</div>' +
        '</div>' +
      '</article>';
  }

  /* ---------- list page ---------- */
  function filtered() {
    const q = state.query.trim().toLowerCase();
    return sortForDisplay(state.events).filter((ev) => {
      if (state.selectedDate) {
        const eventStart = String(ev.date || '');
        const eventEnd = String(ev.end_date || ev.date || '');
        if (state.selectedDate < eventStart || state.selectedDate > eventEnd) return false;
      }
      if (ev.visibility_scope !== 'all' && (!state.college || !sameCollege(ev.college_id, state.college))) return false;
      if (state.category !== 'All' && !String(ev.category || '').split(',').map((c) => c.trim()).includes(state.category)) return false;
      if (!q) return true;
      return [ev.title, ev.venue, ev.category].some((field) => String(field || '').toLowerCase().indexOf(q) !== -1);
    });
  }

  function renderList() {
    const grid = document.getElementById('events-grid');
    const count = document.getElementById('results-count');
    const list = filtered();
    const upcoming = list.filter((ev) => CE.eventStatus(ev) === 'upcoming');
    const past = list.filter((ev) => CE.eventStatus(ev) !== 'upcoming');
    grid.setAttribute('aria-busy', 'false');

    if (!list.length) {
      grid.innerHTML = '<div class="empty"><p class="empty-title">No events found.</p><p>' +
        (state.events.length ? 'Try a different search or category.' : 'New events will show up here soon.') + '</p></div>';
      count.textContent = '';
      return;
    }
    const visible = upcoming.concat(state.showPast ? past : []);
    grid.innerHTML = visible.map(cardHtml).join('') +
      (past.length ? '<div class="past-events-toggle-wrap"><button type="button" class="past-events-toggle" aria-expanded="' + state.showPast + '">' +
        (state.showPast ? 'Hide' : 'Show') + ' past events (' + past.length + ')</button></div>' : '');
    count.textContent = upcoming.length + (upcoming.length === 1 ? ' upcoming event' : ' upcoming events');
    const toggle = grid.querySelector('.past-events-toggle');
    if (toggle) toggle.addEventListener('click', () => { state.showPast = !state.showPast; renderList(); });
  }

  function renderChips() {
    const wrap = document.getElementById('category-chips');
    const dynamicCategories = state.events.flatMap((ev) => String(ev.category || '').split(',').map((c) => c.trim()).filter(Boolean));
    const categories = ['All'].concat(Array.from(new Set(CE.CATEGORIES.concat(dynamicCategories))));
    wrap.innerHTML = categories.map((c) =>
      '<button type="button" class="chip" data-category="' + CE.esc(c) + '" aria-pressed="' + (c === state.category) + '">' + CE.esc(c) + '</button>'
    ).join('');
    wrap.addEventListener('click', (e) => {
      const btn = e.target.closest('.chip');
      if (!btn) return;
      state.category = btn.dataset.category;
      wrap.querySelectorAll('.chip').forEach((chip) => chip.setAttribute('aria-pressed', String(chip === btn)));
      btn.classList.remove('just-selected');
      void btn.offsetWidth;
      btn.classList.add('just-selected');
      renderList();
    });
  }

  function renderHomeCalendar() {
    const root = document.getElementById('home-calendar');
    const daysRoot = document.getElementById('calendar-days');
    const monthLabel = document.getElementById('calendar-month');
    const reset = document.getElementById('calendar-reset');
    if (!root || !daysRoot || !monthLabel || !reset) return;

    const now = new Date();
    now.setHours(12, 0, 0, 0);
    const monday = new Date(now);
    const offset = (now.getDay() + 6) % 7;
    monday.setDate(now.getDate() - offset);
    const iso = (date) => date.getFullYear() + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
    const monthFmt = new Intl.DateTimeFormat('en', { month: 'long', year: 'numeric' });
    const dayFmt = new Intl.DateTimeFormat('en', { weekday: 'short' });
    monthLabel.textContent = monthFmt.format(monday);
    daysRoot.innerHTML = Array.from({ length: 7 }, (_, i) => {
      const date = new Date(monday);
      date.setDate(monday.getDate() + i);
      const key = iso(date);
      const hasEvents = state.events.some((ev) => {
        if (ev.visibility_scope !== 'all' && (!state.college || ev.college_id !== state.college)) return false;
        const start = String(ev.date || '');
        const end = String(ev.end_date || ev.date || '');
        return key >= start && key <= end && CE.eventStatus(ev) === 'upcoming';
      });
      const isSelected = state.selectedDate === key || (!state.selectedDate && key === iso(now));
      return '<button type="button" class="calendar-day' + (isSelected ? ' is-selected' : '') + '" data-date="' + key + '" aria-pressed="' + isSelected + '">' +
        '<span class="calendar-weekday">' + dayFmt.format(date) + '</span>' +
        '<strong>' + date.getDate() + '</strong>' +
        '<span class="calendar-event-dot' + (hasEvents ? ' has-events' : '') + '" aria-hidden="true"></span>' +
      '</button>';
    }).join('');
    daysRoot.onclick = (event) => {
      const button = event.target.closest('[data-date]');
      if (!button) return;
      state.selectedDate = button.dataset.date;
      renderHomeCalendar();
      renderList();
      document.getElementById('events')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    };
    reset.textContent = 'View all events ↗';
    reset.setAttribute('aria-label', 'View all upcoming events');
    reset.onclick = () => {
      state.selectedDate = '';
      renderHomeCalendar();
      renderList();
      document.getElementById('events')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    };
  }

  function shareCareType(post) {
    return post.post_type === 'Other' ? String(post.custom_type || 'Other').slice(0,14) : String(post.post_type || 'General');
  }
  function shareCareAgo(value) {
    const minutes = Math.max(0, Math.floor((Date.now() - new Date(value).getTime()) / 60000));
    if (minutes < 1) return 'just now';
    if (minutes < 60) return minutes + ' min ago';
    const hours = Math.floor(minutes / 60);
    if (hours < 24) return hours + ' hr ago';
    return Math.floor(hours / 24) + ' days ago';
  }
  function shareCareEvent(name, params) {
    try {
      if (typeof window.gtag === 'function') window.gtag('event', name, params || {});
    } catch (_) {}
  }
  async function loadShareCarePreview(collegeId) {
    const key = String(collegeId || '');
    if (!key || !publicDb) return null;
    if (shareCareCache.key === key && Date.now() - shareCareCache.at < 60000) return shareCareCache.data;
    const previewDb = window.sb || publicDb;
    const { data, error } = await previewDb.rpc('get_sharencare_home_preview', { p_college_id: key });
    if (error) throw error;
    shareCareCache = { key, at: Date.now(), data: data || null };
    return shareCareCache.data;
  }
  function renderShareCareCardA(data, loading, error) {
    const posts = Array.isArray(data?.posts) ? data.posts : [];
    const more = Number(data?.more_today || 0);
    const rows = loading ? '<div class="snc-skeleton"></div>'.repeat(4) :
      error ? '' : posts.length ? posts.map((p, i) =>
        '<button type="button" class="snc-post-row' + (i === 0 ? ' newest' : '') + '" data-snc-post="' + CE.esc(p.id) + '" aria-label="Open post: ' + CE.esc(p.body) + '">' +
          '<span class="snc-avatar pastel-' + (i % 4) + '">' + CE.esc(p.initials || '?') + '</span>' +
          '<span class="snc-post-copy"><span class="snc-post-text">' + CE.esc(p.body) + '</span><span class="snc-post-meta"><span>' + CE.esc(shareCareType(p)) + '</span><time>' + CE.esc(shareCareAgo(p.created_at)) + '</time></span></span>' +
        '</button>').join('') :
      '<div class="snc-empty"><strong>Be the first to post in ' + CE.esc(data?.college_name || 'your college') + '</strong><a class="snc-open" href="/connect/board/?create=1">Create Post ↗</a></div>';
    return '<article class="featured-card snc-card snc-card-a" data-snc-card="a" role="link" tabindex="0" aria-label="Share N Care, latest posts from your campus">' +
      '<div class="snc-top"><span class="snc-live"><i></i> LIVE AT ' + CE.esc(data?.college_name || 'YOUR CAMPUS') + '</span><button class="poster-share-button share-button snc-share-button" type="button" data-share-url="/connect/" data-share-title="Share N Care – Hapn" aria-label="Share Share N Care">↗</button></div>' +
      '<div class="snc-title">Share <em>N</em> Care</div><div class="snc-kicker">LATEST FROM YOUR CAMPUS</div>' +
      '<div class="snc-post-list" aria-live="off">' + rows + '</div>' +
      '<div class="snc-footer"><span class="snc-progress">' + posts.slice(0,4).map((p,i)=>'<i class="' + (i===0?'on':'') + '"></i>').join('') + '</span>' + (more>0?'<span class="snc-more">+'+more+' more posts today</span>':'') + '</div>' +
      '<div class="featured-actions snc-actions"><a class="btn btn-primary btn-sm" href="/connect/">Hapn Connect</a></div></article>';
  }
  function renderShareCareCardB(data, loading, error) {
    const p = data?.posts?.[0];
    const preview = loading ? '<div class="snc-skeleton snc-preview-skeleton"></div>' : error || !p ? '' :
      '<div class="snc-b-preview"><span class="snc-avatar lime">' + CE.esc(p.initials || '?') + '</span><span class="snc-b-copy"><span>' + CE.esc(p.body) + '</span><small>' + CE.esc(shareCareAgo(p.created_at)) + ' · ' + CE.esc(shareCareType(p).toUpperCase()) + '</small></span></div>';
    return '<article class="featured-card snc-card snc-card-b" data-snc-card="b" role="link" tabindex="0" aria-label="Share N Care, ask, share and help your campus">' +
      '<div class="snc-top"><span class="snc-live"><i></i> LIVE AT ' + CE.esc(data?.college_name || 'YOUR CAMPUS') + '</span><button class="poster-share-button share-button snc-share-button" type="button" data-share-url="/connect/" data-share-title="Share N Care – Hapn" aria-label="Share Share N Care">↗</button></div>' +
      '<div class="snc-b-head"><span>ASK.</span><span>SHARE.</span><span>HELP.</span></div><div class="snc-b-name">Share <em>N</em> Care</div>' +
      '<div class="snc-chips"><span>Ride Share</span><span>Lost &amp; Found</span><span>Teammate</span></div>' + preview +
      '<div class="featured-actions snc-actions"><a class="btn btn-primary btn-sm" href="/connect/">Hapn Connect</a></div></article>';
  }
  async function renderNextUp() {
    const box = document.getElementById('next-up');
    if (!box) return;
    if (shareCareAutoTimer) { clearInterval(shareCareAutoTimer); shareCareAutoTimer = null; }

    // Campus Spotlight is intentionally poster-only: omit events without an
    // uploaded poster and keep titles/details outside the visual slide.
    const activeCollegeId = state.college || window.HapnCollegeSelection?.get?.() || '';
    const posters = sortForDisplay(state.events).filter((ev) =>
      CE.eventStatus(ev) === 'upcoming' &&
      Boolean(String(ev.poster_url || '').trim()) &&
      (ev.visibility_scope === 'all' || (activeCollegeId && sameCollege(ev.college_id, activeCollegeId)))
    ).sort((a, b) =>
      Number(Boolean(b.is_featured)) - Number(Boolean(a.is_featured)) ||
      Number(Boolean(b.is_pinned)) - Number(Boolean(a.is_pinned)) ||
      byDateTime(a, b)
    );

    if (!posters.length) {
      box.hidden = true;
      box.innerHTML = '';
      return;
    }

    const slides = posters.map((ev, index) => {
      const detailUrl = eventPath(ev);
      const posterUrl = CE.posterSrc(ev.poster_url);
      return '<article class="featured-card event-poster-card" style="--i:' + (index % 12) + '">' +
        '<div class="featured-poster-wrap">' +
          '<a class="featured-poster" href="' + detailUrl + '" aria-label="View event poster: ' + CE.esc(ev.title || 'Event') + '">' +
            '<img src="' + CE.esc(posterUrl) + '" alt="' + CE.esc((ev.title || 'Event') + ' poster') + '" loading="' + (index === 0 ? 'eager' : 'lazy') + '" decoding="async" fetchpriority="' + (index === 0 ? 'high' : 'low') + '">' +
          '</a>' +
        '</div>' +
      '</article>';
    });

    const count = slides.length;
    box.innerHTML = '<div class="featured-head"><div class="featured-heading-copy"><span class="ticket-label">Campus Spotlight</span><p class="featured-subtitle">' +
      count + (count === 1 ? ' upcoming event poster' : ' upcoming event posters') +
      ' · swipe to explore</p></div><div class="carousel-controls"><button type="button" class="carousel-prev" aria-label="Previous poster">‹</button><button type="button" class="carousel-next" aria-label="Next poster">›</button></div></div>' +
      '<div class="featured-carousel" role="region" aria-label="Upcoming event posters" tabindex="0">' + slides.join('') + '</div>' +
      (count > 1 ? '<div class="carousel-dots" role="group" aria-label="Choose event poster">' + posters.map((ev, i) =>
        '<button type="button" class="carousel-dot' + (i === 0 ? ' is-active' : '') + '" data-slide="' + i + '" aria-label="Show poster ' + (i + 1) + ' of ' + count + '" aria-pressed="' + (i === 0) + '"></button>'
      ).join('') + '</div>' : '');

    const rail = box.querySelector('.featured-carousel');
    const allCards = rail ? Array.from(rail.querySelectorAll('.featured-card')) : [];
    const renderedCount = allCards.length;
    if (!rail || !renderedCount) {
      box.hidden = true;
      box.innerHTML = '';
      return;
    }
    let activeIndex = 0;
    let scrollFrame = 0;
    const setActive = (index) => {
      if (!renderedCount) return;
      activeIndex = Math.max(0, Math.min(renderedCount - 1, Number(index) || 0));
      allCards.forEach((card, i) => {
        card.classList.toggle('is-active', i === activeIndex);
        card.classList.toggle('stack-next', i === (activeIndex + 1) % renderedCount);
        card.classList.toggle('stack-next-2', i === (activeIndex + 2) % renderedCount && count > 2);
        card.classList.toggle('stack-prev', i === (activeIndex - 1 + count) % renderedCount && count > 1);
        card.classList.toggle('stack-prev-2', i === (activeIndex - 2 + count) % renderedCount && count > 3);
        card.setAttribute('aria-hidden', String(i !== activeIndex));
      });
      box.querySelectorAll('.carousel-dot').forEach((dot, i) => {
        const active = i === activeIndex;
        dot.classList.toggle('is-active', active);
        dot.setAttribute('aria-pressed', String(active));
      });
    };
    const goTo = (index, behavior) => {
      if (!rail || !renderedCount) return;
      const numeric = Number(index);
      const next = ((Number.isFinite(numeric) ? numeric : 0) % renderedCount + renderedCount) % renderedCount;
      const card = allCards[next];
      if (!card) return;
      rail.scrollTo({
        left: Math.max(0, card.offsetLeft - (rail.clientWidth - card.clientWidth) / 2),
        behavior: behavior || 'smooth'
      });
      setActive(next);
    };
    const update = () => {
      scrollFrame = 0;
      const center = rail.getBoundingClientRect().left + rail.clientWidth / 2;
      let best = 0;
      let distance = Infinity;
      allCards.forEach((card, i) => {
        const current = Math.abs(card.getBoundingClientRect().left + card.clientWidth / 2 - center);
        if (current < distance) { distance = current; best = i; }
      });
      setActive(best);
    };
    rail.addEventListener('scroll', () => {
      if (!scrollFrame) scrollFrame = requestAnimationFrame(update);
    }, { passive: true });
    rail.addEventListener('keydown', (event) => {
      if (event.key === 'ArrowRight') { event.preventDefault(); goTo(activeIndex + 1); }
      if (event.key === 'ArrowLeft') { event.preventDefault(); goTo(activeIndex - 1); }
    });
    let startX = 0;
    let startY = 0;
    let pointerId = null;
    rail.addEventListener('pointerdown', (event) => {
      startX = event.clientX;
      startY = event.clientY;
      pointerId = event.pointerId;
      rail.classList.add('is-dragging');
    });
    rail.addEventListener('pointerup', (event) => {
      if (pointerId !== event.pointerId) return;
      const dx = event.clientX - startX;
      const dy = event.clientY - startY;
      pointerId = null;
      rail.classList.remove('is-dragging');
      if (Math.abs(dx) > 42 && Math.abs(dx) > Math.abs(dy) * 1.2) goTo(activeIndex + (dx < 0 ? 1 : -1));
    });
    rail.addEventListener('pointercancel', () => {
      pointerId = null;
      rail.classList.remove('is-dragging');
    });
    box.querySelector('.carousel-prev').addEventListener('click', () => goTo(activeIndex - 1));
    box.querySelector('.carousel-next').addEventListener('click', () => goTo(activeIndex + 1));
    box.querySelectorAll('.carousel-dot').forEach((dot) => {
      dot.addEventListener('click', () => goTo(Number(dot.dataset.slide)));
    });
    if (renderedCount < 2) box.querySelector('.carousel-controls').hidden = true;

    let autoplay = null;
    let paused = false;
    const stop = () => { if (autoplay) { clearInterval(autoplay); autoplay = null; } };
    const start = () => {
      stop();
      if (count < 2 || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      autoplay = setInterval(() => {
        if (!document.hidden && !paused) goTo(activeIndex + 1);
      }, 3500);
    };
    box.addEventListener('mouseenter', () => { paused = true; stop(); });
    box.addEventListener('mouseleave', () => { paused = false; start(); });
    box.addEventListener('focusin', stop);
    box.addEventListener('focusout', (event) => {
      if (!box.contains(event.relatedTarget)) start();
    });
    rail.addEventListener('pointerdown', () => { paused = true; stop(); }, { passive: true });
    rail.addEventListener('pointerup', () => {
      setTimeout(() => {
        paused = false;
        if (!box.matches(':hover') && !box.contains(document.activeElement)) start();
      }, 900);
    }, { passive: true });
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) stop();
      else if (!paused) start();
    });

    setActive(0);
    box.hidden = false;
    box.classList.add('ticket-ready');
    requestAnimationFrame(() => goTo(0, 'auto'));
    start();
  }

  function showListError(message) {
    const grid = document.getElementById('events-grid');
    grid.setAttribute('aria-busy', 'false');
    grid.innerHTML = '<div class="empty"><p class="empty-title">Events could not be loaded.</p><p>' + CE.esc(message) + '</p></div>';
  }

  async function initList() {
    renderChips();

    let timer;
    document.getElementById('search-input').addEventListener('input', (e) => {
      clearTimeout(timer);
      timer = setTimeout(() => { state.query = e.target.value; renderList(); }, 120);
    });

    const problem = CE.setupProblem();
    if (problem) return showListError(problem);

    try {
      await (window.HapnCollegeSelection?.ready || Promise.resolve());
      const collegeSelect = document.getElementById('college-filter');
      state.colleges = window.HapnCollegeSelection?.getColleges?.() || [];
      state.college = window.HapnCollegeSelection?.get?.() || '';
      if (collegeSelect) {
        collegeSelect.innerHTML = '<option value="">Choose your college</option>' + state.colleges.map(c => '<option value="' + CE.esc(c.id) + '">' + CE.esc(c.name) + '</option>').join('');
        collegeSelect.value = state.college;
        collegeSelect.addEventListener('change', () => window.HapnCollegeSelection?.set?.(collegeSelect.value));
      }
      document.addEventListener('hapn:collegechange', (event) => {
        state.college = event.detail?.collegeId || '';
        if (collegeSelect) collegeSelect.value = state.college;
        renderHomeCalendar(); renderList(); renderNextUp();
      });

      // Production may still be on the pre-Phase 8 schema while optional
      // registration columns are awaiting the approved migration. Do not let
      // those missing columns blank the entire public events listing.
      const legacyListColumns = 'id,title,poster_url,date,time,end_date,end_time,venue,category,short_description,registration_deadline,registration_link,is_featured,is_pinned,college_id,visibility_scope';
      const loadEvents = async () => {
        const pageSize = 500;
        const rows = [];
        let offset = 0;
        let useLegacyColumns = false;
        while (true) {
          const columns = useLegacyColumns ? legacyListColumns : LIST_COLUMNS;
          let result = await publicDb.from('events')
            .select(columns)
            .order('date', { ascending: true })
            .order('time', { ascending: true })
            .range(offset, offset + pageSize - 1);
          const missingOptionalRegistrationColumn = result.error &&
            (result.error.code === '42703' || result.error.code === 'PGRST204' || result.error.code === 'PGRST200') &&
            /registration_mode|registration_capacity|internal_registration_deadline/i.test(result.error.message || '');
          if (missingOptionalRegistrationColumn && !useLegacyColumns) {
            console.warn('Hapn events: using compatible legacy registration fields until Phase 8 schema is activated.');
            useLegacyColumns = true;
            rows.length = 0;
            offset = 0;
            continue;
          }
          if (result.error) return { data: null, error: result.error };
          const page = result.data || [];
          rows.push(...page);
          if (page.length < pageSize) break;
          offset += pageSize;
        }
        return { data: rows, error: null };
      };

      const timeout = new Promise((_, reject) =>
        setTimeout(() => reject(new Error('Events request timed out')), 10000)
      );

      const { data, error } = await Promise.race([loadEvents(), timeout]);
      if (error) throw error;

      state.events = data || [];
      renderHomeCalendar();
      renderList();
      renderNextUp();
    } catch (error) {
      console.warn('Hapn event loading failed:', error && (error.code || error.name) || 'unknown');
      showListError('Events could not be loaded right now. Please refresh and try again.');
    }
  }

  /* ---------- details page ---------- */
  function detailHtml(ev) {
    const status = CE.eventStatus(ev);
    const link = CE.httpsUrl(ev.registration_link);
    const canRegister = CE.registrationOpen(ev) && link;
    const internalOpen = ev.registration_mode === 'internal' && status === 'upcoming' &&
      (!ev.internal_registration_deadline || Date.parse(ev.internal_registration_deadline) > Date.now());
    const cta = isInternship(ev)
      ? (canRegister
        ? '<a class="btn btn-primary btn-lg" href="' + CE.esc(link) + '" target="_blank" rel="noopener noreferrer">Apply Now</a><small>Opens the internship application form or careers page in a new tab.</small>'
        : '<span class="btn btn-lg btn-disabled" aria-disabled="true">' + (status !== 'upcoming' ? 'This internship has closed' : (link ? 'Applications closed' : 'Application link unavailable')) + '</span>')
      : (ev.registration_mode === 'internal'
        ? (internalOpen
          ? '<button class="btn btn-primary btn-lg" type="button" id="hapn-register-button" data-event-id="' + CE.esc(ev.id) + '">Register with Hapn</button><small>For active students with a verified college email. <a href="/my-registrations/">My registrations</a></small>'
          : '<span class="btn btn-lg btn-disabled" aria-disabled="true">' + (status !== 'upcoming' ? 'This event has ended' : 'Registration closed') + '</span>')
        : (canRegister
          ? '<a class="btn btn-primary btn-lg" href="' + CE.esc(link) + '" target="_blank" rel="noopener noreferrer">Register</a><small>Opens the registration form in a new tab.</small>'
          : '<span class="btn btn-lg btn-disabled" aria-disabled="true">' + (status !== 'upcoming' ? 'This event has ended' : 'Registration closed') + '</span>'));

    // Treat empty values and literal "undefined"/"null" from older records as missing.
    const cleanValue = (value) => {
      const text = String(value == null ? '' : value).trim();
      return !text || /^(undefined|null|n\/a)$/i.test(text) ? '' : text;
    };
    const date = cleanValue(ev.date);
    const time = cleanValue(ev.time);
    const venue = cleanValue(ev.venue);
    const collegeName = cleanValue((state.colleges.find(col => col.id === ev.college_id) || {}).name);
    const organizer = cleanValue(ev.organizer);
    const deadline = cleanValue(ev.registration_deadline);
    const rows = [
      ['DATE', date ? CE.formatDate(date) + (cleanValue(ev.end_date) ? ' – ' + CE.formatDate(ev.end_date) : '') : ''],
      ['TIME', time ? CE.formatTime(time) + (cleanValue(ev.end_time) ? ' – ' + CE.formatTime(ev.end_time) : '') : ''],
      ['VENUE', venue],
      ['COLLEGE', collegeName],
      ['ORGANIZER', organizer],
      [isInternship(ev) ? '📨 Apply by' : '📝 Register by', deadline ? CE.formatDate(deadline) : '']
    ].filter((row) => cleanValue(row[1]));

    return '' +
      '<div class="detail">' +
        (ev.poster_url ? '<div class="detail-poster"><img src="' + CE.esc(CE.posterSrc(ev.poster_url)) + '" alt="' + CE.esc(ev.title) + ' event poster" loading="eager" decoding="async" fetchpriority="high" width="1200" height="1500"></div>' : '') +
        '<div class="detail-info">' +
          '<div class="detail-pills"><span class="pill">' + CE.esc(ev.category || 'College event') + '</span>' + (status !== 'upcoming' ? '<span class="pill pill-ended">Ended</span>' : (ev.date ? (function(){ const d=new Date(String(ev.date).slice(0,10)+'T00:00:00'); const t=new Date(); t.setHours(0,0,0,0); const n=Math.ceil((d-t)/86400000); return '<span class="pill pill-countdown">' + (n > 0 ? 'Starts in ' + n + (n===1?' day':' days') : (n===0?'Today':'Upcoming')) + '</span>'; })() : '')) + '</div>' +
          '<h1>' + CE.esc(ev.title) + '</h1>' +
          (ev.short_description ? '<p class="detail-subtitle">' + CE.esc(ev.short_description) + '</p>' : '') +
          '<dl class="info-list">' + rows.map((r) => '<div><span class="info-icon" aria-hidden="true">' + (r[0] === 'DATE' ? '▦' : r[0] === 'TIME' ? '◷' : r[0] === 'VENUE' ? '⌖' : r[0] === 'COLLEGE' ? '♙' : r[0] === 'ORGANIZER' ? '♙' : '📝') + '</span><span class="info-copy"><dt>' + r[0] + '</dt><dd>' + CE.esc(r[1]) + '</dd></span></div>').join('') + '</dl>' +
          '<div class="detail-quick-actions">' +
            '<a href="https://calendar.google.com/calendar/render?action=TEMPLATE&text=' + encodeURIComponent(ev.title) + '&dates=' + encodeURIComponent(String(ev.date || '').replace(/-/g, '') + 'T' + String(ev.time || '00:00:00').replace(/:/g, '').slice(0,6).padEnd(6,'0') + '/' + String(ev.end_date || ev.date || '').replace(/-/g, '') + 'T' + String(ev.end_time || ev.time || '23:59:00').replace(/:/g, '').slice(0,6).padEnd(6,'0')) + '&details=' + encodeURIComponent(ev.description || ev.short_description || '') + '&location=' + encodeURIComponent(ev.venue || '') + '" target="_blank" rel="noopener noreferrer" class="detail-outline-btn">▦ &nbsp; Add to calendar</a>' +
            '<a href="https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent(ev.venue || ev.title) + '" target="_blank" rel="noopener noreferrer" class="detail-outline-btn">⌖ &nbsp; Get directions</a>' +
          '</div>' +
          '<h2 class="detail-text-title">About this event</h2>' +
          '<p class="detail-text">' + CE.esc(ev.description || ev.short_description || 'More event details will be announced soon.') + '</p>' +
          (cleanValue(ev.organizer) ? '<section class="detail-organizers"><h2 class="detail-text-title">Who’s organizing</h2><div class="organizer-card"><span class="organizer-avatar">' + CE.esc(String(ev.organizer).trim().charAt(0).toUpperCase()) + '</span><span class="organizer-copy"><strong>' + CE.esc(ev.organizer) + '</strong><small>Event organizer</small></span></div></section>' : '') +
          '<div class="detail-cta">' + cta + '<button class="register-share-icon share-button" type="button" data-share-url="/event/?id=' + encodeURIComponent(ev.id) + '" data-share-title="' + CE.esc(ev.title) + ' – Hapn" data-share-image="' + CE.esc(CE.posterSrc(ev.poster_url)) + '" data-share-text="' + CE.esc('Check out ' + ev.title + ' on Hapn!') + '" aria-label="Share this event" title="Share event"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m22 2-7 20-4-9-9-4Z"/><path d="M22 2 11 13"/></svg></button></div>' +
          '<p class="event-report-link"><a class="detail-outline-btn" href="/send-message/?source=event_report&id=' + encodeURIComponent(ev.id) + '&college=' + encodeURIComponent(ev.college_id || '') + '&label=' + encodeURIComponent(ev.title) + '">Report an issue with this event</a></p>' +
        '</div>' +
      '</div>';
  }

  async function initDetail() {
    const box = document.getElementById('event-detail');
    const notFound = (msg) => { box.innerHTML = '<div class="empty"><p class="empty-title">' + CE.esc(msg) + '</p><p><a href="/events/">Browse all events</a></p></div>'; };

    const pathMatch = location.pathname.match(/\/event\/[^/]+-([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/?$/i);
    const legacyPathMatch = location.pathname.match(/\/event-([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.html$/i);
    const id = new URLSearchParams(location.search).get('id') || (pathMatch ? pathMatch[1] : (legacyPathMatch ? legacyPathMatch[1] : ''));
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) return notFound('Event not found.');

    const problem = CE.setupProblem();
    if (problem) return notFound(problem);

    const { data: collegeRows } = await publicDb.from('colleges').select('id,name').eq('is_active', true);
    state.colleges = collegeRows || [];
    const { data, error } = await publicDb.from('events').select('*').eq('id', id).maybeSingle();
    if (error) { console.warn('Hapn event detail unavailable:', error.code || 'unknown'); return notFound('This event could not be loaded. Please try again.'); }
    if (!data) return notFound('Event not found.');

    await (window.HapnCollegeSelection?.ready || Promise.resolve());
    const selectedCollege = window.HapnCollegeSelection?.get?.() || '';
    if (data.visibility_scope !== 'all' && (!selectedCollege || !sameCollege(data.college_id, selectedCollege))) {
      return notFound('This event is only available to students from its college. Choose the matching college to view it.');
    }

    document.title = data.title + ' – Hapn';

    const canonical = document.getElementById('canonical-link');
    if (canonical) canonical.href = location.origin + eventPath(data);

    let description = document.querySelector('meta[name="description"]');
    if (!description) {
      description = document.createElement('meta');
      description.name = 'description';
      document.head.appendChild(description);
    }
    description.content = String(data.short_description || data.description || 'View college event details and registration on Hapn.').slice(0, 160);

    const ogTitle = document.querySelector('meta[property="og:title"]');
    if (ogTitle) ogTitle.content = data.title + ' – Hapn';
    const ogDescription = document.querySelector('meta[property="og:description"]');
    if (ogDescription) ogDescription.content = description.content;
    const ogImage = document.querySelector('meta[property="og:image"]');
    const twitterImage = document.querySelector('meta[name="twitter:image"]');
    const sharePoster = data.poster_url ? CE.posterSrc(data.poster_url) : 'https://hapn.info/assets/images/og-image.png';
    const absoluteSharePoster = new URL(sharePoster, location.origin).href;
    if (ogImage) ogImage.content = absoluteSharePoster;
    if (twitterImage) twitterImage.content = absoluteSharePoster;
    const ogImageAlt = document.querySelector('meta[property="og:image:alt"]');
    if (ogImageAlt) ogImageAlt.content = data.title + ' event poster';
    const ogUrl = document.querySelector('meta[property="og:url"]');
    if (ogUrl) ogUrl.content = canonical ? canonical.href : location.href;
    const twitterTitle = document.querySelector('meta[name="twitter:title"]');
    if (twitterTitle) twitterTitle.content = data.title + ' – Hapn';
    const twitterDescription = document.querySelector('meta[name="twitter:description"]');
    if (twitterDescription) twitterDescription.content = description.content;

    const existingLd = document.getElementById('event-jsonld');
    if (existingLd) existingLd.remove();
    const ld = document.createElement('script');
    ld.id = 'event-jsonld';
    ld.type = 'application/ld+json';
    ld.textContent = JSON.stringify({
      '@context': 'https://schema.org',
      '@type': 'Event',
      name: data.title,
      description: String(data.description || data.short_description || '').slice(0, 500),
      startDate: data.date + (data.time ? 'T' + data.time : ''),
      endDate: data.end_date ? data.end_date + (data.end_time ? 'T' + data.end_time : '') : undefined,
      location: data.venue ? { '@type': 'Place', name: data.venue } : undefined,
      image: data.poster_url ? [CE.posterSrc(data.poster_url)] : undefined,
      url: canonical ? canonical.href : location.href,
      eventStatus: 'https://schema.org/EventScheduled'
    });
    document.head.appendChild(ld);

    box.innerHTML = detailHtml(data);
    const registerButton = document.getElementById('hapn-register-button');
    if (registerButton) registerButton.addEventListener('click', async () => {
      const button = registerButton;
      button.disabled = true;
      button.textContent = 'Checking account…';
      try {
        const authDb = window.sb || publicDb;
        const { data: userData, error: userError } = await authDb.auth.getUser();
        if (userError) throw userError;
        if (!userData?.user) {
          location.href = '/login/?next=' + encodeURIComponent(location.pathname + location.search);
          return;
        }
        button.textContent = 'Registering…';
        const { data: result, error } = await authDb.rpc('register_for_event', { p_event_id: data.id });
        if (error) throw error;
        button.textContent = 'Registered ✓';
        button.classList.remove('btn-primary');
        button.classList.add('btn-disabled');
        const note = document.createElement('small');
        note.textContent = 'Your seat is confirmed. ';
        const linkToList = document.createElement('a');
        linkToList.href = '/my-registrations/';
        linkToList.textContent = 'View my registrations';
        note.appendChild(linkToList);
        button.insertAdjacentElement('afterend', note);
      } catch (error) {
        button.disabled = false;
        button.textContent = 'Register with Hapn';
        const message = document.createElement('small');
        message.className = 'registration-error';
        message.setAttribute('role', 'alert');
        message.textContent = error?.message || 'Could not complete your registration. Please try again.';
        button.insertAdjacentElement('afterend', message);
      }
    });
    const ctaBar = box.querySelector('.detail-cta');
    if (ctaBar) ctaBar.setAttribute('data-registration-label', (CE.registrationOpen(data) && CE.httpsUrl(data.registration_link)) ? 'Registration open' : (CE.eventStatus(data) !== 'upcoming' ? 'Event ended' : 'Registration closed'));
  }

  const page = document.body.getAttribute('data-page');
  if (page === 'home' || page === 'events') initList();
  if (page === 'event') initDetail();
})();
