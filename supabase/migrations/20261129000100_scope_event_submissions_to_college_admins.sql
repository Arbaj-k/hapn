-- Scope event submission moderation to each college while preserving Super Admin access.
alter table public.event_submissions
  add column if not exists college_id uuid references public.colleges(id) on delete set null;
create index if not exists event_submissions_college_status_created_idx
  on public.event_submissions(college_id,status,created_at desc);

drop policy if exists "Admins can review submissions" on public.event_submissions;
drop policy if exists "Super admins review event submissions" on public.event_submissions;
drop policy if exists "College admins read own event submissions" on public.event_submissions;
drop policy if exists "College admins review own event submissions" on public.event_submissions;
drop policy if exists "Public can submit events" on public.event_submissions;

create policy "Super admins review event submissions"
on public.event_submissions for all to authenticated
using (public.is_super_admin())
with check (public.is_super_admin());

create policy "College admins read own event submissions"
on public.event_submissions for select to authenticated
using (public.is_college_admin() and college_id = public.current_college_id());

create policy "College admins review own event submissions"
on public.event_submissions for update to authenticated
using (public.is_college_admin() and college_id = public.current_college_id())
with check (public.is_college_admin() and college_id = public.current_college_id());

create policy "Public can submit events"
on public.event_submissions for insert to anon, authenticated
with check (
  status = 'pending'
  and reviewed_at is null
  and college_id is not null
  and exists (select 1 from public.colleges c where c.id = college_id and c.is_active = true)
);
