\\set ON_ERROR_STOP on

do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $roles$;

create schema auth;
create table auth.users (
  id uuid primary key,
  email text unique not null,
  email_confirmed_at timestamptz
);
create table auth.sessions (id uuid primary key, user_id uuid not null);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb)
$$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid(), auth.jwt() to anon, authenticated;

create table public.colleges (
  id uuid primary key,
  name text not null,
  is_active boolean not null default true
);
create table public.profiles (
  user_id uuid primary key references auth.users(id),
  role text not null,
  is_active boolean not null default true,
  college_id uuid references public.colleges(id)
);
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

insert into auth.users(id,email,email_confirmed_at) values
 ('11111111-1111-4111-8111-111111111111','admin@repair.test',now()),
 ('22222222-2222-4222-8222-222222222222','staff@repair.test',now());
insert into auth.sessions values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222');
insert into public.colleges values ('aaaaaaaa-1111-4111-8111-111111111111','Repair College',true);
insert into public.profiles(user_id,role,college_id) values
 ('11111111-1111-4111-8111-111111111111','college_admin','aaaaaaaa-1111-4111-8111-111111111111'),
 ('22222222-2222-4222-8222-222222222222','student','aaaaaaaa-1111-4111-8111-111111111111');

create function public.require_live_college_admin_aal2()
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_college uuid;
begin
  if v_uid is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
     or not exists(select 1 from auth.sessions s where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=v_uid) then
    raise exception 'AAL2 live session required' using errcode='42501';
  end if;
  select p.college_id into v_college from public.profiles p
    join public.colleges c on c.id=p.college_id and c.is_active
    where p.user_id=v_uid and p.role='college_admin' and p.is_active;
  if v_college is null then raise exception 'Active College Admin required' using errcode='42501'; end if;
  return v_college;
end;
$$;
revoke all on function public.require_live_college_admin_aal2() from public,anon;
grant execute on function public.require_live_college_admin_aal2() to authenticated;

\\i supabase/migrations/20261209090000_repair_phase7_staff_invitation_schema.sql

select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}',false);
set role authenticated;

do $admin_invite$ declare v_result jsonb; begin
  v_result:=public.issue_college_staff_invitation('staff@repair.test',repeat('a',64));
  if v_result->>'invitation_id' is null then raise exception 'FAIL: College Admin could not issue invitation'; end if;
  if jsonb_array_length(public.list_college_staff_management()->'invitations')<>1 then
    raise exception 'FAIL: issued invitation not listed';
  end if;
end $admin_invite$;

reset role;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}',false);
set role authenticated;
do $staff_accept$ declare v_result jsonb; v_context jsonb; begin
  v_result:=public.accept_college_staff_invitation(repeat('a',64));
  if v_result->>'accepted'<>'true' then raise exception 'FAIL: invitation acceptance failed'; end if;
  if public.current_college_staff_has_permission('clubs_manage') is not true then
    raise exception 'FAIL: staff permission helper denied valid AAL2 staff';
  end if;
  if public.current_college_staff_has_permission_for_college('aaaaaaaa-1111-4111-8111-111111111111','clubs_manage') is not true then
    raise exception 'FAIL: college-scoped staff helper denied correct college';
  end if;
  if public.current_college_staff_has_permission_for_college('bbbbbbbb-2222-4222-8222-222222222222','clubs_manage') is true then
    raise exception 'FAIL: staff helper crossed college boundary';
  end if;
  v_context:=public.current_college_staff_clubs_context();
  if v_context->>'college_id'<>'aaaaaaaa-1111-4111-8111-111111111111' then
    raise exception 'FAIL: staff Clubs context returned wrong college';
  end if;
end $staff_accept$;

reset role;
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal1","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}',false);
set role authenticated;
do $aal1_denied$ begin
  if public.current_college_staff_has_permission('clubs_manage') is true then
    raise exception 'FAIL: stale/aal1 session retained delegated Clubs permission';
  end if;
  if public.current_college_staff_clubs_context() is not null then
    raise exception 'FAIL: stale/aal1 session received Clubs context';
  end if;
end $aal1_denied$;

reset role;
select 'Phase 7 staff invitation repair PostgreSQL runtime passed' as result;
