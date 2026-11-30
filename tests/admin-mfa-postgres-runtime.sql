\set ON_ERROR_STOP on

-- Minimal Supabase-compatible PostgreSQL fixture for Phase 3 MFA trigger runtime tests.
do $roles$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $roles$;

create schema auth;
create schema storage;

create table auth.sessions (
  id uuid primary key,
  user_id uuid not null,
  created_at timestamptz not null default now()
);

insert into auth.sessions(id, user_id) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', '11111111-1111-4111-8111-111111111111'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', '22222222-2222-4222-8222-222222222222'),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', '33333333-3333-4333-8333-333333333333'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', '55555555-5555-4555-8555-555555555555');

create function auth.uid()
returns uuid
language sql stable
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

create function auth.jwt()
returns jsonb
language sql stable
as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
$$;

create table public.profiles (
  user_id uuid primary key,
  role text not null,
  is_active boolean not null default true,
  college_id uuid
);
create table public.admins (user_id uuid primary key, role text not null);
create table public.colleges (id uuid primary key default gen_random_uuid(), name text);
create table public.events (id uuid primary key default gen_random_uuid(), title text);
create table public.admin_invitations (id uuid primary key default gen_random_uuid(), email text);
create table public.college_feature_flags (
  id uuid primary key default gen_random_uuid(),
  feature_key text not null,
  college_id uuid,
  enabled boolean not null default false,
  description text not null default '',
  updated_by uuid,
  updated_at timestamptz not null default now()
);
alter table public.college_feature_flags enable row level security;
create function public.is_real_campus_user()
returns boolean language sql stable security definer set search_path = ''
as $function$ select auth.uid() is not null $function$;
create function public.is_super_admin()
returns boolean language sql stable security definer set search_path = ''
as $function$ select exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='super_admin' and p.is_active is true) $function$;
create table public.admin_audit_log (
  id bigint generated always as identity primary key,
  actor_user_id uuid,
  action text not null,
  target_table text not null,
  target_id text,
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz not null default now()
);
create table public.college_email_domains (id uuid primary key default gen_random_uuid(), domain text);
create table public.hapn_inbox (id uuid primary key default gen_random_uuid(), message text);
create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null,
  name text
);

insert into public.profiles(user_id, role, is_active)
values ('11111111-1111-4111-8111-111111111111', 'super_admin', true),
       ('22222222-2222-4222-8222-222222222222', 'college_admin', true),
       ('55555555-5555-4555-8555-555555555555', 'college_admin', false);
insert into public.admins(user_id, role)
values ('33333333-3333-4333-8333-333333333333', 'admin'),
       ('55555555-5555-4555-8555-555555555555', 'admin');

\i supabase/migrations/20261130000200_phase3_admin_mfa_enforcement.sql
\i supabase/migrations/20261130000300_phase3_inactive_admin_mfa_guard.sql
\i supabase/migrations/20261130000400_phase3_admin_session_revocation.sql
\i supabase/migrations/20261130000500_phase3_edge_live_session_guard.sql
\i supabase/migrations/20261130240000_phase6_super_admin_controls.sql

