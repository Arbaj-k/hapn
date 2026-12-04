-- Club-owned events with college-controlled publishing permissions.
-- Requires the Phase 7 clubs schema and the multi-college event policies.
begin;

alter table public.events
  add column if not exists club_id uuid references public.clubs(id) on delete set null,
  add column if not exists club_review_status text not null default 'approved',
  add column if not exists club_review_note text;

alter table public.events drop constraint if exists events_club_review_status_check;
alter table public.events add constraint events_club_review_status_check
  check (club_review_status in ('pending','approved','rejected'));

create index if not exists events_club_recent_idx
  on public.events(club_id, created_at desc) where club_id is not null;

create table if not exists public.club_event_publish_policies (
  club_id uuid primary key references public.clubs(id) on delete cascade,
  direct_publish boolean not null default false,
  updated_by uuid not null references auth.users(id) on delete restrict,
  updated_at timestamptz not null default now()
);
alter table public.club_event_publish_policies enable row level security;
revoke all on public.club_event_publish_policies from public, anon, authenticated, service_role;

create or replace function public.is_my_club_event_admin()
returns boolean
language sql stable security definer set search_path = ''
as $fn$
  select exists (
    select 1
    from public.club_memberships m
    join public.clubs c on c.id=m.club_id and c.status='approved'
    join public.colleges co on co.id=c.college_id and co.is_active=true
    where m.user_id=(select auth.uid())
      and m.status='active' and m.club_role='lead'
  );
$fn$;
revoke all on function public.is_my_club_event_admin() from public, anon;
grant execute on function public.is_my_club_event_admin() to authenticated;

create or replace function public.my_managed_clubs()
returns table(club_id uuid, club_name text, college_id uuid, direct_publish boolean)
language sql stable security definer set search_path = ''
as $fn$
  select c.id,c.name,c.college_id,coalesce(pol.direct_publish,false)
  from public.club_memberships m
  join public.clubs c on c.id=m.club_id and c.status='approved'
  join public.colleges co on co.id=c.college_id and co.is_active=true
  left join public.club_event_publish_policies pol on pol.club_id=c.id
  where m.user_id=(select auth.uid()) and m.status='active' and m.club_role='lead'
  order by c.name;
$fn$;
revoke all on function public.my_managed_clubs() from public, anon;
grant execute on function public.my_managed_clubs() to authenticated;

create or replace function public.set_club_event_publish_policy(p_club_id uuid,p_direct_publish boolean)
returns boolean
language plpgsql security definer set search_path = ''
as $fn$
declare v_college uuid;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','') <> 'aal2' then
    raise exception 'AAL2 College Admin session required' using errcode='42501';
  end if;
  if not exists(select 1 from auth.sessions s where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=auth.uid()) then
    raise exception 'Live admin session required' using errcode='42501';
  end if;
  select c.college_id into v_college from public.clubs c
    where c.id=p_club_id and public.current_user_is_college_admin_for_college(c.college_id);
  if v_college is null then raise exception 'Club is outside your college' using errcode='42501'; end if;
  insert into public.club_event_publish_policies(club_id,direct_publish,updated_by,updated_at)
  values(p_club_id,p_direct_publish,auth.uid(),now())
  on conflict(club_id) do update set direct_publish=excluded.direct_publish,
    updated_by=excluded.updated_by,updated_at=now();
  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(auth.uid(),'clubs.event_publish_policy.updated','club_event_publish_policies',p_club_id::text,null,
    jsonb_build_object('direct_publish',p_direct_publish));
  return true;
end;
$fn$;
revoke all on function public.set_club_event_publish_policy(uuid,boolean) from public, anon;
grant execute on function public.set_club_event_publish_policy(uuid,boolean) to authenticated;

create or replace function public.list_college_club_event_policies()
returns table(club_id uuid,club_name text,direct_publish boolean)
language plpgsql stable security definer set search_path = ''
as $fn$
declare v_college uuid;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','') <> 'aal2' then
    raise exception 'AAL2 College Admin session required' using errcode='42501';
  end if;
  v_college := public.require_live_college_admin_aal2();
  return query
    select c.id,c.name,coalesce(pol.direct_publish,false)
    from public.clubs c left join public.club_event_publish_policies pol on pol.club_id=c.id
    where c.college_id=v_college order by c.name;
