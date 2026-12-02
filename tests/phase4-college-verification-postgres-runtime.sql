\set ON_ERROR_STOP on

-- Minimal Supabase-compatible PostgreSQL fixture for the Phase 4 migration.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create schema auth;
create schema storage;

create or replace function auth.uid()
returns uuid language sql stable
as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
$$;
create or replace function auth.jwt()
returns jsonb language sql stable
as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb;
$$;

create table auth.users(
  id uuid primary key,
  email text,
  is_anonymous boolean not null default false,
  email_confirmed_at timestamptz,
  raw_user_meta_data jsonb not null default '{}'::jsonb
);
create table auth.sessions(
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  aal text,
  not_after timestamptz
);

create table public.colleges(
  id uuid primary key,
  name text not null,
  is_active boolean not null default true
);
create table public.profiles(
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text,
  role text not null check (role in ('super_admin','college_admin')),
  college_id uuid references public.colleges(id) on delete restrict,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profile_college_role_check check (
    (role='super_admin' and college_id is null) or (role='college_admin' and college_id is not null)
  )
);
alter table public.profiles enable row level security;

create table public.admin_invitations(
  email text not null,
  status text not null default 'pending',
  expires_at timestamptz not null
);
create table public.college_email_domains(
  id uuid primary key default gen_random_uuid(),
  college_id uuid not null references public.colleges(id) on delete cascade,
  domain text not null unique,
  is_active boolean not null default true,
  updated_at timestamptz not null default now()
);
create table public.campus_members(
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null unique,
  college_id uuid not null references public.colleges(id) on delete cascade,
  full_name text,
  academic_year text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.campus_posts(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  college_id uuid not null references public.colleges(id),
  display_name text,
  academic_year text,
  post_type text,
  custom_type text,
  body text,
  image_url text,
  status text,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  visibility text not null default 'college'
);
create table public.campus_post_reports(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.campus_posts(id)
);
create table public.campus_member_private(
  user_id uuid primary key references auth.users(id) on delete cascade,
  college_id uuid references public.colleges(id) on delete cascade,
  whatsapp_phone text,
  updated_at timestamptz not null default now()
);

create or replace function public.is_real_campus_user()
returns boolean language sql stable
as $$
  select auth.uid() is not null and coalesce((auth.jwt()->>'is_anonymous')::boolean,false)=false;
$$;
create or replace function public.is_super_admin()
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='super_admin' and p.is_active);
$$;
create or replace function public.is_college_admin()
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select 1 from public.profiles p join public.colleges c on c.id=p.college_id and c.is_active where p.user_id=auth.uid() and p.role='college_admin' and p.is_active);
$$;
create or replace function public.current_college_id()
returns uuid language sql stable security definer set search_path=''
as $$
  select p.college_id from public.profiles p where p.user_id=auth.uid() and p.role='college_admin' and p.is_active limit 1;
$$;

create schema if not exists storage;
create table storage.buckets(
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[]
);
create table storage.objects(
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null,
  name text not null
);
alter table storage.objects enable row level security;
create or replace function storage.foldername(name text)
returns text[] language sql immutable
as $$ select string_to_array(name,'/'); $$;

insert into public.colleges(id,name,is_active) values
('10000000-0000-4000-8000-000000000001','Hapn Test College',true),
('10000000-0000-4000-8000-000000000002','Second Test College',true);

insert into public.college_email_domains(college_id,domain,is_active)
values ('10000000-0000-4000-8000-000000000001','college.edu',true);

insert into auth.users(id,email,is_anonymous,email_confirmed_at,raw_user_meta_data) values
('20000000-0000-4000-8000-000000000001','admin@college.edu',false,now(),'{"full_name":"College Admin"}'),
('20000000-0000-4000-8000-000000000002','existing@college.edu',false,now(),'{"full_name":"Existing Member"}');
insert into public.profiles(user_id,email,full_name,role,college_id,is_active)
values ('20000000-0000-4000-8000-000000000001','admin@college.edu','College Admin','college_admin','10000000-0000-4000-8000-000000000001',true);
insert into public.campus_members(user_id,email,college_id,full_name)
values ('20000000-0000-4000-8000-000000000002','existing@college.edu','10000000-0000-4000-8000-000000000001','Existing Member');

-- Anonymous Auth identities must never be provisioned as student profiles.
insert into auth.users(id,email,is_anonymous,email_confirmed_at,raw_user_meta_data)
values ('20000000-0000-4000-8000-000000000007',null,true,null,'{}');

