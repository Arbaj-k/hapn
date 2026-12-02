create extension if not exists pgcrypto;
create schema if not exists auth;
do $$ begin
  create role anon nologin;
exception when duplicate_object then null; end $$;
do $$ begin
  create role authenticated nologin;
exception when duplicate_object then null; end $$;
create table auth.users (
  id uuid primary key,
  email text not null,
  email_confirmed_at timestamptz
);
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create table public.colleges (
  id uuid primary key,
  is_active boolean not null default true
);
create table public.profiles (
  user_id uuid primary key references auth.users(id),
  role text not null,
  is_active boolean not null default true,
  college_id uuid references public.colleges(id)
);
create table public.college_verification_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  college_id uuid not null references public.colleges(id),
  college_email text not null,
  student_note text,
  status text not null default 'pending',
  created_at timestamptz not null default now()
);
insert into public.colleges(id) values
('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');
insert into auth.users(id,email,email_confirmed_at) values
('11111111-1111-1111-1111-111111111111','student1@example.com',now()),
('22222222-2222-2222-2222-222222222222','student2@example.com',now());
insert into public.profiles(user_id,role,is_active,college_id) values
('11111111-1111-1111-1111-111111111111','student',true,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
('22222222-2222-2222-2222-222222222222','student',true,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');

-- Hold the winning transaction open after the RPC's advisory lock has been
-- acquired, forcing the other test sessions to contend on the same lock.
create or replace function public.test_delay_verification_insert()
returns trigger language plpgsql as $$
begin
  perform pg_sleep(0.5);
  return new;
end $$;
create trigger test_delay_verification_insert
before insert on public.college_verification_requests
for each row execute function public.test_delay_verification_insert();
