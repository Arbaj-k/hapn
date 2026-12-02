\set ON_ERROR_STOP on

-- Phase 29 adds a second-session concurrency harness after this baseline fixture.

-- Disposable PostgreSQL fixture only. This script runs against a fresh CI service
-- database and must never be pointed at a production or shared Supabase database.
create extension if not exists pgcrypto;
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create schema auth;
create schema storage;
grant usage on schema public,auth,storage to anon,authenticated,service_role;

create table auth.users (
  id uuid primary key,
  email text unique,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  is_anonymous boolean not null default false,
  email_confirmed_at timestamptz
);
create table auth.sessions (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  aal text not null,
  not_after timestamptz
);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb
$$;
grant execute on function auth.uid(),auth.jwt() to anon,authenticated,service_role;

create table public.colleges (
  id uuid primary key,
  name text not null,
  is_active boolean not null default true
);
grant select on public.colleges to anon,authenticated,service_role;
create table public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text,
  full_name text,
  role text not null,
  college_id uuid references public.colleges(id),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_role_check check(role in ('super_admin','college_admin')),
  constraint profile_college_role_check check(
    (role='super_admin' and college_id is null) or
    (role='college_admin' and college_id is not null)
  )
);
alter table public.profiles enable row level security;
grant select,update on public.profiles to authenticated;
create policy "Legacy profile self read" on public.profiles for select to authenticated using(user_id=(select auth.uid()));

create table public.admin_invitations (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  status text not null,
  expires_at timestamptz not null
);
create table public.college_email_domains (
  college_id uuid not null references public.colleges(id),
  domain text not null,
  is_active boolean not null default true,
  primary key(college_id,domain)
);
create table public.campus_members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  college_id uuid not null references public.colleges(id),
  full_name text,
  academic_year text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.campus_members enable row level security;
grant select on public.campus_members to authenticated;
create policy "Campus members read own" on public.campus_members for select to authenticated using(user_id=(select auth.uid()));

create table public.campus_member_private (
  user_id uuid primary key references auth.users(id) on delete cascade,
  college_id uuid not null references public.colleges(id),
  whatsapp_phone text,
  updated_at timestamptz not null default now()
);
create table public.campus_posts (
  id uuid primary key,
  user_id uuid not null references auth.users(id),
  college_id uuid not null references public.colleges(id),
  display_name text,
  academic_year text,
  post_type text,
  custom_type text,
  body text,
  image_url text,
  status text,
  visibility text,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.campus_post_reports (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.campus_posts(id)
);

create schema if not exists storage;
create table storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[]
);
create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null references storage.buckets(id),
  name text not null,
  owner_id text
);
alter table storage.objects enable row level security;
grant select,insert,update,delete on storage.objects to authenticated,anon;
create function storage.foldername(p_name text) returns text[] language sql immutable as $$
  select string_to_array(p_name,'/')
$$;
create function storage.filename(p_name text) returns text language sql immutable as $$
  select (string_to_array(p_name,'/'))[array_length(string_to_array(p_name,'/'),1)]
$$;

create function public.is_real_campus_user() returns boolean
language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.profiles p where p.user_id=(select auth.uid()) and p.is_active) $$;
create function public.is_super_admin() returns boolean
language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.profiles p where p.user_id=(select auth.uid()) and p.role='super_admin' and p.is_active) $$;
create function public.is_college_admin() returns boolean
language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.profiles p where p.user_id=(select auth.uid()) and p.role='college_admin' and p.is_active) $$;
create function public.current_college_id() returns uuid
language sql stable security definer set search_path=''
as $$ select p.college_id from public.profiles p where p.user_id=(select auth.uid()) and p.role='college_admin' and p.is_active $$;
grant execute on function public.is_real_campus_user(),public.is_super_admin(),public.is_college_admin(),public.current_college_id() to anon,authenticated,service_role;

-- Seed legacy Auth and membership data before applying Phase 4.
insert into public.colleges(id,name,is_active) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','College A',true),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','College B',true),
 ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','Inactive College',false);