-- Edge Function RPC is service-role-only and reflects live Auth session state.
do $edge_session_rpc$
begin
  if public.is_live_auth_session('11111111-1111-4111-8111-111111111111', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') is not true then
    raise exception 'FAIL: live session RPC rejected an existing session';
  end if;
  if public.is_live_auth_session('22222222-2222-4222-8222-222222222222', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee') is not false then
    raise exception 'FAIL: live session RPC accepted a missing session';
  end if;
  if has_function_privilege('anon', 'public.is_live_auth_session(uuid,uuid)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.is_live_auth_session(uuid,uuid)', 'EXECUTE')
     or not has_function_privilege('service_role', 'public.is_live_auth_session(uuid,uuid)', 'EXECUTE') then
    raise exception 'FAIL: live session RPC grants are not restricted to service_role';
  end if;
  raise notice 'PASS: Edge live-session RPC and grants';
end $edge_session_rpc$;

-- Active Super Admin: AAL1 must be rejected.
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', false);
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
do $$
begin
  begin
    insert into public.events(title) values ('must reject AAL1 admin write');
    raise exception 'FAIL: AAL1 Super Admin event write was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: AAL1 Super Admin write rejected';
  end;
end $$;

-- Active Super Admin: AAL2 must be accepted.
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
insert into public.events(title) values ('AAL2 admin write accepted');

-- College Admin: AAL1 is rejected, AAL2 is accepted.
-- Event and invitation lifecycle changes are audited without copying invitation email addresses.
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', false);
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
insert into public.events(title) values ('phase6 audit event');
insert into public.admin_invitations(email) values ('private-invitee@example.test');
do $phase6_lifecycle_audit$
begin
  if not exists (select 1 from public.admin_audit_log where actor_user_id='11111111-1111-4111-8111-111111111111' and target_table='events' and action='events.insert') then
    raise exception 'FAIL: event insert was not audited with the actor';
  end if;
  if not exists (select 1 from public.admin_audit_log where actor_user_id='11111111-1111-4111-8111-111111111111' and target_table='admin_invitations' and action='admin_invitations.insert') then
    raise exception 'FAIL: invitation insert was not audited with the actor';
  end if;
  if exists (select 1 from public.admin_audit_log where target_table='admin_invitations' and (coalesce(before_data,'{}'::jsonb) ? 'email' or coalesce(after_data,'{}'::jsonb) ? 'email')) then
    raise exception 'FAIL: invitation email leaked into the audit log';
  end if;
  raise notice 'PASS: event and invitation audit entries omit invitation PII';
end
$phase6_lifecycle_audit$;

-- The audit table's RLS policy itself also requires AAL2 and a live session.
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', false);
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
set role authenticated;
do $phase6_audit_aal1$
begin
  begin
    perform count(*) from public.admin_audit_log;
    raise exception 'FAIL: AAL1 Super Admin read audit history';
  exception when insufficient_privilege then
    raise notice 'PASS: AAL1 audit-history read denied by RLS';
  end;
end
$phase6_audit_aal1$;
reset role;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
set role authenticated;
select count(*) from public.admin_audit_log;
reset role;

select set_config('request.jwt.claim.sub', '22222222-2222-4222-8222-222222222222', false);
select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal1","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}', false);
do $$
begin
  begin
    insert into public.colleges(name) values ('blocked college');
    raise exception 'FAIL: AAL1 College Admin write was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: AAL1 College Admin write rejected';
  end;
end $$;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}', false);
insert into public.admin_invitations(email) values ('aal2-admin@example.test');

-- Legacy admin identity is also required to use AAL2.
select set_config('request.jwt.claim.sub', '33333333-3333-4333-8333-333333333333', false);
select set_config('request.jwt.claims', '{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal1","session_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc"}', false);
do $$
begin
  begin
    insert into public.hapn_inbox(message) values ('blocked legacy admin write');
    raise exception 'FAIL: legacy AAL1 admin write was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: legacy AAL1 admin write rejected';
  end;
end $$;

-- Inactive profile plus stale legacy admins row must be denied even at AAL2.
select set_config('request.jwt.claim.sub', '55555555-5555-4555-8555-555555555555', false);
select set_config('request.jwt.claims', '{"sub":"55555555-5555-4555-8555-555555555555","aal":"aal2","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}', false);
do $inactive_guard$
begin
  begin
    insert into public.events(title) values ('must reject inactive legacy-linked admin');
    raise exception 'FAIL: inactive admin with legacy row was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: inactive admin with legacy row rejected even at AAL2';
  end;
end $inactive_guard$;


-- Deactivating a College Admin removes every Auth session row for that user.
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', false);
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
update public.profiles set is_active = false
where user_id = '22222222-2222-4222-8222-222222222222';
do $session_revoke$
begin
  if exists (select 1 from auth.sessions where user_id = '22222222-2222-4222-8222-222222222222') then
    raise exception 'FAIL: deactivation did not revoke College Admin sessions';
  end if;
  raise notice 'PASS: deactivation removed College Admin Auth sessions';
end $session_revoke$;

-- Even after reactivation, the old AAL2 JWT cannot write because its session row is gone.
update public.profiles set is_active = true
where user_id = '22222222-2222-4222-8222-222222222222';
select set_config('request.jwt.claim.sub', '22222222-2222-4222-8222-222222222222', false);
select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}', false);
do $old_session$
begin
  begin
    insert into public.events(title) values ('must reject revoked admin session after reactivation');
    raise exception 'FAIL: reactivated admin old session was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: reactivated admin old session remains revoked';
  end;
end $old_session$;

-- Ordinary student and anonymous paths are not MFA-gated by this admin-only trigger.
select set_config('request.jwt.claim.sub', '44444444-4444-4444-8444-444444444444', false);
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1"}', false);
insert into public.events(title) values ('student AAL1 write is not MFA-gated');

