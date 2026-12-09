\set ON_ERROR_STOP on

do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $roles$;

create schema auth;
create table auth.users (id uuid primary key, email text unique, email_confirmed_at timestamptz);
create table auth.sessions (id uuid primary key, user_id uuid not null);
insert into auth.users(id,email) values
 ('11111111-1111-4111-8111-111111111111','admin-a@college.test'),
 ('22222222-2222-4222-8222-222222222222','admin-b@college.test'),
 ('33333333-3333-4333-8333-333333333333','student-a@college.test'),
 ('44444444-4444-4444-8444-444444444444','student-b@college.test'),
 ('55555555-5555-4555-8555-555555555555','unverified@college.test');
update auth.users set email_confirmed_at='2026-11-30T10:00:00Z' where id='44444444-4444-4444-8444-444444444444';
insert into auth.sessions values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222'),
 ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','33333333-3333-4333-8333-333333333333'),
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd','44444444-4444-4444-8444-444444444444');

create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create function auth.jwt() returns jsonb language sql stable as $jwt$
 select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb)
$jwt$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid(), auth.jwt() to anon, authenticated;

create table public.colleges (
 id uuid primary key,
 name text not null,
 is_active boolean not null default true
);
insert into public.colleges values
 ('aaaaaaaa-1111-4111-8111-111111111111','College A',true),
 ('bbbbbbbb-2222-4222-8222-222222222222','College B',true);

create table public.profiles (
 user_id uuid primary key,
 role text not null,
 is_active boolean not null default true,
 college_id uuid references public.colleges(id),
 college_email_verified boolean not null default false
);
insert into public.profiles(user_id,role,is_active,college_id,college_email_verified) values
 ('11111111-1111-4111-8111-111111111111','college_admin',true,'aaaaaaaa-1111-4111-8111-111111111111',false),
 ('22222222-2222-4222-8222-222222222222','college_admin',true,'bbbbbbbb-2222-4222-8222-222222222222',false),
 ('33333333-3333-4333-8333-333333333333','student',true,'aaaaaaaa-1111-4111-8111-111111111111',true),
 ('44444444-4444-4444-8444-444444444444','student',true,'bbbbbbbb-2222-4222-8222-222222222222',true),
 ('55555555-5555-4555-8555-555555555555','student',true,'aaaaaaaa-1111-4111-8111-111111111111',false);

create function public.current_college_id() returns uuid
language sql stable security definer set search_path=''
as $$ select p.college_id from public.profiles p where p.user_id=auth.uid() and p.is_active is true $$;
create function public.is_super_admin() returns boolean
language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='super_admin' and p.is_active is true) $$;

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

\i supabase/migrations/20261130250000_phase7_college_staff_and_clubs.sql
\i supabase/migrations/20261130260000_phase7_staff_invitation_management.sql
\i supabase/migrations/20261130270000_phase7_verified_student_club_join_requests.sql
\i supabase/migrations/20261130280000_phase7_club_membership_rejections.sql

insert into public.college_staff(user_id,college_id,status,permissions,invited_by)
values ('33333333-3333-4333-8333-333333333333','aaaaaaaa-1111-4111-8111-111111111111','active',array['clubs_manage'],'11111111-1111-4111-8111-111111111111');
do $single_college_staff$ begin
 begin
  insert into public.college_staff(user_id,college_id,status,permissions,invited_by)
  values ('33333333-3333-4333-8333-333333333333','bbbbbbbb-2222-4222-8222-222222222222','active',array['clubs_manage'],'22222222-2222-4222-8222-222222222222');
  raise exception 'FAIL: one staff account was allowed to span multiple colleges';
 exception when unique_violation then null;
 end;
end $single_college_staff$;