\ir ../supabase/migrations/20261130190000_phase4_college_verification_student_profiles.sql
\ir ../supabase/migrations/20261130200000_phase4_finalize_student_verification.sql
\ir ../supabase/migrations/20261130210000_phase4_verification_request_cancellation_status.sql
\ir ../supabase/migrations/20261130220000_phase4_atomic_email_verification_rate_limit.sql
\ir ../supabase/migrations/20261201180000_phase4_public_student_profile_ids.sql


-- Preserve the existing admin identity, exclude anonymous users, and exercise
-- repeated Auth confirmation callbacks against one profile identity.
do $test$
begin
  if not exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000001'
    and role='college_admin' and college_id='10000000-0000-4000-8000-000000000001') then
    raise exception 'Phase 4 changed or removed the existing College Admin profile';
  end if;
  if exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000007') then
    raise exception 'Anonymous Auth identity received a student profile';
  end if;
end
$test$;

insert into auth.users(id,email,is_anonymous,email_confirmed_at,raw_user_meta_data)
values ('20000000-0000-4000-8000-000000000008','repeat-callback@gmail.com',false,null,'{"full_name":"Repeat Callback"}');
-- Test-only replay hook: invoke the same signup trigger function for repeated
-- Auth callback deliveries without changing the production trigger definition.
create trigger phase4_test_replayed_signup_callback
after update of email on auth.users
for each row execute function public.handle_campus_member_signup();
update auth.users set email='repeat-callback@gmail.com'
where id='20000000-0000-4000-8000-000000000008';
update auth.users set email='repeat-callback@gmail.com'
where id='20000000-0000-4000-8000-000000000008';
drop trigger phase4_test_replayed_signup_callback on auth.users;
update auth.users set email_confirmed_at=now()
where id='20000000-0000-4000-8000-000000000008';
update auth.users set email_confirmed_at=now()+interval '1 second'
where id='20000000-0000-4000-8000-000000000008';
do $test$
begin
  if (select count(*) from public.profiles where user_id='20000000-0000-4000-8000-000000000008') <> 1 then
    raise exception 'Repeated Auth confirmation callbacks created duplicate student profiles';
  end if;
end
$test$;

do $test$
begin
  if has_table_privilege('authenticated','public.college_verification_requests','SELECT') then
    raise exception 'Verification queue is directly readable by authenticated users';
  end if;
  if has_table_privilege('authenticated','public.campus_members','UPDATE')
     or has_table_privilege('authenticated','public.campus_members','INSERT')
     or has_table_privilege('authenticated','public.campus_members','DELETE') then
    raise exception 'Authenticated users can directly mutate campus membership';
  end if;
end
$test$;


-- Atomic email-token issuance enforces the hourly limit under a per-user DB lock.
insert into auth.users(id,email,is_anonymous,email_confirmed_at,raw_user_meta_data)
values ('20000000-0000-4000-8000-000000000006','ratelimit@gmail.com',false,now(),'{"full_name":"Rate Limit Student"}');
update public.profiles set college_id='10000000-0000-4000-8000-000000000001'
where user_id='20000000-0000-4000-8000-000000000006';
do $test$
begin
  if has_function_privilege('authenticated','public.issue_college_verification_token(text,uuid,uuid,text,text,timestamptz)','EXECUTE') then
    raise exception 'Authenticated users can issue verification tokens through the service-only RPC';
  end if;
  if not has_function_privilege('service_role','public.issue_college_verification_token(text,uuid,uuid,text,text,timestamptz)','EXECUTE') then
    raise exception 'Service role cannot issue verification tokens';
  end if;
end
$test$;
set role service_role;
do $test$
declare rejected boolean := false;
begin
  begin
    perform public.issue_college_verification_token(repeat('0',64),'20000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000002','wrong-college@other.edu','/profile/',now()+interval '30 minutes');
  exception when insufficient_privilege then rejected := true;
  end;
  if not rejected then raise exception 'Token issuance accepted a college different from the selected profile'; end if;