select set_config('request.jwt.claim.sub', '', false);
select set_config('request.jwt.claims', '{}', false);
insert into public.events(title) values ('anonymous write is not MFA-gated');

-- Poster storage writes follow the same admin-only AAL2 rule.
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', false);
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
do $$
begin
  begin
    insert into storage.objects(bucket_id, name) values ('event-posters', 'blocked.png');
    raise exception 'FAIL: AAL1 admin poster upload was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: AAL1 admin poster upload rejected';
  end;
end $$;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
insert into storage.objects(bucket_id, name) values ('event-posters', 'allowed.png');

do $$
begin
  if (select count(*) from public.events where title in ('AAL2 admin write accepted', 'student AAL1 write is not MFA-gated', 'anonymous write is not MFA-gated')) <> 3 then
    raise exception 'FAIL: expected admin/student/anonymous event writes were not all retained';
  end if;
  if not exists (select 1 from storage.objects where name = 'allowed.png') then
    raise exception 'FAIL: AAL2 poster upload did not persist';
  end if;
  raise notice 'PASS: Phase 3 MFA trigger runtime tests completed';
end $$;


-- Phase 6 maintenance mode is callable only by an active Super Admin at AAL2
-- with a live Auth session. Its state changes create a privacy-safe audit row.
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', false);
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
do $phase6_feature_flag_aal1$
begin
  begin
    perform public.set_college_feature_flag('phase6_test_flag',true,null,'test');
    raise exception 'FAIL: AAL1 Super Admin changed feature flags';
  exception when insufficient_privilege then
    raise notice 'PASS: AAL1 feature-flag change rejected';
  end;
end
$phase6_feature_flag_aal1$;

do $phase6_aal1$
begin
  begin
    perform public.set_platform_maintenance_mode(true);
    raise exception 'FAIL: AAL1 Super Admin changed maintenance mode';
  exception when insufficient_privilege then
    raise notice 'PASS: AAL1 maintenance-mode change rejected';
  end;
end
$phase6_aal1$;

select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
select public.set_platform_maintenance_mode(true);
select public.set_college_feature_flag('phase6_test_flag',true,null,'test');
do $phase6_success$
begin
  if not exists (select 1 from public.college_feature_flags where feature_key='phase6_test_flag' and enabled is true) then
    raise exception 'FAIL: AAL2 feature-flag write did not persist';
  end if;
  if public.get_platform_maintenance_mode() is not true then
    raise exception 'FAIL: maintenance mode did not persist';
  end if;
  if not exists (
    select 1 from public.admin_audit_log
    where actor_user_id='11111111-1111-4111-8111-111111111111'
      and action='platform_settings.maintenance_mode_changed'
      and target_table='platform_settings'
      and after_data->>'enabled'='true'
  ) then
    raise exception 'FAIL: maintenance mode was not audited with its actor';
  end if;
  if has_table_privilege('authenticated','public.platform_settings','SELECT')
     or has_table_privilege('authenticated','public.platform_settings','INSERT')
     or has_table_privilege('anon','public.platform_settings','SELECT')
     or has_function_privilege('anon','public.set_platform_maintenance_mode(boolean)','EXECUTE')
     or not has_function_privilege('authenticated','public.set_platform_maintenance_mode(boolean)','EXECUTE') then
    raise exception 'FAIL: platform settings table/function grants are not restricted';
  end if;
  raise notice 'PASS: AAL2 maintenance-mode write, actor audit, and grants';
end
$phase6_success$;

select set_config('request.jwt.claim.sub', '22222222-2222-4222-8222-222222222222', false);
select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}', false);
do $phase6_college_admin$
begin
  begin
    perform public.set_platform_maintenance_mode(false);
    raise exception 'FAIL: College Admin changed maintenance mode';
  exception when insufficient_privilege then
    raise notice 'PASS: College Admin maintenance-mode change rejected';
  end;
end
$phase6_college_admin$;

select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', false);
delete from auth.sessions where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}', false);
do $phase6_revoked$
begin
  begin
    perform public.set_platform_maintenance_mode(false);
    raise exception 'FAIL: revoked Super Admin session changed maintenance mode';
  exception when insufficient_privilege then
    raise notice 'PASS: revoked Super Admin session denied maintenance-mode change';
  end;
end
$phase6_revoked$;
