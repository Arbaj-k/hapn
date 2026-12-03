-- Cache per-statement auth/role lookups in the events RLS policies.
-- Preserve the existing role, college-scope, and MFA (aal2) predicates.
alter policy "College admins delete own events" on public.events
  using ((select public.is_college_admin())
    and college_id = (select public.current_college_id())
    and (select auth.jwt() ->> 'aal') = 'aal2');
alter policy "College admins insert own events" on public.events
  with check ((select public.is_college_admin())
    and college_id = (select public.current_college_id())
    and (select auth.jwt() ->> 'aal') = 'aal2');
alter policy "College admins read own events" on public.events
  using ((select public.is_college_admin())
    and college_id = (select public.current_college_id())
    and (select auth.jwt() ->> 'aal') = 'aal2');
alter policy "College admins update own events" on public.events
  using ((select public.is_college_admin())
    and college_id = (select public.current_college_id())
    and (select auth.jwt() ->> 'aal') = 'aal2')
  with check ((select public.is_college_admin())
    and college_id = (select public.current_college_id())
    and (select auth.jwt() ->> 'aal') = 'aal2');
alter policy "Super admins delete events" on public.events
  using ((select public.is_super_admin())
    and (select auth.jwt() ->> 'aal') = 'aal2');
alter policy "Super admins insert events" on public.events
  with check ((select public.is_super_admin())
    and (select auth.jwt() ->> 'aal') = 'aal2');
alter policy "Super admins read all events" on public.events
  using ((select public.is_super_admin())
    and (select auth.jwt() ->> 'aal') = 'aal2');
alter policy "Super admins update events" on public.events
  using ((select public.is_super_admin())
    and (select auth.jwt() ->> 'aal') = 'aal2')
  with check ((select public.is_super_admin())
    and (select auth.jwt() ->> 'aal') = 'aal2');
