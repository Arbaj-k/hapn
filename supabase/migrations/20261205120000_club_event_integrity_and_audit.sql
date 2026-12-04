-- Preserve event ownership and strengthen audit/MFA checks.
begin;
alter table public.events drop constraint if exists events_club_id_fkey;
alter table public.events add constraint events_club_id_fkey
  foreign key (club_id) references public.clubs(id) on delete restrict;

create or replace function public.is_my_club_event_admin()
returns boolean language sql stable security definer set search_path=''
as $fn$
  select exists (
    select 1 from public.club_memberships m
    join public.clubs c on c.id=m.club_id and c.status='approved'
    join public.colleges co on co.id=c.college_id and co.is_active=true
    where m.user_id=(select auth.uid()) and m.status='active' and m.club_role='lead'
  );
$fn$;
revoke all on function public.is_my_club_event_admin() from public,anon;
grant execute on function public.is_my_club_event_admin() to authenticated;

create or replace function public.set_club_event_publish_policy(p_club_id uuid,p_direct_publish boolean)
returns boolean language plpgsql security definer set search_path=''
as $fn$
declare v_college uuid; v_before boolean;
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
  select pol.direct_publish into v_before from public.club_event_publish_policies pol where pol.club_id=p_club_id;
  insert into public.club_event_publish_policies(club_id,direct_publish,updated_by,updated_at)
  values(p_club_id,p_direct_publish,auth.uid(),now())
  on conflict(club_id) do update set direct_publish=excluded.direct_publish,
    updated_by=excluded.updated_by,updated_at=now();
  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(auth.uid(),'clubs.event_publish_policy.updated','club_event_publish_policies',p_club_id::text,
    jsonb_build_object('direct_publish',coalesce(v_before,false)),
    jsonb_build_object('direct_publish',p_direct_publish));
  return true;
end;
$fn$;
revoke all on function public.set_club_event_publish_policy(uuid,boolean) from public,anon;
grant execute on function public.set_club_event_publish_policy(uuid,boolean) to authenticated;

create or replace function public.college_event_registration_roster(p_event_id uuid)
returns table(
  registration_id uuid,student_name text,department text,registered_at timestamptz,
  registration_status text,cancelled_at timestamptz
)
language plpgsql stable security definer set search_path=''
as $fn$
declare v_uid uuid:=auth.uid(); v_session uuid; v_college uuid; v_club uuid;
begin
  if v_uid is null or coalesce(auth.jwt()->>'aal','')<>'aal2' then
    raise exception 'AAL2 admin or Club Lead session required' using errcode='42501';
  end if;
  begin v_session:=nullif(auth.jwt()->>'session_id','')::uuid;
  exception when invalid_text_representation then v_session:=null; end;
  if v_session is null or not exists(select 1 from auth.sessions s where s.id=v_session and s.user_id=v_uid) then
    raise exception 'Live admin session required' using errcode='42501';
  end if;
  select e.college_id,e.club_id into v_college,v_club from public.events e where e.id=p_event_id;
  if not found then raise exception 'Event not found' using errcode='P0002'; end if;
  if exists(select 1 from public.profiles p join public.colleges c on c.id=p.college_id and c.is_active=true
    where p.user_id=v_uid and p.role='college_admin' and p.is_active=true and p.college_id=v_college) then
    null;
  elsif exists(select 1 from public.club_memberships m join public.clubs c on c.id=m.club_id and c.status='approved'
    where m.club_id=v_club and m.user_id=v_uid and m.status='active' and m.club_role='lead') then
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
revoke all on function public.college_event_registration_roster(uuid) from public,anon;
grant execute on function public.college_event_registration_roster(uuid) to authenticated;
commit;
