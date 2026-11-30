-- Isolated PostgreSQL runtime test for Campus Board identity immutability.
\set ON_ERROR_STOP on
begin;
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key);
create table public.campus_posts (
  id uuid primary key,
  user_id uuid not null,
  college_id uuid not null,
  body text not null default ''
);
insert into auth.users values
 ('00000000-0000-0000-0000-000000000001'),
 ('00000000-0000-0000-0000-000000000002')
on conflict do nothing;
insert into public.campus_posts(id,user_id,college_id,body) values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','original')
on conflict do nothing;
\ir ../supabase/migrations/20261201000100_campus_post_identity_forward_hardening.sql

do $$
begin
  update public.campus_posts set body='edited by owner'
  where id='10000000-0000-0000-0000-000000000001';
  begin
    update public.campus_posts set user_id='00000000-0000-0000-0000-000000000002'
    where id='10000000-0000-0000-0000-000000000001';
    raise exception 'Expected author identity update to be rejected';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.campus_posts set college_id='20000000-0000-0000-0000-000000000002'
    where id='10000000-0000-0000-0000-000000000001';
    raise exception 'Expected college identity update to be rejected';
  exception when insufficient_privilege then null;
  end;
  if not exists (
    select 1 from public.campus_posts
    where id='10000000-0000-0000-0000-000000000001'
      and user_id='00000000-0000-0000-0000-000000000001'
      and college_id='20000000-0000-0000-0000-000000000001'
      and body='edited by owner'
  ) then
    raise exception 'Identity guard changed persisted identity or blocked safe content update';
  end if;
end;
$$;
rollback;
