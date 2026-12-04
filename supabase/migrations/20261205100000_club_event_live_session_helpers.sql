-- SECURITY DEFINER helpers keep membership/session checks out of caller ACL paths.
begin;
create or replace function public.is_live_club_lead_for_club(p_club_id uuid)
returns boolean language sql stable security definer set search_path=''
as $fn$
  select
    auth.uid() is not null
    and coalesce(auth.jwt()->>'aal','')='aal2'
    and exists (
      select 1 from auth.sessions s
      where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=auth.uid()
    )
    and exists (
      select 1 from public.club_memberships m
      join public.clubs c on c.id=m.club_id and c.status='approved'
      join public.colleges co on co.id=c.college_id and co.is_active=true
      where m.club_id=p_club_id and m.user_id=auth.uid()
        and m.status='active' and m.club_role='lead'
    );
$fn$;
revoke all on function public.is_live_club_lead_for_club(uuid) from public,anon;
grant execute on function public.is_live_club_lead_for_club(uuid) to authenticated;

create or replace function public.is_live_club_lead_for_college_folder(p_folder text)
returns boolean language sql stable security definer set search_path=''
as $fn$
  select exists (
    select 1 from public.club_memberships m
    join public.clubs c on c.id=m.club_id and c.status='approved'
    join public.colleges co on co.id=c.college_id and co.is_active=true
    where m.user_id=auth.uid() and m.status='active' and m.club_role='lead'
      and c.college_id::text=p_folder
  )
  and auth.uid() is not null and coalesce(auth.jwt()->>'aal','')='aal2'
  and exists (
    select 1 from auth.sessions s
    where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=auth.uid()
  );
$fn$;
revoke all on function public.is_live_club_lead_for_college_folder(text) from public,anon;
grant execute on function public.is_live_club_lead_for_college_folder(text) to authenticated;

drop policy if exists "Club leads read own club events" on public.events;
create policy "Club leads read own club events" on public.events
for select to authenticated
using (public.is_live_club_lead_for_club(club_id));

drop policy if exists "Club leads create own club events" on public.events;
create policy "Club leads create own club events" on public.events
for insert to authenticated
with check (
  public.is_live_club_lead_for_club(club_id)
  and exists (
    select 1 from public.clubs c
    left join public.club_event_publish_policies pol on pol.club_id=c.id
    where c.id=events.club_id and c.college_id=events.college_id
      and events.is_published=coalesce(pol.direct_publish,false)
      and events.club_review_status=case when coalesce(pol.direct_publish,false) then 'approved' else 'pending' end
  )
);

drop policy if exists "Club leads update own club events" on public.events;
create policy "Club leads update own club events" on public.events
for update to authenticated
using (public.is_live_club_lead_for_club(club_id))
with check (
  public.is_live_club_lead_for_club(club_id)
  and exists (
    select 1 from public.clubs c
    left join public.club_event_publish_policies pol on pol.club_id=c.id
    where c.id=events.club_id and c.college_id=events.college_id
      and events.is_published=coalesce(pol.direct_publish,false)
      and events.club_review_status=case when coalesce(pol.direct_publish,false) then 'approved' else 'pending' end
  )
);

drop policy if exists "Club leads upload own event posters" on storage.objects;
create policy "Club leads upload own event posters" on storage.objects
for insert to authenticated
with check (
  bucket_id='event-posters'
  and public.is_live_club_lead_for_college_folder((storage.foldername(name))[1])
);
drop policy if exists "Club leads update own event posters" on storage.objects;
create policy "Club leads update own event posters" on storage.objects
for update to authenticated
using (
  bucket_id='event-posters'
  and public.is_live_club_lead_for_college_folder((storage.foldername(name))[1])
)
with check (
  bucket_id='event-posters'
  and public.is_live_club_lead_for_college_folder((storage.foldername(name))[1])
);
drop policy if exists "Club leads delete own event posters" on storage.objects;
create policy "Club leads delete own event posters" on storage.objects
for delete to authenticated
using (
  bucket_id='event-posters'
  and public.is_live_club_lead_for_college_folder((storage.foldername(name))[1])
);
commit;
