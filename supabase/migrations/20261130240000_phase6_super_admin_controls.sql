-- Phase 6: guarded maintenance-mode configuration and additional audit coverage.
-- This is configuration only: it does not block public traffic or change Cloudflare routing.
begin;

do $preflight$
begin
  if to_regclass('public.admin_audit_log') is null then
    raise exception 'Apply Phase 2 admin audit foundation before Phase 6 controls';
  end if;
  if to_regclass('public.profiles') is null or to_regclass('auth.sessions') is null then
    raise exception 'Profiles and Auth sessions are required for Phase 6 controls';
  end if;
end
$preflight$;

create table if not exists public.platform_settings (
  setting_key text primary key check (setting_key = 'maintenance_mode'),
  setting_value jsonb not null default '{"enabled":false}'::jsonb,
  updated_by uuid,
  updated_at timestamptz not null default pg_catalog.now(),
  constraint platform_settings_maintenance_value check (
    setting_value ? 'enabled' and jsonb_typeof(setting_value->'enabled') = 'boolean'
  )
);

alter table public.platform_settings enable row level security;
revoke all on table public.platform_settings from public, anon, authenticated, service_role;

create or replace function public.require_live_super_admin_aal2()
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_session_id uuid;
begin
  if v_user_id is null then
    raise exception 'Super Admin authentication required' using errcode = '42501';
  end if;
  if coalesce(auth.jwt()->>'aal','') <> 'aal2' then
    raise exception 'AAL2 is required for this action' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.user_id = v_user_id and p.role = 'super_admin' and p.is_active is true
  ) then
    raise exception 'Active Super Admin access required' using errcode = '42501';
  end if;
  begin
    v_session_id := nullif(auth.jwt()->>'session_id','')::uuid;
  exception when invalid_text_representation then
    v_session_id := null;
  end;
  if v_session_id is null or not exists (
    select 1 from auth.sessions s where s.id = v_session_id and s.user_id = v_user_id
  ) then
    raise exception 'A live Auth session is required' using errcode = '42501';
  end if;
  return v_user_id;
end
$function$;
revoke all on function public.require_live_super_admin_aal2() from public, anon, authenticated;

create or replace function public.get_platform_maintenance_mode()
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid;
  v_enabled boolean;
begin
  v_actor := public.require_live_super_admin_aal2();
  select (setting_value->>'enabled')::boolean into v_enabled
  from public.platform_settings where setting_key = 'maintenance_mode';
  return coalesce(v_enabled,false);
end
$function$;
revoke all on function public.get_platform_maintenance_mode() from public, anon;
grant execute on function public.get_platform_maintenance_mode() to authenticated;