insert into public.college_email_domains(college_id,domain,is_active) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','college-a.edu',true),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','college-b.edu',true);
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
select ('10000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
       'student'||n||'@personalmail.com',jsonb_build_object('full_name','Legacy Student '||n),false,now()
from generate_series(1,10) n;
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at) values
 ('20000000-0000-4000-8000-000000000001','super@hapn.test','{"full_name":"Super Admin"}',false,now()),
 ('20000000-0000-4000-8000-000000000002','admin-a@hapn.test','{"full_name":"College Admin A"}',false,now()),
 ('20000000-0000-4000-8000-000000000003','admin-b@hapn.test','{"full_name":"College Admin B"}',false,now()),
 ('20000000-0000-4000-8000-000000000004','invited@hapn.test','{"full_name":"Invited Admin"}',false,now());
insert into public.profiles(user_id,email,full_name,role,college_id,is_active) values
 ('20000000-0000-4000-8000-000000000001','super@hapn.test','Super Admin','super_admin',null,true),
 ('20000000-0000-4000-8000-000000000002','admin-a@hapn.test','College Admin A','college_admin','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
 ('20000000-0000-4000-8000-000000000003','admin-b@hapn.test','College Admin B','college_admin','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);
insert into public.admin_invitations(email,status,expires_at)
values('invited@hapn.test','pending',now()+interval '1 day');
insert into public.campus_members(user_id,email,college_id,full_name)
select ('10000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
       'student'||n||'@college-a.edu','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Legacy Student '||n
from generate_series(1,10) n;
insert into public.campus_member_private(user_id,college_id,whatsapp_phone)
select user_id,college_id,'+911234567890' from public.campus_members;

-- Apply the exact repository migration files in timestamp order.
\ir ../supabase/migrations/20261130213827_phase4_college_verification_student_profiles.sql
\ir ../supabase/migrations/20261130213828_phase4_finalize_student_verification.sql
\ir ../supabase/migrations/20261130213829_phase4_verification_request_cancellation_status.sql
\ir ../supabase/migrations/20261130220000_phase4_atomic_email_verification_rate_limit.sql
\ir ../supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql
\ir ../supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql
\ir ../supabase/migrations/20261202160000_phase4_atomic_manual_verification_requests.sql
\ir ../supabase/migrations/20261202170000_phase4_opaque_profile_avatar_paths.sql

-- Avatar storage provisioning must be present and constrained by the documented contract.
do $$
declare
  v_bucket storage.buckets%rowtype;
  v_policy_count integer;
begin
  select * into v_bucket from storage.buckets where id='profile-avatars';
  if not found then
    raise exception 'profile-avatars storage bucket was not provisioned';
  end if;
  if v_bucket.public is distinct from true
     or v_bucket.file_size_limit is distinct from 2097152
     or v_bucket.allowed_mime_types is distinct from array['image/jpeg','image/png','image/webp']::text[] then
    raise exception 'profile-avatars bucket settings differ from the 2 MB JPEG/PNG/WebP contract';
  end if;
  if not (select relrowsecurity from pg_class where oid='storage.objects'::regclass) then
    raise exception 'storage.objects RLS is not enabled';
  end if;
  select count(*) into v_policy_count
  from pg_policies
  where schemaname='storage' and tablename='objects'
    and policyname in (
      'Public can view profile avatars',
      'Students upload own profile avatars',
      'Students update own profile avatars',
      'Students delete own profile avatars'
    );
  if v_policy_count<>4 then
    raise exception 'expected four profile avatar storage policies, found %',v_policy_count;
  end if;
end $$;

-- Opaque avatar paths: public projections hide legacy Auth-UUID paths and
-- Storage writes require a root-level UUID object owned by the active student.
update public.profiles
set avatar_path=user_id::text||'/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jpg'
where user_id='10000000-0000-4000-8000-000000000001';
insert into public.campus_posts(id,user_id,college_id,display_name,body,status,visibility)
values('99999999-9999-4999-8999-999999999999',
       '10000000-0000-4000-8000-000000000001',
       'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Legacy Student 1','avatar privacy test','active','college');
do $$
begin
  if (select avatar_url from public.public_profiles where id=(select public_id from public.profiles where user_id='10000000-0000-4000-8000-000000000001')) is not null then
    raise exception 'Legacy Auth UUID avatar path leaked through public_profiles';
  end if;
  if (select public_avatar_path from public.campus_posts where id='99999999-9999-4999-8999-999999999999') is not null then
    raise exception 'Legacy Auth UUID avatar path leaked through Campus Board projection';
  end if;
end $$;
update public.profiles
set avatar_path='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.webp'
where user_id='10000000-0000-4000-8000-000000000001';
do $$
begin
  if (select avatar_url from public.public_profiles where id=(select public_id from public.profiles where user_id='10000000-0000-4000-8000-000000000001')) <> 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.webp' then
    raise exception 'Opaque avatar path was not exposed through public_profiles';
  end if;
  if (select public_avatar_path from public.campus_posts where id='99999999-9999-4999-8999-999999999999') <> 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.webp' then
    raise exception 'Opaque avatar path was not synchronized to Campus Board';
  end if;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
insert into storage.objects(bucket_id,name,owner_id)
values('profile-avatars','cccccccc-cccc-4ccc-8ccc-cccccccccccc.png',
       '10000000-0000-4000-8000-000000000001');
do $$
declare rejected boolean:=false;
begin
  begin
    insert into storage.objects(bucket_id,name,owner_id)
    values('profile-avatars','10000000-0000-4000-8000-000000000001/dddddddd-dddd-4ddd-8ddd-dddddddddddd.png',
           '10000000-0000-4000-8000-000000000001');
  exception when insufficient_privilege then rejected:=true;
  end;
  if not rejected then raise exception 'Legacy Auth UUID-folder avatar upload was still allowed'; end if;
  rejected:=false;
  begin
    insert into storage.objects(bucket_id,name,owner_id)
    values('profile-avatars','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee.png',
           '10000000-0000-4000-8000-000000000002');
  exception when insufficient_privilege then rejected:=true;
  end;
  if not rejected then raise exception 'Student inserted avatar object owned by another user'; end if;
end $$;
update storage.objects
set name='ffffffff-ffff-4fff-8fff-ffffffffffff.webp'
where bucket_id='profile-avatars' and name='cccccccc-cccc-4ccc-8ccc-cccccccccccc.png';
-- A different active student must not be able to delete the first student's object.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
delete from storage.objects
where bucket_id='profile-avatars' and name='ffffffff-ffff-4fff-8fff-ffffffffffff.webp';
do $$
begin
  if not exists(select 1 from storage.objects where name='ffffffff-ffff-4fff-8fff-ffffffffffff.webp'
      and owner_id='10000000-0000-4000-8000-000000000001') then
    raise exception 'Another student deleted an avatar they do not own';
  end if;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
delete from storage.objects
where bucket_id='profile-avatars' and name='ffffffff-ffff-4fff-8fff-ffffffffffff.webp';
do $$
begin
  if exists(select 1 from storage.objects where name='ffffffff-ffff-4fff-8fff-ffffffffffff.webp') then
    raise exception 'Owner could not delete their own avatar';
  end if;
end $$;
reset role;
do $$
begin
  if not exists(select 1 from storage.objects where name='ffffffff-ffff-4fff-8fff-ffffffffffff.webp'
      and owner_id='10000000-0000-4000-8000-000000000001') then
    raise exception 'Owner could not rename their opaque avatar object';
  end if;
end $$;

-- Backfill, role preservation, pending invitation exclusion, and idempotency.
do $$
declare v_count integer; v_role text; v_college uuid; v_active boolean;
begin
  select count(*) into v_count from public.profiles where role='student';
  if v_count<>10 then raise exception 'expected 10 legacy students after backfill, got %',v_count; end if;
  select role,college_id,is_active into v_role,v_college,v_active
    from public.profiles where user_id='20000000-0000-4000-8000-000000000002';
  if v_role<>'college_admin' or v_college<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid or not v_active then
    raise exception 'existing College Admin profile was changed by backfill';
  end if;
  if exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000004') then
    raise exception 'pending admin invitation was incorrectly provisioned as a student';
  end if;
  if (select count(*) from public.profiles where college_email_verified and verification_method='email_domain')<>10 then
    raise exception 'legacy Campus Board members did not retain verified status';
  end if;
  if (select count(distinct public_id) from public.profiles)<>(select count(*) from public.profiles) then
    raise exception 'opaque public IDs are not unique';
  end if;
  -- Replaying the email-confirmation trigger must not duplicate or overwrite a profile.
  update auth.users set email_confirmed_at=null where id='10000000-0000-4000-8000-000000000001';
  update auth.users set email_confirmed_at=now() where id='10000000-0000-4000-8000-000000000001';
  if (select count(*) from public.profiles where user_id='10000000-0000-4000-8000-000000000001')<>1 then
    raise exception 'Auth confirmation replay created duplicate profile';
  end if;
end $$;

-- A pending admin invitation is excluded until it expires; then confirmation safely provisions a student.
update public.admin_invitations set expires_at=now()-interval '1 second' where email='invited@hapn.test';
update auth.users set email_confirmed_at=null where id='20000000-0000-4000-8000-000000000004';
update auth.users set email_confirmed_at=now()+interval '1 second' where id='20000000-0000-4000-8000-000000000004';
do $$ begin
  if not exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000004' and role='student') then
    raise exception 'expired invitation account was not safely provisioned on confirmation';
  end if;
end $$;

-- Fresh personal-email signup is provisioned, but is not campus-verified or a Campus Board member.
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values('30000000-0000-4000-8000-000000000001','fresh@personalmail.com','{"full_name":"Fresh Student"}',false,null);
do $$ begin
  if not exists(select 1 from public.profiles where user_id='30000000-0000-4000-8000-000000000001' and role='student' and college_email_verified=false and college_id is null) then
    raise exception 'fresh personal-email signup was not provisioned as an unverified student';
  end if;
  if exists(select 1 from public.campus_members where user_id='30000000-0000-4000-8000-000000000001') then
    raise exception 'unverified fresh student was incorrectly added to Campus Board';
  end if;
end $$;

-- Set the selected college, issue a short-lived token as the service role, and complete it once.
update public.profiles set college_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
where user_id='30000000-0000-4000-8000-000000000001';
update auth.users set email_confirmed_at=now() where id='30000000-0000-4000-8000-000000000001';
set role service_role;
do $$ begin
  if public.issue_college_verification_token(
    repeat('a',64),'30000000-0000-4000-8000-000000000001',
    'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','fresh@college-a.edu','/profile/',now()+interval '30 minutes'
  ) is not true then raise exception 'valid token issuance did not succeed'; end if;
end $$;
reset role;
set role service_role;
do $$ declare v_result jsonb;
begin
  v_result:=public.complete_college_email_verification(
    repeat('a',64),'30000000-0000-4000-8000-000000000001'
  );
  if v_result->>'success'<>'true' then raise exception 'verification completion did not return success'; end if;
end $$;
reset role;
do $$ begin
  if not exists(select 1 from public.profiles where user_id='30000000-0000-4000-8000-000000000001' and college_email_verified and verification_method='email_domain') then
    raise exception 'email verification did not mark the profile verified';
  end if;
  if not exists(select 1 from public.campus_members where user_id='30000000-0000-4000-8000-000000000001') then
    raise exception 'verified student was not added to Campus Board';
  end if;
  if not exists(select 1 from public.college_verification_tokens where token_hash=repeat('a',64) and consumed_at is not null) then
    raise exception 'completed token was not consumed';
  end if;
end $$;
set role service_role;
do $$ begin
  begin
    perform public.complete_college_email_verification(repeat('a',64),'30000000-0000-4000-8000-000000000001');
    raise exception 'single-use token was accepted twice';
  exception when others then
    if sqlerrm='single-use token was accepted twice' then raise; end if;
  end;
end $$;
reset role;

-- Manual review: student request is private; only a live AAL2 college admin can approve it.
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values('30000000-0000-4000-8000-000000000002','manual@personalmail.com','{"full_name":"Manual Student"}',false,now());
update public.profiles set college_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
where user_id='30000000-0000-4000-8000-000000000002';
set role authenticated;
select set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000002',false);
select set_config('request.jwt.claims','{"sub":"30000000-0000-4000-8000-000000000002","aal":"aal1"}',false);
select public.request_manual_college_verification('manual@college-b.edu','Runtime test');
reset role;
insert into auth.sessions(id,user_id,aal,not_after)
values('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','20000000-0000-4000-8000-000000000003','aal2',now()+interval '1 hour');
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"sub":"20000000-0000-4000-8000-000000000003","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',false);
select public.review_college_verification_request((select request_id from public.get_college_verification_queue() where student_id='30000000-0000-4000-8000-000000000002'),true,'Approved in disposable runtime fixture');
reset role;
do $$ begin
  if not exists(select 1 from public.profiles where user_id='30000000-0000-4000-8000-000000000002' and college_email_verified and verification_method='manual_admin') then
    raise exception 'AAL2 admin approval did not verify the student';
  end if;
  if not exists(select 1 from public.campus_members where user_id='30000000-0000-4000-8000-000000000002' and college_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') then
    raise exception 'manual approval did not create Campus Board membership';
  end if;
end $$;

-- College switching consumes outstanding tokens and cancels pending requests, without erasing posts.
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values('30000000-0000-4000-8000-000000000003','switch@personalmail.com','{"full_name":"Switch Student"}',false,now());
update public.profiles set college_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
where user_id='30000000-0000-4000-8000-000000000003';
set role authenticated;
select set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"sub":"30000000-0000-4000-8000-000000000003","aal":"aal1"}',false);
select public.request_manual_college_verification('switch@college-a.edu',null);
reset role;
insert into public.college_verification_tokens(token_hash,user_id,college_id,college_email,return_path,expires_at)
values(repeat('b',64),'30000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','switch@college-a.edu','/profile/',now()+interval '30 minutes');
update public.profiles set college_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
where user_id='30000000-0000-4000-8000-000000000003';
do $$ begin
  if not exists(select 1 from public.college_verification_requests where user_id='30000000-0000-4000-8000-000000000003' and status='cancelled') then
    raise exception 'college switch did not cancel pending manual request';
  end if;
  if not exists(select 1 from public.college_verification_tokens where token_hash=repeat('b',64) and consumed_at is not null) then
    raise exception 'college switch did not consume outstanding email token';
  end if;
end $$;

-- Protected profile fields are rejected under authenticated RLS, ordinary fields are allowed.
set role authenticated;
select set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"sub":"30000000-0000-4000-8000-000000000003","aal":"aal1"}',false);
update public.profiles set full_name='Updated ordinary field'
where user_id='30000000-0000-4000-8000-000000000003';
do $$ begin
  begin
    update public.profiles set role='super_admin'
    where user_id='30000000-0000-4000-8000-000000000003';
    raise exception 'student self-service changed a protected role';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Public guest projection uses opaque IDs only and post previews do not expose Auth UUIDs.
insert into public.campus_posts(id,user_id,college_id,display_name,academic_year,post_type,custom_type,body,image_url,status,visibility)
values('dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001',
       'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Legacy Student 1','1st Year','help',null,
       'Need notes','', 'active','all');
do $$ declare v_id uuid; v_count integer;
begin
  select id into v_id from public.public_profiles where full_name='Legacy Student 1' limit 1;
  if v_id is null or v_id='10000000-0000-4000-8000-000000000001'::uuid then
    raise exception 'public profile view exposed an Auth UUID or omitted opaque ID';
  end if;
  if exists(select 1 from information_schema.columns where table_schema='public' and table_name='public_profiles' and column_name in ('user_id','email','phone','roll_number','college_email')) then
    raise exception 'public profile view contains a private column';
  end if;
  select count(*) into v_count from public.get_public_campus_board_posts('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
  if v_count<>1 then raise exception 'public Campus Board preview did not return the eligible post'; end if;
end $$;

select 'Phase 4 PostgreSQL runtime simulation passed: backfill, admin preservation, invite exclusion, signup, token verification, AAL2 manual review, college-switch invalidation, RLS, and opaque public IDs.' as result;