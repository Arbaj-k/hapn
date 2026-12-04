-- College-wise MFA policy for College Admin accounts.
-- Super Admin MFA remains mandatory. Missing policy rows fail closed to Required.
begin;

create table if not exists public.college_admin_mfa_settings (
  college_id uuid primary key references public.colleges(id) on delete cascade,
  mfa_required boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.college_admin_mfa_settings enable row level security;
revoke all on public.college_admin_mfa_settings from public, anon, authenticated, service_role;

create or replace function public.is_college_admin_mfa_required(p_college_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select s.mfa_required from public.college_admin_mfa_settings s where s.college_id = p_college_id),
    true
  );
$$;
revoke all on function public.is_college_admin_mfa_required(uuid) from public, anon;
-- Internal helper only; browser clients use the self-scoped RPC below.

create or replace function public.is_my_college_admin_mfa_required()
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_role text;
  v_active boolean;
  v_college_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select p.role,p.is_active,p.college_id
    into v_role,v_active,v_college_id
  from public.profiles p where p.user_id = auth.uid();
  if v_role <> 'college_admin' or v_active is not true or v_college_id is null
     or not exists(select 1 from public.colleges c where c.id=v_college_id and c.is_active is true) then
    raise exception 'Active College Admin profile required' using errcode = '42501';
  end if;
  return public.is_college_admin_mfa_required(v_college_id);
end;
$$;
revoke all on function public.is_my_college_admin_mfa_required() from public, anon;
grant execute on function public.is_my_college_admin_mfa_required() to authenticated;

-- Existing Phase 4 verification RPCs call this helper. Keep live-session
-- validation but make AAL2 conditional only for active College Admins whose
-- Super Admin-configured college policy is Off. Super Admin remains AAL2-only.
create or replace function public.is_live_aal2_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from auth.sessions s
      where s.id::text=(select auth.jwt())->>'session_id'
        and s.user_id=(select auth.uid())
        and (s.not_after is null or s.not_after>pg_catalog.now())
        and (
          (s.aal::text='aal2' and (select auth.jwt())->>'aal'='aal2')
          or exists (
            select 1 from public.profiles p
            where p.user_id=(select auth.uid())
              and p.role='college_admin' and p.is_active is true
              and exists(select 1 from public.colleges c where c.id=p.college_id and c.is_active is true)
              and not public.is_college_admin_mfa_required(p.college_id)
          )
        )
    );
$$;
revoke all on function public.is_live_aal2_admin() from public, anon;
grant execute on function public.is_live_aal2_admin() to authenticated;

-- Preserve the current Auth session and college-active checks while making the
-- MFA requirement configurable per College Admin's assigned college.
create or replace function public.require_live_college_admin_aal2()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_session uuid;
  v_college uuid;
begin
  if v_uid is null then
    raise exception 'College Admin authentication required' using errcode = '42501';
  end if;
  v_session := nullif(auth.jwt()->>'session_id','')::uuid;
  if v_session is null or not exists (
    select 1 from auth.sessions s where s.id=v_session and s.user_id=v_uid
  ) then
    raise exception 'Live session required' using errcode = '42501';
  end if;
  select p.college_id into v_college
  from public.profiles p
  join public.colleges c on c.id=p.college_id and c.is_active=true
  where p.user_id=v_uid and p.role='college_admin' and p.is_active=true;
  if v_college is null then
    raise exception 'Active College Admin required' using errcode = '42501';
  end if;
  if public.is_college_admin_mfa_required(v_college)
     and coalesce(auth.jwt()->>'aal','') <> 'aal2' then
    raise exception 'AAL2 session required by this college security policy' using errcode = '42501';
  end if;
  return v_college;
end; 
$$;
revoke all on function public.require_live_college_admin_aal2() from public, anon, authenticated;

create or replace function public.get_college_admin_mfa_policies()
returns table(college_id uuid,college_name text,mfa_required boolean,has_override boolean)
language plpgsql
security definer
set search_path = ''
as $$
declare v_actor uuid;
begin
  v_actor := public.require_live_super_admin_aal2();
  return query
  select c.id,c.name,
         coalesce(s.mfa_required,true),
         s.college_id is not null
  from public.colleges c
  left join public.college_admin_mfa_settings s on s.college_id=c.id
  order by c.name;
end;
$$;
revoke all on function public.get_college_admin_mfa_policies() from public, anon;
grant execute on function public.get_college_admin_mfa_policies() to authenticated;

