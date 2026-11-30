-- Phase 7: secure College Admin staff invitation and lifecycle RPCs.
-- Review-only. Apply only after explicit production activation approval.
begin;

-- A delegated staff account is bound to one college at a time.
create unique index if not exists college_staff_one_active_college_per_user_idx
  on public.college_staff(user_id)
  where status in ('active','suspended');

drop index if exists public.college_staff_one_pending_invite_email_idx;
create unique index if not exists college_staff_one_pending_invite_email_global_idx
  on public.college_staff_invitations(lower(email))
  where status='pending';

create or replace function public.issue_college_staff_invitation(
  p_email text,
  p_token_hash text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $issue_staff_invite$
declare
  v_college uuid := public.require_live_college_admin_aal2();
  v_email text := lower(trim(coalesce(p_email,'')));
  v_id uuid;
begin
  if v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
     or length(v_email) > 254 then
    raise exception 'A valid staff email is required' using errcode = '22023';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'Invalid invitation token digest' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.college_staff s
    join auth.users u on u.id=s.user_id
    where lower(u.email)=v_email and s.status in ('active','suspended')
  ) then
    raise exception 'This person already has a staff membership' using errcode = '23505';
  end if;
  perform 1 from public.colleges where id=v_college for update;
  if (select count(*) from public.college_staff_invitations
      where college_id=v_college and created_at > now()-interval '1 hour') >= 10 then
    raise exception 'Staff invitation rate limit reached' using errcode = 'P0001';
  end if;
  -- The pending-email uniqueness rule is global across colleges, so expire
  -- stale invitations for this email globally before issuing a replacement.
  update public.college_staff_invitations set status='expired'
    where lower(email)=v_email and status='pending' and expires_at<=now();
  insert into public.college_staff_invitations(email,college_id,permissions,token_hash,invited_by,expires_at)
  values(v_email,v_college,array['clubs_manage']::text[],p_token_hash,auth.uid(),now()+interval '7 days')
  returning id into v_id;

  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(auth.uid(),'college_staff.invitation.created','college_staff_invitations',v_id::text,null,
    jsonb_build_object('college_id',v_college,'email',v_email,'permissions',array['clubs_manage'],'expires_in_days',7));
  return jsonb_build_object('invitation_id',v_id,'expires_in_days',7);
end;
$issue_staff_invite$;

create or replace function public.revoke_college_staff_invitation(p_invitation_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $revoke_staff_invite$
declare
  v_college uuid := public.require_live_college_admin_aal2();
  v_invite public.college_staff_invitations%rowtype;
begin
  update public.college_staff_invitations
    set status='revoked'
    where id=p_invitation_id and college_id=v_college and status='pending'
    returning * into v_invite;
  if not found then return false; end if;
  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(auth.uid(),'college_staff.invitation.revoked','college_staff_invitations',v_invite.id::text,
    jsonb_build_object('status','pending','email',v_invite.email),
    jsonb_build_object('status','revoked','college_id',v_college));
  return true;
end;
$revoke_staff_invite$;

create or replace function public.set_college_staff_status(p_staff_id uuid,p_status text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $set_staff_status$
declare
  v_college uuid := public.require_live_college_admin_aal2();
  v_staff public.college_staff%rowtype;
begin
  if p_status is null or p_status not in ('active','suspended','revoked') then
    raise exception 'Unsupported staff status' using errcode = '22023';
  end if;
  select * into v_staff from public.college_staff
    where id=p_staff_id and college_id=v_college for update;
  if not found or v_staff.status='revoked' then return false; end if;
  if v_staff.status=p_status then return true; end if;
  update public.college_staff set status=p_status,updated_at=now() where id=v_staff.id;
  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(auth.uid(),'college_staff.status.changed','college_staff',v_staff.id::text,
    jsonb_build_object('status',v_staff.status,'college_id',v_college,'permissions',v_staff.permissions),
    jsonb_build_object('status',p_status,'college_id',v_college,'permissions',v_staff.permissions));
  return true;
end;
$set_staff_status$;

create or replace function public.list_college_staff_management()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $list_staff_management$
declare
  v_college uuid := public.require_live_college_admin_aal2();
  v_staff jsonb;
  v_invites jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'user_id',s.user_id,'email',u.email,'status',s.status,
    'permissions',s.permissions,'created_at',s.created_at,'updated_at',s.updated_at
  ) order by s.created_at desc),'[]'::jsonb)
  into v_staff
  from public.college_staff s join auth.users u on u.id=s.user_id
  where s.college_id=v_college;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',i.id,'email',i.email,'status',case when i.status='pending' and i.expires_at<=now() then 'expired' else i.status end,'permissions',i.permissions,
    'expires_at',i.expires_at,'created_at',i.created_at
  ) order by i.created_at desc),'[]'::jsonb)
  into v_invites
  from public.college_staff_invitations i
  where i.college_id=v_college and i.status in ('pending','accepted','revoked','expired')
    and i.created_at > now()-interval '90 days';

  return jsonb_build_object('staff',v_staff,'invitations',v_invites);
