-- Phase 7: keep production profile-avatar Storage permissions reproducible.
-- Public reads are intentional for public student profile cards. Writes are restricted
-- to active student accounts and UUID-named image files inside the owner's folder.
begin;

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'profile-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and storage.filename(name) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
    and exists (
      select 1 from public.profiles p
      where p.user_id = (select auth.uid())
        and p.role = 'student'
        and p.is_active is true
    )
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'profile-avatars'
    and owner_id = (select auth.uid())::text
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and exists (
      select 1 from public.profiles p
      where p.user_id = (select auth.uid())
        and p.role = 'student'
        and p.is_active is true
    )
  )
  with check (
    bucket_id = 'profile-avatars'
    and owner_id = (select auth.uid())::text
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and storage.filename(name) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
    and exists (
      select 1 from public.profiles p
      where p.user_id = (select auth.uid())
        and p.role = 'student'
        and p.is_active is true
    )
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'profile-avatars'
    and owner_id = (select auth.uid())::text
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and exists (
      select 1 from public.profiles p
      where p.user_id = (select auth.uid())
        and p.role = 'student'
        and p.is_active is true
    )
  );

commit;