-- Seed fixtures through the identity guard as each college's own admin.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
insert into public.clubs(college_id,name,slug,status,created_by) values
 ('aaaaaaaa-1111-4111-8111-111111111111','Approved Public Club','approved-public','approved','11111111-1111-4111-8111-111111111111'),
 ('aaaaaaaa-1111-4111-8111-111111111111','Pending Private Club','pending-private','pending','11111111-1111-4111-8111-111111111111');
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
insert into public.clubs(college_id,name,slug,status,created_by)
values ('bbbbbbbb-2222-4222-8222-222222222222','College B Club','college-b-club','approved','22222222-2222-4222-8222-222222222222');

-- Anonymous discovery must expose approved clubs only.

set role anon;
do $$ begin
 if (select count(*) from public.clubs) <> 2 then raise exception 'FAIL: anonymous approved-only discovery'; end if;
 if exists(select 1 from public.clubs where status <> 'approved') then raise exception 'FAIL: anonymous can read pending club'; end if;
end $$;
reset role;

-- College A admin can create only in College A and cannot spoof creator or reassign tenant.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}',false);
set role authenticated;
insert into public.clubs(college_id,name,slug,status,created_by)
values ('aaaaaaaa-1111-4111-8111-111111111111','Admin A Club','admin-a-club','pending','11111111-1111-4111-8111-111111111111');

do $$ begin
 begin
  insert into public.clubs(college_id,name,slug,created_by)
  values ('bbbbbbbb-2222-4222-8222-222222222222','Cross Tenant','cross-tenant','11111111-1111-4111-8111-111111111111');
  raise exception 'FAIL: cross-college club insert accepted';
 exception when insufficient_privilege then null;
 end;
 begin
  insert into public.clubs(college_id,name,slug,created_by)
  values ('aaaaaaaa-1111-4111-8111-111111111111','Spoofed Creator','spoofed-creator','22222222-2222-4222-8222-222222222222');
  raise exception 'FAIL: spoofed club creator accepted';
 exception when insufficient_privilege then null;
 end;
 begin
  update public.clubs set college_id='bbbbbbbb-2222-4222-8222-222222222222'
  where slug='admin-a-club';
  raise exception 'FAIL: club college reassignment accepted';
 exception when insufficient_privilege then null;
 end;
end $$;

-- A student can request membership only in an approved club in their own college.
reset role;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal2","session_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc"}',false);
set role authenticated;
insert into public.club_memberships(club_id,user_id)
select id,'33333333-3333-4333-8333-333333333333' from public.clubs where slug='approved-public';

do $$ begin
 begin
  insert into public.club_memberships(club_id,user_id)
  select id,'33333333-3333-4333-8333-333333333333' from public.clubs where slug='college-b-club';
  raise exception 'FAIL: cross-college membership request accepted';
 exception when insufficient_privilege then null;
 end;
 if (select count(*) from public.club_memberships) <> 1 then raise exception 'FAIL: student can see another college membership'; end if;
end $$;


-- A student with a selected college but no verified college email cannot request membership.
reset role;
select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',false);
select set_config('request.jwt.claims','{"sub":"55555555-5555-4555-8555-555555555555","aal":"aal1"}',false);
set role authenticated;
do $unverified_club_request$ begin
 begin
  insert into public.club_memberships(club_id,user_id)
  select id,'55555555-5555-4555-8555-555555555555' from public.clubs where slug='approved-public';
  raise exception 'FAIL: unverified student could request club membership';
 exception when insufficient_privilege then null;
 end;
 if exists(select 1 from public.club_memberships where user_id='55555555-5555-4555-8555-555555555555') then
  raise exception 'FAIL: unverified student membership request was persisted';
 end if;
end $unverified_club_request$;

-- A normal student may request membership but cannot approve themselves or manage clubs.
reset role;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1"}',false);
set role authenticated;
insert into public.club_memberships(club_id,user_id)
select id,'44444444-4444-4444-8444-444444444444' from public.clubs where slug='college-b-club';
update public.club_memberships set status='active',club_role='lead'
where user_id='44444444-4444-4444-8444-444444444444';
update public.clubs set status='suspended' where slug='college-b-club';
do $student_boundary$ begin
 if not exists(select 1 from public.club_memberships where user_id='44444444-4444-4444-8444-444444444444' and status='pending' and club_role='member') then
  raise exception 'FAIL: student could self-approve or self-promote membership';
 end if;
 if not exists(select 1 from public.clubs where slug='college-b-club' and status='approved') then
  raise exception 'FAIL: ordinary student could manage a college club';
 end if;