end;
$fn$;
revoke all on function public.list_college_club_event_policies() from public, anon;
grant execute on function public.list_college_club_event_policies() to authenticated;

create or replace function public.review_club_event(p_event_id uuid,p_approved boolean,p_note text default null)
returns boolean
language plpgsql security definer set search_path = ''
as $fn$
declare v_college uuid; v_club uuid; v_before text;
begin
  v_college := public.require_live_college_admin_aal2();
  select e.club_id,e.club_review_status into v_club,v_before
  from public.events e where e.id=p_event_id and e.college_id=v_college and e.club_id is not null
  for update;
  if not found then raise exception 'Club event not found in your college' using errcode='42501'; end if;
  update public.events set
    club_review_status=case when p_approved then 'approved' else 'rejected' end,
    club_review_note=left(coalesce(p_note,''),1000),
    is_published=p_approved,
    updated_at=now()
  where id=p_event_id;
  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(auth.uid(),case when p_approved then 'club_event.approved' else 'club_event.rejected' end,
    'events',p_event_id::text,jsonb_build_object('club_review_status',v_before),
    jsonb_build_object('club_id',v_club,'club_review_status',case when p_approved then 'approved' else 'rejected' end));
  return true;
end;
$fn$;
revoke all on function public.review_club_event(uuid,boolean,text) from public, anon;
grant execute on function public.review_club_event(uuid,boolean,text) to authenticated;

-- Keep existing Super Admin and College Admin policies. Add a narrow policy for
-- active club leads: only their own club, only in its college, and only using
-- the publication mode granted by that college's administrator.
drop policy if exists "Club leads create own club events" on public.events;
create policy "Club leads create own club events" on public.events
for insert to authenticated
with check (
  club_id is not null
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
  exists (
    select 1 from public.club_memberships m
    where m.club_id=events.club_id and m.user_id=(select auth.uid())
      and m.status='active' and m.club_role='lead'
  )
)
with check (
  exists (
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

-- Extend the existing registration roster to active club leads for their own events.
create or replace function public.college_event_registration_roster(p_event_id uuid)
returns table(
  registration_id uuid,student_name text,department text,registered_at timestamptz,
  registration_status text,cancelled_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $fn$
declare v_uid uuid:=auth.uid(); v_session uuid; v_college uuid; v_club uuid;
begin
  if v_uid is null then raise exception 'Authentication required' using errcode='42501'; end if;
  begin v_session:=nullif(auth.jwt()->>'session_id','')::uuid;
  exception when invalid_text_representation then v_session:=null; end;
  if v_session is null or not exists(select 1 from auth.sessions s where s.id=v_session and s.user_id=v_uid) then
    raise exception 'Live admin session required' using errcode='42501';
  end if;
  select e.college_id,e.club_id into v_college,v_club from public.events e where e.id=p_event_id;
  if not found then raise exception 'Event not found' using errcode='P0002'; end if;
  if exists(select 1 from public.profiles p where p.user_id=v_uid and p.role='college_admin'
    and p.is_active=true and p.college_id=v_college)
    and coalesce(auth.jwt()->>'aal','')='aal2' then
    null;
  elsif exists(select 1 from public.club_memberships m where m.club_id=v_club
    and m.user_id=v_uid and m.status='active' and m.club_role='lead') then
    null;
  else raise exception 'College Admin or owning Club Lead access required' using errcode='42501';
  end if;
  return query
    select r.id,coalesce(nullif(p.full_name,''),'Hapn student'),p.department,
      r.registered_at,r.status,r.cancelled_at
    from public.event_registrations r join public.profiles p on p.user_id=r.user_id
    where r.event_id=p_event_id order by r.registered_at desc;
end;
$fn$;
revoke all on function public.college_event_registration_roster(uuid) from public, anon;
grant execute on function public.college_event_registration_roster(uuid) to authenticated;

commit;