create or replace function public.set_college_admin_mfa_policy(p_college_id uuid,p_mfa_required boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid;
  v_before boolean;
begin
  v_actor := public.require_live_super_admin_aal2();
  if p_college_id is null or p_mfa_required is null then
    raise exception 'College and MFA policy are required' using errcode = '22023';
  end if;
  if not exists(select 1 from public.colleges c where c.id=p_college_id) then
    raise exception 'College not found' using errcode = 'P0002';
  end if;
  select s.mfa_required into v_before
  from public.college_admin_mfa_settings s where s.college_id=p_college_id;
  insert into public.college_admin_mfa_settings(college_id,mfa_required,updated_by,updated_at)
  values(p_college_id,p_mfa_required,v_actor,now())
  on conflict(college_id) do update
    set mfa_required=excluded.mfa_required,updated_by=excluded.updated_by,updated_at=excluded.updated_at;
  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(v_actor,'college_admin.mfa_policy.updated','college_admin_mfa_settings',p_college_id::text,
    case when v_before is null then null else jsonb_build_object('mfa_required',v_before) end,
    jsonb_build_object('mfa_required',p_mfa_required));
  return p_mfa_required;
end;
$$;
revoke all on function public.set_college_admin_mfa_policy(uuid,boolean) from public, anon;
grant execute on function public.set_college_admin_mfa_policy(uuid,boolean) to authenticated;

create or replace function public.require_admin_aal2_for_sensitive_writes()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
  v_active boolean;
  v_college_id uuid;
  v_profile_found boolean := false;
  v_admin_actor boolean := false;
  v_mfa_required boolean := true;
begin
  if auth.uid() is null then
    if tg_op='DELETE' then return old; end if;
    return new;
  end if;
  select p.role,p.is_active,p.college_id
    into v_role,v_active,v_college_id
  from public.profiles p where p.user_id=auth.uid();
  v_profile_found := found;
  if v_profile_found then
    if v_role in ('super_admin','college_admin') then
      if v_active is not true then
        raise exception 'Inactive administrator accounts cannot perform privileged writes' using errcode='42501';
      end if;
      v_admin_actor := true;
    end if;
  else
    select exists(select 1 from public.admins a where a.user_id=auth.uid() and a.role='admin')
      into v_admin_actor;
  end if;
  if v_admin_actor then
    if v_role='college_admin' then
      v_mfa_required := public.is_college_admin_mfa_required(v_college_id);
    else
      v_mfa_required := true;
    end if;
    if v_mfa_required and coalesce(auth.jwt()->>'aal','')<>'aal2' then
      raise exception 'Two-step verification is required for administrator changes' using errcode='42501';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
revoke all on function public.require_admin_aal2_for_sensitive_writes() from public, anon, authenticated;


-- College Admin event roster follows the same per-college MFA policy while
-- preserving role, active college, tenant boundary and live-session checks.
create or replace function public.college_event_registration_roster(p_event_id uuid)
returns table(
  registration_id uuid,student_name text,department text,registered_at timestamptz,
  registration_status text,cancelled_at timestamptz
)
language plpgsql stable security definer set search_path=''
as $$
declare
  v_user uuid:=auth.uid();
  v_session uuid;
  v_college uuid;
begin
  if v_user is null then
    raise exception 'College Admin session required' using errcode='42501';
  end if;
  begin v_session:=nullif(auth.jwt()->>'session_id','')::uuid;
  exception when invalid_text_representation then v_session:=null; end;
  if v_session is null or not exists(select 1 from auth.sessions s where s.id=v_session and s.user_id=v_user) then
    raise exception 'Live admin session required' using errcode='42501';
  end if;
  select p.college_id into v_college from public.profiles p
    join public.colleges c on c.id=p.college_id and c.is_active is true
    where p.user_id=v_user and p.role='college_admin' and p.is_active is true;
  if v_college is null then raise exception 'Active College Admin access required' using errcode='42501'; end if;
  if public.is_college_admin_mfa_required(v_college)
     and coalesce(auth.jwt()->>'aal','')<>'aal2' then
    raise exception 'AAL2 is required by this college security policy' using errcode='42501';
  end if;
  if not exists(select 1 from public.events e where e.id=p_event_id and e.college_id=v_college) then
    raise exception 'Event not found in your college' using errcode='42501';
  end if;
  return query
    select r.id,coalesce(nullif(p.full_name,''),'Hapn student'),p.department,
           r.registered_at,r.status,r.cancelled_at
    from public.event_registrations r join public.profiles p on p.user_id=r.user_id
    where r.event_id=p_event_id order by r.registered_at desc;
end
$$;
revoke all on function public.college_event_registration_roster(uuid) from public,anon;
grant execute on function public.college_event_registration_roster(uuid) to authenticated;

commit;