end $student_boundary$;

-- A stale pending invitation at another college must not block a fresh invite.
reset role;
insert into public.college_staff_invitations(email,college_id,permissions,token_hash,invited_by,status,expires_at)
values ('new-staff@college.test','bbbbbbbb-2222-4222-8222-222222222222',array['clubs_manage'],repeat('b',64),
'22222222-2222-4222-8222-222222222222','pending',now()-interval '1 minute');

-- College Admin invitation issuance and cancellation are college-scoped and audited.
reset role;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}',false);
set role authenticated;
select public.issue_college_staff_invitation('new-staff@college.test',repeat('a',64));
-- Inspect the cross-college expiry fixture as the privileged test runner. The
-- authenticated role intentionally has no direct SELECT on invitation rows.
reset role;
do $expired_global_invite$ begin
 if not exists(select 1 from public.college_staff_invitations
   where token_hash=repeat('b',64) and status='expired') then
  raise exception 'FAIL: expired invitation from another college was not normalized';
 end if;
 if not exists(select 1 from public.college_staff_invitations
   where token_hash=repeat('a',64) and status='pending') then
  raise exception 'FAIL: replacement invitation was not issued after global expiry';
 end if;
end $expired_global_invite$;
set role authenticated;
do $staff_invite_issue$ begin
 if not exists(select 1 from jsonb_array_elements(public.list_college_staff_management()->'invitations') as x
   where x->>'email'='new-staff@college.test' and x->>'status'='pending') then
   raise exception 'FAIL: staff invitation not visible to issuing College Admin';
 end if;
end $staff_invite_issue$;
select public.revoke_college_staff_invitation((select (x->>'id')::uuid from jsonb_array_elements(public.list_college_staff_management()->'invitations') as x where x->>'email'='new-staff@college.test'));
do $staff_invite_revoke$ begin
 if not exists(select 1 from jsonb_array_elements(public.list_college_staff_management()->'invitations') as x where x->>'email'='new-staff@college.test' and x->>'status'='revoked') then
   raise exception 'FAIL: staff invitation could not be revoked';
 end if;
end $staff_invite_revoke$;

-- Delegated staff permission must work through the scoped SECURITY DEFINER helper.
reset role;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal2","session_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc"}',false);
set role authenticated;
update public.clubs set description='Updated by delegated staff' where slug='admin-a-club';
do $delegated_staff$ begin
 if not exists(select 1 from public.clubs where slug='admin-a-club' and description='Updated by delegated staff') then
  raise exception 'FAIL: delegated clubs_manage permission was not honored';
 end if;
end $delegated_staff$;

-- Only College A admin can review and assign a club role.
reset role;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}',false);
set role authenticated;
update public.club_memberships set status='active',club_role='officer';
reset role;
do $admin_membership_audit$ begin
 if not exists(select 1 from public.club_memberships where status='active' and club_role='officer') then
  raise exception 'FAIL: College Admin could not approve membership and assign role';
 end if;
 if not exists(select 1 from public.admin_audit_log where target_table='club_memberships' and action='club_memberships.update') then
  raise exception 'FAIL: membership update audit missing';
 end if;
 if has_table_privilege('authenticated','public.college_staff','SELECT') then
  raise exception 'FAIL: direct staff membership table access unexpectedly granted';
 end if;
end $admin_membership_audit$;
reset role;

\echo 'PASS: Phase 7 Clubs RLS, tenant isolation, membership lifecycle and audit runtime checks'