end;
$list_staff_management$;

revoke all on function public.issue_college_staff_invitation(text,text) from public,anon;
revoke all on function public.revoke_college_staff_invitation(uuid) from public,anon;
revoke all on function public.set_college_staff_status(uuid,text) from public,anon;
revoke all on function public.list_college_staff_management() from public,anon;
grant execute on function public.issue_college_staff_invitation(text,text) to authenticated;
grant execute on function public.revoke_college_staff_invitation(uuid) to authenticated;
grant execute on function public.set_college_staff_status(uuid,text) to authenticated;
grant execute on function public.list_college_staff_management() to authenticated;


-- Staff may manage Clubs only from a live AAL2 session, never from a stale token.
create or replace function public.current_college_staff_has_permission_for_college(
  p_college_id uuid,
  p_permission text
)
returns boolean
language sql stable security definer
set search_path = ''
as $staff_aal2_scope$
  select coalesce(auth.jwt()->>'aal','') = 'aal2'
    and exists (
      select 1 from auth.sessions s
      where s.id = nullif(auth.jwt()->>'session_id','')::uuid
        and s.user_id = (select auth.uid())
    )
    and exists (
      select 1 from public.college_staff s
      join public.colleges c on c.id=s.college_id and c.is_active=true
      join public.profiles p on p.user_id=s.user_id and p.is_active=true
      where s.user_id=(select auth.uid())
        and s.college_id=p_college_id
        and s.status='active'
        and p_permission=any(s.permissions)
    );
$staff_aal2_scope$;
revoke all on function public.current_college_staff_has_permission_for_college(uuid,text) from public,anon;
grant execute on function public.current_college_staff_has_permission_for_college(uuid,text) to authenticated;

create or replace function public.current_college_staff_has_permission(p_permission text)
returns boolean
language sql stable security definer
set search_path = ''
as $staff_aal2_any_scope$
  select coalesce(auth.jwt()->>'aal','') = 'aal2'
    and exists (
      select 1 from auth.sessions s
      where s.id = nullif(auth.jwt()->>'session_id','')::uuid
        and s.user_id = (select auth.uid())
    )
    and exists (
      select 1 from public.college_staff s
      join public.colleges c on c.id=s.college_id and c.is_active=true
      join public.profiles p on p.user_id=s.user_id and p.is_active=true
      where s.user_id=(select auth.uid())
        and s.status='active'
        and p_permission=any(s.permissions)
    );
$staff_aal2_any_scope$;
revoke all on function public.current_college_staff_has_permission(text) from public,anon;
grant execute on function public.current_college_staff_has_permission(text) to authenticated;

create or replace function public.current_college_staff_clubs_context()
returns jsonb
language sql stable security definer
set search_path = ''
as $staff_clubs_context$
  select jsonb_build_object('college_id',s.college_id,'permission','clubs_manage')
  from public.college_staff s
  join public.colleges c on c.id=s.college_id and c.is_active=true
  join public.profiles p on p.user_id=s.user_id and p.is_active=true
  where s.user_id=(select auth.uid()) and s.status='active'
    and 'clubs_manage'=any(s.permissions)
  limit 1;
$staff_clubs_context$;
revoke all on function public.current_college_staff_clubs_context() from public,anon;
grant execute on function public.current_college_staff_clubs_context() to authenticated;

commit;
