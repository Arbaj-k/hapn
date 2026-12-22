-- Reassert the College Admin event-write authorization contract.
-- College-owned events may have club_id NULL. Keep tenant scope, active role,
-- the per-college MFA policy, and a live Supabase Auth session mandatory.
begin;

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

-- Ensure the events table still runs the trigger that honors the per-college
-- MFA Required/Off setting on administrator writes.
drop trigger if exists require_admin_aal2_events on public.events;
create trigger require_admin_aal2_events
  before insert or update or delete on public.events
  for each row
  execute function public.require_admin_aal2_for_sensitive_writes();

-- Poster uploads must use the current college's folder and the same live-session
-- / per-college MFA check as the event row itself.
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
