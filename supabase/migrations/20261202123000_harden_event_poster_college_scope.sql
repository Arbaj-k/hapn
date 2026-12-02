-- Forward hardening for existing deployments: close the legacy broad MFA policies
-- that otherwise OR together with the college-folder policies on storage.objects.
-- Public poster reads remain unchanged. Admin writes require AAL2 and tenant scope.

begin;

-- Public event reads remain available; replace the old legacy-admin global
-- policies with MFA-gated, college-scoped policies for all privileged operations.
drop policy if exists "Admins with MFA can read all events" on public.events;
drop policy if exists "Admins with MFA can insert events" on public.events;
drop policy if exists "Admins with MFA can update events" on public.events;
drop policy if exists "Admins with MFA can delete events" on public.events;

drop policy if exists "Super admins read all events" on public.events;
drop policy if exists "College admins read own events" on public.events;
drop policy if exists "Super admins insert events" on public.events;
drop policy if exists "College admins insert own events" on public.events;
drop policy if exists "Super admins update events" on public.events;
drop policy if exists "College admins update own events" on public.events;
drop policy if exists "Super admins delete events" on public.events;
drop policy if exists "College admins delete own events" on public.events;

create policy "Super admins read all events" on public.events
  for select to authenticated
  using (public.is_super_admin() and (select auth.jwt() ->> 'aal') = 'aal2');
create policy "College admins read own events" on public.events
  for select to authenticated
  using (public.is_college_admin() and college_id = public.current_college_id()
    and (select auth.jwt() ->> 'aal') = 'aal2');
create policy "Super admins insert events" on public.events
  for insert to authenticated
  with check (public.is_super_admin() and (select auth.jwt() ->> 'aal') = 'aal2');
create policy "College admins insert own events" on public.events
  for insert to authenticated
  with check (public.is_college_admin() and college_id = public.current_college_id()
    and (select auth.jwt() ->> 'aal') = 'aal2');
create policy "Super admins update events" on public.events
  for update to authenticated
  using (public.is_super_admin() and (select auth.jwt() ->> 'aal') = 'aal2')
  with check (public.is_super_admin() and (select auth.jwt() ->> 'aal') = 'aal2');
create policy "College admins update own events" on public.events
  for update to authenticated
  using (public.is_college_admin() and college_id = public.current_college_id()
    and (select auth.jwt() ->> 'aal') = 'aal2')
  with check (public.is_college_admin() and college_id = public.current_college_id()
    and (select auth.jwt() ->> 'aal') = 'aal2');
create policy "Super admins delete events" on public.events
  for delete to authenticated
  using (public.is_super_admin() and (select auth.jwt() ->> 'aal') = 'aal2');
create policy "College admins delete own events" on public.events
  for delete to authenticated
  using (public.is_college_admin() and college_id = public.current_college_id()
    and (select auth.jwt() ->> 'aal') = 'aal2');

drop policy if exists "Admins with MFA can upload event posters" on storage.objects;
drop policy if exists "Admins with MFA can update event posters" on storage.objects;
drop policy if exists "Admins with MFA can delete event posters" on storage.objects;

drop policy if exists "Super admins upload posters" on storage.objects;
drop policy if exists "College admins upload own posters" on storage.objects;
drop policy if exists "Super admins update posters" on storage.objects;
drop policy if exists "College admins update own posters" on storage.objects;
drop policy if exists "Super admins delete posters" on storage.objects;
drop policy if exists "College admins delete own posters" on storage.objects;

create policy "Super admins upload posters" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'event-posters'
    and public.is_super_admin()
    and (select auth.jwt() ->> 'aal') = 'aal2'
  );

create policy "College admins upload own posters" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'event-posters'
    and public.is_college_admin()
    and (storage.foldername(name))[1] = public.current_college_id()::text
    and (select auth.jwt() ->> 'aal') = 'aal2'
  );

create policy "Super admins update posters" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'event-posters'
    and public.is_super_admin()
    and (select auth.jwt() ->> 'aal') = 'aal2'
  )
  with check (
    bucket_id = 'event-posters'
    and public.is_super_admin()
    and (select auth.jwt() ->> 'aal') = 'aal2'
  );

create policy "College admins update own posters" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'event-posters'
    and public.is_college_admin()
    and (storage.foldername(name))[1] = public.current_college_id()::text
    and (select auth.jwt() ->> 'aal') = 'aal2'
  )
  with check (
    bucket_id = 'event-posters'
    and public.is_college_admin()
    and (storage.foldername(name))[1] = public.current_college_id()::text
    and (select auth.jwt() ->> 'aal') = 'aal2'
  );

create policy "Super admins delete posters" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'event-posters'
    and public.is_super_admin()
    and (select auth.jwt() ->> 'aal') = 'aal2'
  );

create policy "College admins delete own posters" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'event-posters'
    and public.is_college_admin()
    and (storage.foldername(name))[1] = public.current_college_id()::text
    and (select auth.jwt() ->> 'aal') = 'aal2'
  );

commit;
