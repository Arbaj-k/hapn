-- Phase 2: security foundation (applied to production; migration version 20261130213826).
-- Adds append-only admin audit events and college-scoped feature flags.
-- Browser roles cannot write audit rows. Feature flags are non-secret UI controls.

begin;

create table if not exists public.admin_audit_log (
  id bigint generated always as identity primary key,
  actor_user_id uuid null,
  action text not null,
  target_table text not null,
  target_id text,
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz not null default pg_catalog.now(),
  constraint admin_audit_log_action_length check (length(action) between 1 and 80),
  constraint admin_audit_log_target_table_length check (length(target_table) between 1 and 80)
);

create index if not exists admin_audit_log_created_at_idx
  on public.admin_audit_log (created_at desc);
create index if not exists admin_audit_log_actor_created_idx
  on public.admin_audit_log (actor_user_id, created_at desc);
create index if not exists admin_audit_log_target_idx
  on public.admin_audit_log (target_table, target_id, created_at desc);

alter table public.admin_audit_log enable row level security;
revoke all on public.admin_audit_log from public, anon, authenticated, service_role;
grant select on public.admin_audit_log to authenticated, service_role;
grant insert on public.admin_audit_log to service_role;
drop policy if exists "Super admins read admin audit log" on public.admin_audit_log;
create policy "Super admins read admin audit log"
  on public.admin_audit_log for select to authenticated
  using (public.is_real_campus_user() and public.is_super_admin());

-- Block ordinary UPDATE/DELETE/TRUNCATE mutation of the audit trail.
create or replace function public.prevent_admin_audit_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  raise exception 'admin_audit_log is append-only';
end
$function$;

revoke all on function public.prevent_admin_audit_mutation() from public, anon, authenticated;

drop trigger if exists admin_audit_log_no_update_delete on public.admin_audit_log;
create trigger admin_audit_log_no_update_delete
  before update or delete on public.admin_audit_log
  for each row execute function public.prevent_admin_audit_mutation();

drop trigger if exists admin_audit_log_no_truncate on public.admin_audit_log;
create trigger admin_audit_log_no_truncate
  before truncate on public.admin_audit_log
  for each statement execute function public.prevent_admin_audit_mutation();

-- Trigger-owned writes capture only security-relevant fields; private inbox
-- message bodies, email addresses, phone numbers and chat content are excluded.
create or replace function public.capture_admin_security_audit()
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
  v_action text;
  v_relevant_change boolean := true;