end
$test$;
select public.issue_college_verification_token(repeat('1',64),'20000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000001','rate1@college.edu','/profile/',now()+interval '30 minutes');
select public.issue_college_verification_token(repeat('2',64),'20000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000001','rate2@college.edu','/profile/',now()+interval '30 minutes');
select public.issue_college_verification_token(repeat('3',64),'20000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000001','rate3@college.edu','/profile/',now()+interval '30 minutes');
do $test$
begin
  if public.issue_college_verification_token(repeat('4',64),'20000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000001','rate4@college.edu','/profile/',now()+interval '30 minutes') then
    raise exception 'Fourth verification email issuance bypassed the hourly rate limit';
  end if;
  if (select count(*) from public.college_verification_tokens where user_id='20000000-0000-4000-8000-000000000006' and created_at>=now()-interval '1 hour') <> 3 then
    raise exception 'Atomic verification rate limit did not retain exactly three issuance records';
  end if;
end
$test$;
reset role;

-- Existing Campus Board members are backfilled as verified students.
do $test$
begin
  if not exists (
    select 1 from public.profiles
    where user_id='20000000-0000-4000-8000-000000000002'
      and role='student' and college_email_verified and verified_campus_badge
  ) then raise exception 'Existing campus member was not backfilled as a verified student'; end if;
end
$test$;

-- Public profile IDs remain opaque and Campus Board previews never expose Auth UUIDs.
insert into public.campus_posts(user_id,college_id,display_name,academic_year,post_type,body,status,visibility)
values ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','Existing Member','1st Year','Help','Public profile link test','active','all');
do $test$
declare v_auth_id uuid := '20000000-0000-4000-8000-000000000002'; v_public_id uuid; v_post_public_id uuid;
begin
  select id into v_public_id from public.public_profiles where full_name='Existing Member';
  if v_public_id is null or v_public_id=v_auth_id then raise exception 'Public profile ID is missing or exposes the Auth UUID'; end if;
  select public_profile_id into v_post_public_id from public.campus_posts where user_id=v_auth_id;
  if v_post_public_id is distinct from v_public_id then raise exception 'Campus post did not receive opaque public profile ID'; end if;
  select public_profile_id into v_post_public_id from public.get_public_campus_board_posts('10000000-0000-4000-8000-000000000001') where display_name='Existing Member';
  if v_post_public_id is distinct from v_public_id then raise exception 'Public Campus Board preview did not return public profile ID'; end if;
  if exists(select 1 from information_schema.columns where table_schema='public' and table_name='public_profiles' and column_name in ('user_id','email','phone','roll_number','college_email')) then
    raise exception 'Public profile view exposes a private or internal identifier column';
  end if;
end
$test$;

-- Unapproved primary email domains can still create normal Hapn accounts.
insert into auth.users(id,email,is_anonymous,email_confirmed_at,raw_user_meta_data)
values ('20000000-0000-4000-8000-000000000003','student@gmail.com',false,now(),'{"full_name":"Gmail Student"}');
do $test$
begin
  if not exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000003' and role='student' and college_id is null) then
    raise exception 'Normal account with unapproved email domain was not created';
  end if;
  if exists(select 1 from public.campus_members where user_id='20000000-0000-4000-8000-000000000003') then
    raise exception 'Unverified account unexpectedly received campus membership';
  end if;
end
$test$;

-- A confirmed primary Hapn email, even on an approved domain, does not
-- substitute for the separate college-email confirmation link.
insert into auth.users(id,email,is_anonymous,email_confirmed_at,raw_user_meta_data)
values ('20000000-0000-4000-8000-000000000004','domain@college.edu',false,now(),'{"full_name":"Domain Student"}');
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000004',false);
select set_config('request.jwt.claims','{"aal":"aal1","is_anonymous":false}',false);
update public.profiles set college_id='10000000-0000-4000-8000-000000000001'
where user_id='20000000-0000-4000-8000-000000000004';
do $test$
declare rejected boolean := false;
begin
  if not exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000004' and role='student' and not college_email_verified) then
    raise exception 'Primary email domain incorrectly granted college verification';
  end if;
  if exists(select 1 from public.campus_members where user_id='20000000-0000-4000-8000-000000000004') then
    raise exception 'Unverified account unexpectedly received campus membership';
  end if;
  rejected := false;
  begin
    update public.profiles set college_email_verified=true
    where user_id='20000000-0000-4000-8000-000000000004';
  exception when insufficient_privilege then
    rejected := true;
  end;
  if not rejected then raise exception 'Student changed their own protected college verification flag'; end if;
  begin
    perform 1 from public.ensure_campus_member();
  exception when others then
    rejected := true;
  end;
  if not rejected then raise exception 'Campus Board accepted a student without separate college verification'; end if;
