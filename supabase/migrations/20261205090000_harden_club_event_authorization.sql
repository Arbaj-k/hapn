-- Require live AAL2 sessions for club-lead event writes and allow leads to read
-- only their own club's draft/pending events.
begin;
drop policy if exists "Club leads read own club events" on public.events;
create policy "Club leads read own club events" on public.events
for select to authenticated
using (
  exists (
    select 1 from public.club_memberships m
    where m.club_id=events.club_id and m.user_id=(select auth.uid())
      and m.status='active' and m.club_role='lead'
  )
);

drop policy if exists "Club leads create own club events" on public.events;
create policy "Club leads create own club events" on public.events
for insert to authenticated
with check (
  (select auth.jwt()->>'aal')='aal2'
  and exists(select 1 from auth.sessions s where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=auth.uid())
  and club_id is not null
  and exists (
    select 1 from public.clubs c
    join public.club_memberships m on m.club_id=c.id
    left join public.club_event_publish_policies pol on pol.club_id=c.id
    where c.id=events.club_id and c.college_id=events.college_id
      and c.status='approved' and m.user_id=(select auth.uid())
      and m.status='active' and m.club_role='lead'
      and events.is_published=coalesce(pol.direct_publish,false)
      and events.club_review_status=case when coalesce(pol.direct_publish,false) then 'approved' else 'pending' end
  )
);

drop policy if exists "Club leads update own club events" on public.events;
create policy "Club leads update own club events" on public.events
for update to authenticated
using (
  (select auth.jwt()->>'aal')='aal2'
  and exists(select 1 from auth.sessions s where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=auth.uid())
  and exists (
    select 1 from public.club_memberships m
    where m.club_id=events.club_id and m.user_id=(select auth.uid())
      and m.status='active' and m.club_role='lead'
  )
)
with check (
  (select auth.jwt()->>'aal')='aal2'
  and exists(select 1 from auth.sessions s where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=auth.uid())
  and exists (
    select 1 from public.clubs c
    join public.club_memberships m on m.club_id=c.id
    left join public.club_event_publish_policies pol on pol.club_id=c.id
    where c.id=events.club_id and c.college_id=events.college_id
      and c.status='approved' and m.user_id=(select auth.uid())
      and m.status='active' and m.club_role='lead'
      and events.is_published=coalesce(pol.direct_publish,false)
      and events.club_review_status=case when coalesce(pol.direct_publish,false) then 'approved' else 'pending' end
  )
);
commit;