begin
  if tg_op <> 'INSERT' then v_old := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then v_new := to_jsonb(new); end if;

  if tg_op = 'INSERT' then
    v_action := 'insert';
  elsif tg_op = 'DELETE' then
    v_action := 'delete';
  else
    v_action := 'update';
  end if;

  if tg_table_name = 'profiles' then
    v_id := coalesce(v_new->>'user_id', v_old->>'user_id');
    v_before := case when v_old is null then null else
      jsonb_build_object('role',v_old->>'role','college_id',v_old->>'college_id','is_active',v_old->>'is_active') end;
    v_after := case when v_new is null then null else
      jsonb_build_object('role',v_new->>'role','college_id',v_new->>'college_id','is_active',v_new->>'is_active') end;
    if tg_op = 'UPDATE' then v_relevant_change := v_before is distinct from v_after; end if;
  elsif tg_table_name = 'colleges' then
    v_id := coalesce(v_new->>'id',v_old->>'id');
    v_before := case when v_old is null then null else
      jsonb_build_object('name',v_old->>'name','is_active',v_old->>'is_active') end;
    v_after := case when v_new is null then null else
      jsonb_build_object('name',v_new->>'name','is_active',v_new->>'is_active') end;
    if tg_op = 'UPDATE' then v_relevant_change := v_before is distinct from v_after; end if;
  elsif tg_table_name = 'college_feature_flags' then
    v_id := coalesce(v_new->>'id',v_old->>'id');
    v_before := case when v_old is null then null else
      jsonb_build_object('feature_key',v_old->>'feature_key','college_id',v_old->>'college_id','enabled',v_old->>'enabled') end;
    v_after := case when v_new is null then null else
      jsonb_build_object('feature_key',v_new->>'feature_key','college_id',v_new->>'college_id','enabled',v_new->>'enabled') end;
    if tg_op = 'UPDATE' then v_relevant_change := v_before is distinct from v_after; end if;
  elsif tg_table_name = 'hapn_inbox' then
    if tg_op <> 'UPDATE' then
      if tg_op = 'DELETE' then return old; end if;
      return new;
    end if;
    v_id := v_new->>'id';
    v_before := jsonb_build_object(
      'status',v_old->>'status',
      'replied_by',v_old->>'replied_by',
      'replied_at',v_old->>'replied_at',
      'reply_present',(v_old->>'admin_reply') is not null
    );
    v_after := jsonb_build_object(
      'status',v_new->>'status',
      'replied_by',v_new->>'replied_by',
      'replied_at',v_new->>'replied_at',
      'reply_present',(v_new->>'admin_reply') is not null
    );
    v_relevant_change := v_before is distinct from v_after
      or (v_old->'admin_reply') is distinct from (v_new->'admin_reply');
  else
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  if not v_relevant_change then return new; end if;

  insert into public.admin_audit_log (
    actor_user_id, action, target_table, target_id, before_data, after_data
  ) values (
    auth.uid(),
    tg_table_name || '.' || v_action,
    tg_table_name,
    v_id,
    v_before,
    v_after
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end
$function$;

drop trigger if exists profiles_security_audit on public.profiles;
create trigger profiles_security_audit
  after insert or update or delete on public.profiles
  for each row execute function public.capture_admin_security_audit();

drop trigger if exists colleges_security_audit on public.colleges;
create trigger colleges_security_audit
  after insert or update or delete on public.colleges
  for each row execute function public.capture_admin_security_audit();

drop trigger if exists hapn_inbox_security_audit on public.hapn_inbox;
create trigger hapn_inbox_security_audit
  after update on public.hapn_inbox
  for each row execute function public.capture_admin_security_audit();

revoke all on function public.capture_admin_security_audit() from public, anon, authenticated;

create table if not exists public.college_feature_flags (
  id uuid primary key default gen_random_uuid(),
  feature_key text not null,
  college_id uuid null references public.colleges(id) on delete cascade,
  enabled boolean not null default false,
  description text not null default '',
  updated_by uuid null references auth.users(id) on delete set null,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  constraint college_feature_flags_key_format
    check (feature_key ~ '^[a-z][a-z0-9_]{1,63}$'),
  constraint college_feature_flags_description_length
    check (length(description) <= 240)
);

create unique index if not exists college_feature_flags_global_key
  on public.college_feature_flags(feature_key) where college_id is null;
create unique index if not exists college_feature_flags_college_key
  on public.college_feature_flags(feature_key,college_id) where college_id is not null;
create index if not exists college_feature_flags_college_idx
  on public.college_feature_flags(college_id);

drop trigger if exists college_feature_flags_security_audit on public.college_feature_flags;
create trigger college_feature_flags_security_audit
  after insert or update or delete on public.college_feature_flags
  for each row execute function public.capture_admin_security_audit();

alter table public.college_feature_flags enable row level security;
revoke all on public.college_feature_flags from public, anon, authenticated;
grant select (feature_key, college_id, enabled, description)
  on public.college_feature_flags to anon, authenticated;
-- All writes go through the SECURITY DEFINER setter below; no browser table writes.

drop policy if exists "Public read enabled feature flags" on public.college_feature_flags;
create policy "Public read enabled feature flags"
  on public.college_feature_flags for select to anon, authenticated
  using (enabled = true);

drop policy if exists "Super admins read all feature flags" on public.college_feature_flags;
create policy "Super admins read all feature flags"
  on public.college_feature_flags for select to authenticated
  using (public.is_real_campus_user() and public.is_super_admin());

drop policy if exists "Super admins manage feature flags" on public.college_feature_flags;
create policy "Super admins manage feature flags"
  on public.college_feature_flags for all to authenticated
  using (public.is_real_campus_user() and public.is_super_admin())
  with check (public.is_real_campus_user() and public.is_super_admin());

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
begin
  if auth.uid() is null
     or not coalesce(public.is_real_campus_user(),false)
     or not coalesce(public.is_super_admin(),false) then
    raise exception 'Super Admin access required' using errcode = '42501';
  end if;

  if p_feature_key !~ '^[a-z][a-z0-9_]{1,63}$' then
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
    p_feature_key,p_college_id,p_enabled,left(coalesce(p_description,''),240),auth.uid(),pg_catalog.now()
  )
  on conflict do nothing;

  if p_college_id is null then
    update public.college_feature_flags
      set enabled=p_enabled,description=left(coalesce(p_description,''),240),
          updated_by=auth.uid(),updated_at=pg_catalog.now()
      where feature_key=p_feature_key and college_id is null
      returning * into v_row;
  else
    update public.college_feature_flags
      set enabled=p_enabled,description=left(coalesce(p_description,''),240),
          updated_by=auth.uid(),updated_at=pg_catalog.now()
      where feature_key=p_feature_key and college_id=p_college_id
      returning * into v_row;
  end if;
  return v_row;
end
$function$;

revoke all on function public.set_college_feature_flag(text,boolean,uuid,text) from public, anon;
grant execute on function public.set_college_feature_flag(text,boolean,uuid,text) to authenticated;

commit;
