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


-- Seed only disposable legacy identities and schema dependencies. auth.users is
-- Supabase-managed in this test; do not create or replace the auth schema.
insert into public.colleges(id,name,is_active) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','College A',true),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','College B',true);
insert into public.college_email_domains(college_id,domain,is_active) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','college-a.edu',true),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','college-b.edu',true);
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values
 ('20000000-0000-4000-8000-000000000001','super@hapn.test','{"full_name":"Super Admin"}',false,now());
insert into public.profiles(user_id,email,full_name,role,college_id,is_active)
values ('20000000-0000-4000-8000-000000000001','super@hapn.test','Super Admin','super_admin',null,true);
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
select ('10000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
       'legacy'||n||'@personalmail.com',jsonb_build_object('full_name','Legacy Student '||n),false,now()
from generate_series(1,2) n;
insert into public.campus_members(user_id,email,college_id,full_name)
select ('10000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
       'legacy'||n||'@college-a.edu','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Legacy Student '||n
from generate_series(1,2) n;
