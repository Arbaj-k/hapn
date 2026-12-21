-- Honor the per-college College Admin MFA setting for event and poster access.
-- The earlier event RLS policies hard-coded AAL2, even after the MFA policy
-- migration introduced is_live_aal2_admin() to support a college-level Off
-- setting. Keep tenant scope and live-session validation in every policy.
begin;

alter policy "College admins read own events" on public.events
  using (
    public.is_college_admin()
    and college_id = (select public.current_college_id())
    and (select public.is_live_aal2_admin())
  );

alter policy "College admins insert own events" on public.events
  with check (
    public.is_college_admin()
    and college_id = (select public.current_college_id())
    and (select public.is_live_aal2_admin())
  );

alter policy "College admins update own events" on public.events
  using (
    public.is_college_admin()
    and college_id = (select public.current_college_id())
    and (select public.is_live_aal2_admin())
  )
  with check (
    public.is_college_admin()
    and college_id = (select public.current_college_id())
    and (select public.is_live_aal2_admin())
  );

alter policy "College admins delete own events" on public.events
  using (
    public.is_college_admin()
    and college_id = (select public.current_college_id())
    and (select public.is_live_aal2_admin())
  );

alter policy "College admins upload own posters" on storage.objects
  with check (
    bucket_id = 'event-posters'
    and public.is_college_admin()
    and (storage.foldername(name))[1] = (select public.current_college_id())::text
    and (select public.is_live_aal2_admin())
  );

alter policy "College admins update own posters" on storage.objects
  using (
    bucket_id = 'event-posters'
    and public.is_college_admin()
    and (storage.foldername(name))[1] = (select public.current_college_id())::text
    and (select public.is_live_aal2_admin())
  )
  with check (
    bucket_id = 'event-posters'
    and public.is_college_admin()
    and (storage.foldername(name))[1] = (select public.current_college_id())::text
    and (select public.is_live_aal2_admin())
  );

alter policy "College admins delete own posters" on storage.objects
  using (
    bucket_id = 'event-posters'
    and public.is_college_admin()
    and (storage.foldername(name))[1] = (select public.current_college_id())::text
    and (select public.is_live_aal2_admin())
  );

commit;
