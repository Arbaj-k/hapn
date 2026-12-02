\set ON_ERROR_STOP on

do $roles$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $roles$;

create schema auth;
create table auth.sessions (id uuid primary key, user_id uuid not null);

create function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

create function auth.jwt()
returns jsonb language sql stable
as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb) $$;

create table public.profiles (
  user_id uuid primary key,
  role text not null,
  is_active boolean not null default true
);
create table public.admins (user_id uuid primary key, role text not null);
create table public.event_submissions (
  id bigint generated always as identity primary key,
  status text not null default 'pending'
);

-- Same Phase 3 AAL2 helper installed by 20261130000200 and hardened by 00300.
create or replace function public.require_admin_aal2_for_sensitive_writes()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  v_actor_role text;
  v_actor_active boolean;
  v_profile_found boolean := false;
  v_admin_actor boolean := false;
begin
  if (select auth.uid()) is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;
  select p.role, p.is_active into v_actor_role, v_actor_active
  from public.profiles p where p.user_id = (select auth.uid());
  v_profile_found := found;
  if v_profile_found then
    if v_actor_role in ('super_admin','college_admin') then
      if v_actor_active is not true then
        raise exception 'Inactive administrator accounts cannot perform privileged writes' using errcode='42501';
      end if;
      v_admin_actor := true;
    end if;
  else
    select exists(select 1 from public.admins a
      where a.user_id=(select auth.uid()) and a.role='admin') into v_admin_actor;
  end if;
  if v_admin_actor and coalesce((select auth.jwt()->>'aal'),'') <> 'aal2' then
    raise exception 'Two-step verification is required for administrator changes' using errcode='42501';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

-- Same Phase 3 live-session helper installed by 20261130000400.
create or replace function public.require_live_admin_session_for_sensitive_writes()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  v_actor_id uuid := (select auth.uid());
  v_actor_role text;
  v_actor_active boolean;
  v_profile_found boolean := false;
  v_admin_actor boolean := false;
  v_session_id uuid;
begin
  if v_actor_id is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;
  select p.role, p.is_active into v_actor_role, v_actor_active
  from public.profiles p where p.user_id=v_actor_id;
  v_profile_found := found;
  if v_profile_found then
    if v_actor_role in ('super_admin','college_admin') then
      if v_actor_active is not true then
        raise exception 'Inactive administrator accounts cannot perform privileged writes' using errcode='42501';
      end if;
      v_admin_actor := true;
    end if;
  else
    select exists(select 1 from public.admins a
      where a.user_id=v_actor_id and a.role='admin') into v_admin_actor;
  end if;
  if v_admin_actor then
    begin
      v_session_id := nullif((select auth.jwt()->>'session_id'),'')::uuid;
    exception when invalid_text_representation then
      v_session_id := null;
    end;
    if v_session_id is null or not exists (
      select 1 from auth.sessions s where s.id=v_session_id and s.user_id=v_actor_id
    ) then
      raise exception 'Administrator session is no longer active. Sign in again.' using errcode='42501';
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

insert into public.profiles(user_id,role,is_active) values
 ('11111111-1111-4111-8111-111111111111','college_admin',true),
 ('22222222-2222-4222-8222-222222222222','super_admin',true),
 ('44444444-4444-4444-8444-444444444444','college_admin',false);
insert into public.admins(user_id,role)
values ('33333333-3333-4333-8333-333333333333','admin');
insert into auth.sessions(id,user_id) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222'),
 ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','33333333-3333-4333-8333-333333333333'),
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd','44444444-4444-4444-8444-444444444444');

\i supabase/migrations/20261201110000_phase3_event_submission_review_mfa_guard.sql

-- Anonymous/public submissions continue to insert without an admin JWT.
select set_config('request.jwt.claim.sub','',false);
select set_config('request.jwt.claims','{}',false);
insert into public.event_submissions(status) values ('pending');

-- Trusted database/service context has no end-user JWT. The current trigger
-- helpers intentionally bypass admin identity checks when auth.uid() is NULL.
-- This is NOT an anonymous browser test: browser requests remain subject to RLS.
-- Any SECURITY DEFINER approval RPC must reject NULL auth.uid() before writes.
do $null_identity$
begin
  update public.event_submissions set status='pending' where id=1;
  if not exists (select 1 from public.event_submissions where id=1 and status='pending') then
    raise exception 'FAIL: NULL-identity trigger boundary fixture changed unexpectedly';
  end if;
  raise notice 'PASS: NULL end-user identity is not gated by the admin trigger; RPC must fail closed';
end
$null_identity$;

-- College Admin with a live session but AAL1 cannot review.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}',false);
do $aal1$
begin
  begin
    update public.event_submissions set status='approved' where id=1;
    raise exception 'FAIL: AAL1 College Admin update was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: AAL1 College Admin review denied';
  end;
end
$aal1$;

-- AAL2 plus a live Auth session permits review.
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}',false);
update public.event_submissions set status='approved' where id=1;

-- AAL2 alone is insufficient after the Auth session has been revoked.
delete from auth.sessions where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
do $revoked$
begin
  begin
    update public.event_submissions set status='rejected' where id=1;
    raise exception 'FAIL: revoked College Admin session was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: revoked College Admin session denied';
  end;
end
$revoked$;

-- Super Admin with AAL2/live session is allowed.
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}',false);
update public.event_submissions set status='approved' where id=1;

-- Legacy admin compatibility still requires AAL2 and a live session.
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal2","session_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc"}',false);
update public.event_submissions set status='approved' where id=1;

-- Inactive College Admin is denied even with AAL2 and a session row.
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal2","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}',false);
do $inactive$
begin
  begin
    update public.event_submissions set status='rejected' where id=1;
    raise exception 'FAIL: inactive College Admin was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: inactive College Admin denied';
  end;
end
$inactive$;

-- Ordinary non-admin authenticated users are not forced through admin MFA here.
select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',false);
select set_config('request.jwt.claims','{"sub":"55555555-5555-4555-8555-555555555555","aal":"aal1"}',false);
update public.event_submissions set status='rejected' where id=1;

\echo 'Event submission admin MFA PostgreSQL runtime checks passed.'
