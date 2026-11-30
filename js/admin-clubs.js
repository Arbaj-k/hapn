(function () {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const form = $('club-form');
  const notice = $('clubs-notice');
  const list = $('clubs-list');
  const membershipList = $('club-memberships-list');
  let currentUser = null;
  let currentCollegeId = null;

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
        if (!window.confirm('Delete "' + club.name + '" and its membership records?')) return;
        const { error: deleteError } = await sb.from('clubs').delete().eq('id', club.id);
        if (deleteError) { show('Could not delete this club. Check its status and try again.', 'warn'); return; }
        show('Club deleted.', 'success'); await loadClubs();
      });
      actions.append(edit, remove); article.append(heading, meta, desc, actions); list.append(article);
    });
  }
  async function loadMemberships() {
    membershipList.textContent = 'Loading membership requests…';
    const { data, error } = await sb.from('club_memberships')
      .select('id,user_id,status,club_role,created_at,clubs(name)')
      .order('created_at', { ascending: false });
    if (error) {
      membershipList.textContent = 'Membership requests are unavailable.';
      return;
    }
    membershipList.replaceChildren();
    if (!data || !data.length) {
      const empty = document.createElement('p');
      empty.className = 'muted'; empty.textContent = 'No membership requests yet.';
      membershipList.append(empty); return;
    }
    data.forEach((membership) => {
      const item = document.createElement('article');
      item.className = 'card';
      const title = document.createElement('h3');
      title.textContent = membership.clubs && membership.clubs.name ? membership.clubs.name : 'Club membership';
      const detail = document.createElement('p');
      detail.className = 'hint';
      detail.textContent = 'Student ID: ' + membership.user_id.slice(0, 8) + '… · ' + membership.status + ' · ' + membership.club_role;
      const actions = document.createElement('div');
      actions.className = 'row-actions';
      if (membership.status === 'pending') {
        const approve = document.createElement('button');
        approve.type = 'button'; approve.className = 'btn btn-primary'; approve.textContent = 'Approve';
        approve.addEventListener('click', () => updateMembership(membership, { status: 'active' }));
        actions.append(approve);
      }
      if (membership.status === 'active') {
        const role = document.createElement('select');
        role.setAttribute('aria-label', 'Club role for ' + membership.user_id.slice(0, 8));
        ['member', 'officer', 'lead'].forEach((value) => {
          const option = document.createElement('option'); option.value = value;
          option.textContent = value.charAt(0).toUpperCase() + value.slice(1);
          option.selected = value === membership.club_role; role.append(option);
        });
        role.addEventListener('change', () => updateMembership(membership, { club_role: role.value }));
        actions.append(role);
      }
      if (membership.status !== 'removed' && membership.status !== 'left') {
        const remove = document.createElement('button');
        remove.type = 'button'; remove.className = 'btn btn-outline'; remove.textContent = 'Remove';
        remove.addEventListener('click', () => updateMembership(membership, { status: 'removed' }));
        actions.append(remove);
      }
      item.append(title, detail, actions); membershipList.append(item);
    });
  }
  async function updateMembership(membership, changes) {
    const { error } = await sb.from('club_memberships').update(changes).eq('id', membership.id);
    if (error) { show('Could not update this membership. Your access has not changed.', 'warn'); return; }
    show('Membership updated.', 'success');
    await loadMemberships();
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
  document.addEventListener('DOMContentLoaded', async () => {
    currentUser = await CE.auth.requireAdmin();
    if (!currentUser) return;
    if (!CE.currentProfile || CE.currentProfile.role !== 'college_admin') {
      $('admin-content').hidden = false;
      show('Club management is available to College Admins. Super Admin can manage clubs from the Super Admin control centre.', 'warn');
      form.hidden = true; return;
    }
    const collegeResult = await sb.rpc('current_college_id');
    if (collegeResult.error || !collegeResult.data) {
      show('Your assigned college could not be verified. Club management is unavailable.', 'warn');
      $('gate').hidden = true; $('admin-content').hidden = false; form.hidden = true; return;
    }
    currentCollegeId = collegeResult.data;
    $('gate').hidden = true; $('admin-content').hidden = false;
    await loadClubs();
    await loadMemberships();
  });
})();