-- Invitation acceptance is email-bound, one-time, and atomic with staff activation.
reset role;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","email":"admin-b@college.test","email_confirmed_at":"2026-11-30T10:00:00Z"}',false);
insert into public.college_staff_invitations(email,college_id,permissions,token_hash,invited_by)
values('student-b@college.test','bbbbbbbb-2222-4222-8222-222222222222',array['clubs_manage'],
'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc','22222222-2222-4222-8222-222222222222');

-- Unverified and mismatched email accounts cannot consume an invitation.
reset role;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal1"}',false);
set role authenticated;
do $unverified_email$ begin
 begin
  perform public.accept_college_staff_invitation('cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc');
  raise exception 'FAIL: unverified email accepted a staff invitation';
 exception when sqlstate '42501' then null;
 end;
end $unverified_email$;
reset role;
update auth.users set email_confirmed_at='2026-11-30T10:00:00Z' where id='33333333-3333-4333-8333-333333333333';
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal1"}',false);
set role authenticated;
do $mismatched_email$ begin
 begin
  perform public.accept_college_staff_invitation('cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc');
  raise exception 'FAIL: mismatched email accepted a staff invitation';
 exception when sqlstate '42501' then null;
 end;
end $mismatched_email$;
reset role;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1","email":"student-b@college.test","email_confirmed_at":"2026-11-30T10:00:00Z"}',false);
set role authenticated;
select public.accept_college_staff_invitation('cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc');
do $invite_accept$ declare v_context jsonb; begin
 v_context := public.current_college_staff_clubs_context();
 if v_context->>'college_id' <> 'bbbbbbbb-2222-4222-8222-222222222222' then
   raise exception 'FAIL: valid invitation did not activate the expected staff membership';
 end if;
end $invite_accept$;
do $replay$ begin
 begin
  perform public.accept_college_staff_invitation('cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc');
  raise exception 'FAIL: invitation replay was accepted';
 exception when sqlstate '22023' then null;
 end;
end $replay$;
reset role;

reset role;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal2","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}',false);
set role authenticated;
do $accepted_staff_context$ declare v_context jsonb; begin
 v_context := public.current_college_staff_clubs_context();
 if v_context->>'college_id' <> 'bbbbbbbb-2222-4222-8222-222222222222' then
  raise exception 'FAIL: accepted staff did not receive the correct college scope';
 end if;
 if public.current_college_staff_has_permission_for_college('bbbbbbbb-2222-4222-8222-222222222222','clubs_manage') is not true then
  raise exception 'FAIL: accepted staff AAL2 Clubs permission not honored';
 end if;
end $accepted_staff_context$;
reset role;

-- College Admin can suspend and reactivate delegated staff, but only within their college.
reset role;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}',false);
set role authenticated;
select public.set_college_staff_status((
  select (x->>'id')::uuid
  from jsonb_array_elements(public.list_college_staff_management()->'staff') as x
  where x->>'user_id'='33333333-3333-4333-8333-333333333333'
),'suspended');
do $staff_suspend$ begin
 if not exists(select 1 from jsonb_array_elements(public.list_college_staff_management()->'staff') as x where x->>'user_id'='33333333-3333-4333-8333-333333333333' and x->>'status'='suspended') then
  raise exception 'FAIL: College Admin could not suspend delegated staff';
 end if;
end $staff_suspend$;
select public.set_college_staff_status((
  select (x->>'id')::uuid
  from jsonb_array_elements(public.list_college_staff_management()->'staff') as x
  where x->>'user_id'='33333333-3333-4333-8333-333333333333'
),'active');
do $staff_reactivate$ begin
 if not exists(select 1 from jsonb_array_elements(public.list_college_staff_management()->'staff') as x where x->>'user_id'='33333333-3333-4333-8333-333333333333' and x->>'status'='active') then
  raise exception 'FAIL: College Admin could not reactivate suspended staff';
 end if;
end $staff_reactivate$;
reset role;

\i tests/club-account-authorization-postgres-runtime.sql
