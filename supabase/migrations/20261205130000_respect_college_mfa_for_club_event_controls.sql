-- College Admin club-event controls follow the per-college MFA policy.
-- The shared guard still requires an active account and a live session; it
-- requires AAL2 only when this college's MFA policy is Required.
begin;
create or replace function public.set_club_event_publish_policy(p_club_id uuid,p_direct_publish boolean)
returns boolean language plpgsql security definer set search_path=''
as $fn$
declare v_college uuid; v_before boolean;
begin
  v_college := public.require_live_college_admin_aal2();
  if not exists(select 1 from public.clubs c where c.id=p_club_id and c.college_id=v_college) then
    raise exception 'Club is outside your college' using errcode='42501';
  end if;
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

create or replace function public.list_college_club_event_policies()
returns table(club_id uuid,club_name text,direct_publish boolean)
language plpgsql stable security definer set search_path=''
as $fn$
declare v_college uuid;
begin
  v_college := public.require_live_college_admin_aal2();
  return query
    select c.id,c.name,coalesce(pol.direct_publish,false)
    from public.clubs c left join public.club_event_publish_policies pol on pol.club_id=c.id
    where c.college_id=v_college order by c.name;
end;
$fn$;
revoke all on function public.list_college_club_event_policies() from public,anon;
grant execute on function public.list_college_club_event_policies() to authenticated;
commit;
