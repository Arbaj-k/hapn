-- Repair the live consolidated event policies so College Admin writes honor
-- the configured per-college MFA policy. Production's policy names are the
-- consolidated "Authenticated admins ..." names (not the older split names).
-- College-owned events may have club_id NULL; tenant and live-session checks
-- remain mandatory. Super Admin remains AAL2-only.
begin;

alter policy "Authenticated admins read events" on public.events
  using (
    (public.is_college_admin()
      and college_id = (select public.current_college_id())
      and (select public.is_live_aal2_admin()))
    or (public.is_super_admin()
      and (select auth.jwt()->>'aal') = 'aal2')
  );

alter policy "Authenticated admins insert events" on public.events
  with check (
    (public.is_college_admin()
      and college_id = (select public.current_college_id())
      and (select public.is_live_aal2_admin()))
    or (public.is_super_admin()
      and (select auth.jwt()->>'aal') = 'aal2')
  );

alter policy "Authenticated admins update events" on public.events
  using (
    (public.is_college_admin()
      and college_id = (select public.current_college_id())
      and (select public.is_live_aal2_admin()))
    or (public.is_super_admin()
      and (select auth.jwt()->>'aal') = 'aal2')
  )
  with check (
    (public.is_college_admin()
      and college_id = (select public.current_college_id())
      and (select public.is_live_aal2_admin()))
    or (public.is_super_admin()
      and (select auth.jwt()->>'aal') = 'aal2')
  );

alter policy "Authenticated admins delete events" on public.events
  using (
    (public.is_college_admin()
      and college_id = (select public.current_college_id())
      and (select public.is_live_aal2_admin()))
    or (public.is_super_admin()
      and (select auth.jwt()->>'aal') = 'aal2')
  );

-- Reattach the administrator-write guard. Its implementation enforces the
-- active profile and the configured College Admin MFA Required/Off setting.
drop trigger if exists require_admin_aal2_events on public.events;
create trigger require_admin_aal2_events
  before insert or update or delete on public.events
  for each row
  execute function public.require_admin_aal2_for_sensitive_writes();

-- Poster uploads use the same college-scoped live-session/MFA authorization.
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
