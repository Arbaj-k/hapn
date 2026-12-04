-- Permit active club leads to upload event posters into their own college folder.
begin;
drop policy if exists "Club leads upload own event posters" on storage.objects;
create policy "Club leads upload own event posters" on storage.objects
for insert to authenticated
with check (
  bucket_id='event-posters'
  and (select auth.jwt()->>'aal')='aal2'
  and exists (
    select 1 from public.club_memberships m
    join public.clubs c on c.id=m.club_id and c.status='approved'
    where m.user_id=(select auth.uid()) and m.status='active' and m.club_role='lead'
      and c.college_id::text=(storage.foldername(name))[1]
  )
);
drop policy if exists "Club leads update own event posters" on storage.objects;
create policy "Club leads update own event posters" on storage.objects
for update to authenticated
using (
  bucket_id='event-posters'
  and (select auth.jwt()->>'aal')='aal2'
  and exists (
    select 1 from public.club_memberships m
    join public.clubs c on c.id=m.club_id and c.status='approved'
    where m.user_id=(select auth.uid()) and m.status='active' and m.club_role='lead'
      and c.college_id::text=(storage.foldername(name))[1]
  )
)
with check (
  bucket_id='event-posters'
  and (select auth.jwt()->>'aal')='aal2'
  and exists (
    select 1 from public.club_memberships m
    join public.clubs c on c.id=m.club_id and c.status='approved'
    where m.user_id=(select auth.uid()) and m.status='active' and m.club_role='lead'
      and c.college_id::text=(storage.foldername(name))[1]
  )
);
drop policy if exists "Club leads delete own event posters" on storage.objects;
create policy "Club leads delete own event posters" on storage.objects
for delete to authenticated
using (
  bucket_id='event-posters'
  and (select auth.jwt()->>'aal')='aal2'
  and exists (
    select 1 from public.club_memberships m
    join public.clubs c on c.id=m.club_id and c.status='approved'
    where m.user_id=(select auth.uid()) and m.status='active' and m.club_role='lead'
      and c.college_id::text=(storage.foldername(name))[1]
  )
);
commit;