end
$test$;


-- Manual verification requests are visible to the assigned College Admin and
-- require an active AAL2 session for queue reads and review actions.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"aal":"aal1","is_anonymous":false}',false);
update public.profiles set college_id='10000000-0000-4000-8000-000000000001'
where user_id='20000000-0000-4000-8000-000000000003';
select public.request_manual_college_verification('manual@gmail.com','Manual student verification test');

insert into auth.sessions(id,user_id,aal,not_after)
values ('40000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','aal2',now()+interval '1 hour');
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"40000000-0000-4000-8000-000000000001","is_anonymous":false}',false);

-- AAL1 must not be sufficient to read the admin queue, even with an active admin role.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claims','{"aal":"aal1","session_id":"40000000-0000-4000-8000-000000000001","is_anonymous":false}',false);
do $test$
begin
  begin
    perform 1 from public.get_college_verification_queue();
    raise exception 'AAL1 admin unexpectedly read the verification queue';
  exception when insufficient_privilege then
    null;
  end;
end
$test$;

-- A request for a second college must remain invisible and unreviewable to the first College Admin.
insert into auth.users(id,email,is_anonymous,email_confirmed_at,raw_user_meta_data)
values ('20000000-0000-4000-8000-000000000005','secondstudent@gmail.com',false,now(),'{"full_name":"Second College Student"}');
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000005',false);
select set_config('request.jwt.claims','{"aal":"aal1","is_anonymous":false}',false);
update public.profiles set college_id='10000000-0000-4000-8000-000000000002'
where user_id='20000000-0000-4000-8000-000000000005';
select public.request_manual_college_verification('second@other-college.edu','Second college test request');

-- Restore the valid live AAL2 admin session for the successful queue and review checks.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"40000000-0000-4000-8000-000000000001","is_anonymous":false}',false);

do $test$
declare v_other uuid; rejected boolean := false;
begin
  if (select count(*) from public.get_college_verification_queue()) <> 1 then
    raise exception 'College Admin received a request from another college';
  end if;
  select id into v_other from public.college_verification_requests
    where user_id='20000000-0000-4000-8000-000000000005';
  begin
    perform public.review_college_verification_request(v_other,true,'cross-college test');
  exception when insufficient_privilege then
    rejected := true;
  end;
  if not rejected then raise exception 'College Admin reviewed a request belonging to another college'; end if;
end
$test$;

-- Changing college cancels a pending manual request instead of labelling it rejected.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000005',false);
select set_config('request.jwt.claims','{"aal":"aal1","is_anonymous":false}',false);
update public.profiles set college_id='10000000-0000-4000-8000-000000000001'
where user_id='20000000-0000-4000-8000-000000000005';
do $test$
begin
  if not exists(select 1 from public.college_verification_requests where user_id='20000000-0000-4000-8000-000000000005' and status='cancelled') then
    raise exception 'College switch did not cancel the stale manual verification request';
  end if;
end
$test$;

-- Restore the College Admin session for the approval test.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"40000000-0000-4000-8000-000000000001","is_anonymous":false}',false);

select public.review_college_verification_request(
  (select id from public.college_verification_requests where user_id='20000000-0000-4000-8000-000000000003'),
  true,
  'Verified by test College Admin'
);

do $test$
begin
  if not exists (
    select 1 from public.profiles
    where user_id='20000000-0000-4000-8000-000000000003'
      and college_email_verified and verified_campus_badge and verification_method='manual_admin'
  ) then raise exception 'Manual approval did not activate the campus badge'; end if;
  if not exists(select 1 from public.campus_members where user_id='20000000-0000-4000-8000-000000000003') then
    raise exception 'Manual approval did not create Campus Board membership';
  end if;
end
$test$;

-- The Campus Board profile RPC updates the centralized profiles row, then the
-- trigger synchronizes the membership projection without exposing direct writes.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"aal":"aal1","is_anonymous":false}',false);
select public.update_campus_member_profile('Manual Updated','2nd Year','1234567890');
do $test$
begin
  if not exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000003' and full_name='Manual Updated') then
    raise exception 'Campus Board profile update did not update the centralized profile';
  end if;
  if not exists(select 1 from public.campus_members where user_id='20000000-0000-4000-8000-000000000003' and full_name='Manual Updated' and academic_year='2nd Year') then
    raise exception 'Campus membership projection was not synchronized';
  end if;
end
$test$;