create or replace function public.set_platform_maintenance_mode(p_enabled boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid;
begin
  v_actor := public.require_live_super_admin_aal2();
  insert into public.platform_settings(setting_key,setting_value,updated_by,updated_at)
  values ('maintenance_mode',jsonb_build_object('enabled',p_enabled),v_actor,pg_catalog.now())
  on conflict (setting_key) do update
    set setting_value = excluded.setting_value,
        updated_by = excluded.updated_by,
        updated_at = excluded.updated_at;
  return p_enabled;
end
$function$;
revoke all on function public.set_platform_maintenance_mode(boolean) from public, anon;
grant execute on function public.set_platform_maintenance_mode(boolean) to authenticated;

create or replace function public.audit_phase6_platform_setting()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.admin_audit_log(
    actor_user_id,action,target_table,target_id,before_data,after_data
  ) values (
    auth.uid(),
    'platform_settings.maintenance_mode_changed',
    'platform_settings',
    new.setting_key,
    case when tg_op = 'INSERT' then null else jsonb_build_object('enabled',(old.setting_value->>'enabled')::boolean) end,
    jsonb_build_object('enabled',(new.setting_value->>'enabled')::boolean)
  );
  return new;
end
$function$;
revoke all on function public.audit_phase6_platform_setting() from public, anon, authenticated;
drop trigger if exists platform_settings_admin_audit on public.platform_settings;
create trigger platform_settings_admin_audit
after insert or update on public.platform_settings
for each row execute function public.audit_phase6_platform_setting();

-- Authenticated browser writes are audited with auth.uid(). Service-role writes
-- are intentionally not attributed to a null actor; privileged API actions must
-- write their actor-aware audit record explicitly.
create or replace function public.capture_phase6_admin_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_old jsonb;
  v_new jsonb;
  v_before jsonb;
  v_after jsonb;
  v_id text;
  v_op text := lower(tg_op);
begin
  if auth.uid() is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;
  if tg_op <> 'INSERT' then v_old := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then v_new := to_jsonb(new); end if;
  if tg_table_name = 'events' then
    v_id := coalesce(v_new->>'id',v_old->>'id');
    v_before := case when v_old is null then null else jsonb_build_object(
      'title',v_old->>'title','college_id',v_old->>'college_id','date',v_old->>'date',
      'end_date',v_old->>'end_date','is_published',v_old->>'is_published') end;
    v_after := case when v_new is null then null else jsonb_build_object(
      'title',v_new->>'title','college_id',v_new->>'college_id','date',v_new->>'date',
      'end_date',v_new->>'end_date','is_published',v_new->>'is_published') end;
  elsif tg_table_name = 'admin_invitations' then
    v_id := coalesce(v_new->>'id',v_old->>'id');
    v_before := case when v_old is null then null else jsonb_build_object(
      'college_id',v_old->>'college_id','status',v_old->>'status',
      'expires_at',v_old->>'expires_at','invited_by',v_old->>'invited_by',
      'accepted_at',v_old->>'accepted_at') end;
    v_after := case when v_new is null then null else jsonb_build_object(
      'college_id',v_new->>'college_id','status',v_new->>'status',
      'expires_at',v_new->>'expires_at','invited_by',v_new->>'invited_by',
      'accepted_at',v_new->>'accepted_at') end;
  else
    raise exception 'Unsupported Phase 6 audit source: %',tg_table_name;
  end if;
  if v_before is not distinct from v_after then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;
  insert into public.admin_audit_log(
    actor_user_id,action,target_table,target_id,before_data,after_data
  ) values (
    auth.uid(),tg_table_name||'.'||v_op,tg_table_name,v_id,v_before,v_after
  );
  if tg_op = 'DELETE' then return old; end if;
  return new;
end
$function$;
revoke all on function public.capture_phase6_admin_audit() from public, anon, authenticated;

drop trigger if exists events_phase6_admin_audit on public.events;
create trigger events_phase6_admin_audit
after insert or update or delete on public.events
for each row execute function public.capture_phase6_admin_audit();

drop trigger if exists admin_invitations_phase6_admin_audit on public.admin_invitations;
create trigger admin_invitations_phase6_admin_audit
after insert or update or delete on public.admin_invitations
for each row execute function public.capture_phase6_admin_audit();


-- Tighten existing audit and feature-flag reads/writes: role-only checks are
-- insufficient for a sensitive Super Admin control surface.
grant execute on function public.require_live_super_admin_aal2() to authenticated;

alter table public.admin_audit_log enable row level security;
revoke all on table public.admin_audit_log from public, anon, authenticated, service_role;
grant select, insert on table public.admin_audit_log to service_role;
grant select on table public.admin_audit_log to authenticated;
drop policy if exists "Super admins read admin audit log" on public.admin_audit_log;
create policy "Super admins read admin audit log"
  on public.admin_audit_log for select to authenticated
  using (
    public.is_real_campus_user()
    and public.is_super_admin()
    and public.require_live_super_admin_aal2() is not null
  );

drop policy if exists "Super admins read all feature flags" on public.college_feature_flags;
create policy "Super admins read all feature flags"
  on public.college_feature_flags for select to authenticated
  using (
    public.is_real_campus_user()
    and public.is_super_admin()
    and public.require_live_super_admin_aal2() = auth.uid()
  );

drop policy if exists "Super admins manage feature flags" on public.college_feature_flags;
create policy "Super admins manage feature flags"
  on public.college_feature_flags for all to authenticated
  using (
    public.is_real_campus_user()
    and public.is_super_admin()
    and public.require_live_super_admin_aal2() = auth.uid()
  )
  with check (
    public.is_real_campus_user()
    and public.is_super_admin()
    and public.require_live_super_admin_aal2() = auth.uid()
  );

create or replace function public.set_college_feature_flag(
  p_feature_key text,
  p_enabled boolean,
  p_college_id uuid default null,
  p_description text default ''
)
returns public.college_feature_flags
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_row public.college_feature_flags;
  v_actor uuid;
begin
  v_actor := public.require_live_super_admin_aal2();
  if not coalesce(public.is_real_campus_user(),false)
     or not coalesce(public.is_super_admin(),false) then
    raise exception 'Super Admin access required' using errcode = '42501';
  end if;
  if length(p_feature_key) not between 2 and 64
     or p_feature_key !~ '^[a-z]'
     or p_feature_key ~ '[^a-z0-9_]' then
    raise exception 'Invalid feature key';
  end if;
  if p_college_id is not null and not exists (
    select 1 from public.colleges c where c.id = p_college_id
  ) then
    raise exception 'College not found';
  end if;
  insert into public.college_feature_flags(
    feature_key,college_id,enabled,description,updated_by,updated_at
  ) values (
    p_feature_key,p_college_id,p_enabled,left(coalesce(p_description,''),240),v_actor,pg_catalog.now()
  )
  on conflict do nothing;
  if p_college_id is null then
    update public.college_feature_flags
      set enabled=p_enabled,description=left(coalesce(p_description,''),240),
          updated_by=v_actor,updated_at=pg_catalog.now()
      where feature_key=p_feature_key and college_id is null
      returning * into v_row;
  else
    update public.college_feature_flags
      set enabled=p_enabled,description=left(coalesce(p_description,''),240),
          updated_by=v_actor,updated_at=pg_catalog.now()
      where feature_key=p_feature_key and college_id=p_college_id
      returning * into v_row;
  end if;
  return v_row;
end
$function$;
revoke all on function public.set_college_feature_flag(text,boolean,uuid,text) from public, anon;
grant execute on function public.set_college_feature_flag(text,boolean,uuid,text) to authenticated;

commit;
 then
    raise exception 'Invalid feature key';
  end if;
  if p_college_id is not null and not exists (
    select 1 from public.colleges c where c.id = p_college_id
  ) then
    raise exception 'College not found';
  end if;
  insert into public.college_feature_flags(
    feature_key,college_id,enabled,description,updated_by,updated_at
  ) values (
    p_feature_key,p_college_id,p_enabled,left(coalesce(p_description,''),240),v_actor,pg_catalog.now()
  )
  on conflict do nothing;
  if p_college_id is null then
    update public.college_feature_flags
      set enabled=p_enabled,description=left(coalesce(p_description,''),240),
          updated_by=v_actor,updated_at=pg_catalog.now()
      where feature_key=p_feature_key and college_id is null
      returning * into v_row;
  else
    update public.college_feature_flags
      set enabled=p_enabled,description=left(coalesce(p_description,''),240),
          updated_by=v_actor,updated_at=pg_catalog.now()
      where feature_key=p_feature_key and college_id=p_college_id
      returning * into v_row;
  end if;
  return v_row;
end
$function$;
revoke all on function public.set_college_feature_flag(text,boolean,uuid,text) from public, anon;
grant execute on function public.set_college_feature_flag(text,boolean,uuid,text) to authenticated;

commit;
