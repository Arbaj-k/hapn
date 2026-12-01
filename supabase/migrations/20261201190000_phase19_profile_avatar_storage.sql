-- Phase 19: public student avatar storage with owner-scoped writes.
-- Public reads are intentional: Hapn public student profiles and Campus Board
-- cards display avatar images. Upload, replace, and delete remain owner-scoped.
begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'profile-avatars',
  'profile-avatars',
  true,
  2097152,
  array['image/jpeg','image/png','image/webp']::text[]
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'profile-avatars'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active = true
  )
  and storage.filename(name) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
);

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'profile-avatars'
  and owner_id = (select auth.uid())::text
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active = true
  )
)
with check (
  bucket_id = 'profile-avatars'
  and owner_id = (select auth.uid())::text
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active = true
  )
  and storage.filename(name) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
);

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'profile-avatars'
  and owner_id = (select auth.uid())::text
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active = true
  )
);

commit;