-- A student switching colleges loses the old verification and membership.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"aal":"aal1","is_anonymous":false}',false);
update public.profiles set college_id='10000000-0000-4000-8000-000000000002'
where user_id='20000000-0000-4000-8000-000000000003';
do $test$
begin
  if exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000003' and college_email_verified) then
    raise exception 'College switch did not reset verification';
  end if;
  if exists(select 1 from public.campus_members where user_id='20000000-0000-4000-8000-000000000003') then
    raise exception 'College switch did not remove old campus membership';
  end if;
  if exists(select 1 from public.college_verification_requests where user_id='20000000-0000-4000-8000-000000000003' and status='pending') then
    raise exception 'College switch left a stale manual verification request pending';
  end if;
end
$test$;

-- A college switch invalidates an outstanding email-verification token.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"aal":"aal1","is_anonymous":false}',false);
insert into public.college_verification_tokens(token_hash,user_id,college_id,college_email,return_path,expires_at)
values (
  repeat('b',64),'20000000-0000-4000-8000-000000000003',
  '10000000-0000-4000-8000-000000000001','old@college.edu','/connect/board/',now()+interval '30 minutes'
);
update public.profiles set college_id='10000000-0000-4000-8000-000000000001'
where user_id='20000000-0000-4000-8000-000000000003';
do $test$
declare rejected boolean := false;
begin
  if not exists(select 1 from public.college_verification_tokens where token_hash=repeat('b',64) and consumed_at is not null) then
    raise exception 'College switch did not invalidate outstanding email token';
  end if;
  begin
    perform public.complete_college_email_verification(repeat('b',64),'20000000-0000-4000-8000-000000000003');
  exception when others then
    rejected := true;
  end;
  if not rejected then raise exception 'Old college email token remained usable after college switch'; end if;
end
$test$;

-- A valid single-use email token completes only for the college/domain it was issued for.
-- A successful email verification must also invalidate old links and close a pending manual request.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"aal":"aal1","is_anonymous":false}',false);
select public.request_manual_college_verification('verify-manual@college.edu','Must close after email verification');
insert into public.college_verification_tokens(token_hash,user_id,college_id,college_email,return_path,expires_at)
values (
  repeat('a',64),'20000000-0000-4000-8000-000000000003',
  '10000000-0000-4000-8000-000000000001','verify@college.edu','/connect/board/',now()+interval '30 minutes'
);
-- The production Edge Function calls this RPC with the service_role JWT.
select set_config('request.jwt.claim.sub','',false);
select set_config('request.jwt.claims','{"role":"service_role"}',false);
do $test$
declare rejected boolean := false;
begin
  begin
    perform public.complete_college_email_verification(repeat('a',64),'20000000-0000-4000-8000-000000000004');
  exception when others then
    rejected := true;
  end;
  if not rejected then raise exception 'Verification token was accepted for a different user'; end if;
  if not exists(select 1 from public.college_verification_tokens where token_hash=repeat('a',64) and consumed_at is null) then
    raise exception 'Wrong-user verification attempt consumed the valid token';
  end if;
end
$test$;
select public.complete_college_email_verification(repeat('a',64),'20000000-0000-4000-8000-000000000003');
do $test$
begin
  if not exists(select 1 from public.profiles where user_id='20000000-0000-4000-8000-000000000003' and college_email_verified and verification_method='email_domain') then
    raise exception 'College email token did not verify the student';
  end if;
  if exists(select 1 from public.college_verification_tokens where token_hash=repeat('a',64) and consumed_at is null) then
    raise exception 'College email token was not consumed';
  end if;
  if exists(select 1 from public.college_verification_requests where user_id='20000000-0000-4000-8000-000000000003' and status='pending') then
    raise exception 'Successful email verification left a competing manual request pending';
  end if;
  if not exists(select 1 from public.college_verification_requests where user_id='20000000-0000-4000-8000-000000000003' and status='cancelled') then
    raise exception 'Successful email verification did not mark the competing manual request cancelled';
  end if;
end
$test$;

do $test$
declare column_count integer;
begin
  select count(*) into column_count
  from information_schema.columns
  where table_schema='public' and table_name='public_profiles';
  if column_count<>7 then raise exception 'Public profile projection has unexpected columns: %',column_count; end if;
  if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='Students upload own profile avatars') then
    raise exception 'Avatar upload ownership policy is missing';
  end if;
end
$test$;

select 'phase4 postgres runtime checks passed' as result;
