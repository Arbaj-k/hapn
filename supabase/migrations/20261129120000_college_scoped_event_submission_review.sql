-- Scope event submission review to each College Admin's assigned college.
begin;

alter table public.event_submissions
  add column if not exists college_id uuid references public.colleges(id) on delete set null;

create index if not exists event_submissions_college_status_created_idx
  on public.event_submissions (college_id, status, created_at desc);

drop policy if exists "Admins can review submissions" on public.event_submissions;
drop policy if exists "Super admins review event submissions" on public.event_submissions;
drop policy if exists "College admins review own college event submissions" on public.event_submissions;

create policy "College admins review own college event submissions"
  on public.event_submissions
  for select
  to authenticated
  using (
    public.is_real_campus_user()
    and (
      public.is_super_admin()
      or (public.is_college_admin() and college_id = public.current_college_id())
    )
  );

create policy "College admins update own college event submissions"
  on public.event_submissions
  for update
  to authenticated
  using (
    public.is_real_campus_user()
    and (
      public.is_super_admin()
      or (public.is_college_admin() and college_id = public.current_college_id())
    )
  )
  with check (
    public.is_real_campus_user()
    and (
      public.is_super_admin()
      or (public.is_college_admin() and college_id = public.current_college_id())
    )
  );

create policy "College admins delete own college event submissions"
  on public.event_submissions
  for delete
  to authenticated
  using (
    public.is_real_campus_user()
    and (
      public.is_super_admin()
      or (public.is_college_admin() and college_id = public.current_college_id())
    )
  );

commit;
