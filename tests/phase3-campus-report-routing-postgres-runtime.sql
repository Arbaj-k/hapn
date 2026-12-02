-- Disposable PostgreSQL runtime checks for Phase 3 Campus Board report routing.
\set ON_ERROR_STOP on

do $$
begin
  create role authenticated;
exception when duplicate_object then null;
end $$;

create schema auth;
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

create table public.colleges (
  id uuid primary key,
  name text not null,
  is_active boolean not null default true
);
create table public.campus_posts (
  id uuid primary key,
  college_id uuid not null references public.colleges(id),
  user_id uuid not null,
  body text not null default '',
  visibility text not null default 'all'
);
create table public.campus_members (
  user_id uuid primary key,
  college_id uuid not null references public.colleges(id),
  full_name text not null,
  email text not null
);
create table public.campus_post_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null,
  college_id uuid not null references public.colleges(id),
  post_id uuid not null references public.campus_posts(id),
  reason text not null,
  created_at timestamptz not null default now(),
  unique(reporter_id, post_id)
);
create table public.hapn_inbox (
  id uuid primary key default gen_random_uuid(),
  college_id uuid references public.colleges(id),
  user_id uuid,
  first_name text not null,
  last_name text not null,
  email text not null,
  message text not null,
  source_type text not null,
  source_id uuid,
  source_label text,
  created_at timestamptz not null default now()
);

insert into public.colleges(id,name) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Reporter College'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Post Owner College');
insert into public.campus_members(user_id,college_id,full_name,email) values
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Legacy Reporter','legacy@example.com'),
 ('33333333-3333-4333-8333-333333333333','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','New Reporter','reporter@example.com');
insert into public.campus_posts(id,college_id,user_id,body,visibility) values
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
  '22222222-2222-4222-8222-222222222222','A public post owned by College B','all'),
 ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
  '22222222-2222-4222-8222-222222222222','A college-only post owned by College B','college');

create or replace function public.current_campus_college_id()
returns uuid language sql stable
as $$ select nullif(current_setting('request.test_college_id', true), '')::uuid $$;

alter table public.campus_post_reports enable row level security;
grant insert, select on public.campus_post_reports to authenticated;
grant select on public.campus_posts, public.campus_members to authenticated;

\i supabase/migrations/20261126000500_route_campus_reports_to_inbox.sql

-- Create a legacy report while the original inbox trigger is active. The
-- follow-up migration must move both the report and its inbox evidence.
insert into public.campus_post_reports(reporter_id,college_id,post_id,reason)
values ('11111111-1111-4111-8111-111111111111',
 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 'dddddddd-dddd-4ddd-8ddd-dddddddddddd','Legacy report');

\i supabase/migrations/20261130160000_route_campus_reports_to_post_college.sql

-- The routing policy reads the owning post row as the authenticated reporter.
grant select on public.campus_posts, public.campus_members to authenticated;

do $$
begin
  if (select college_id from public.campus_post_reports
      where post_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd')
     <> 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' then
    raise exception 'Legacy report was not reassigned to the post owner college';
  end if;
  if (select college_id from public.hapn_inbox
      where source_type='campus_post_report'
        and source_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd')
     <> 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' then
    raise exception 'Legacy inbox copy was not reassigned to the post owner college';
  end if;
end $$;

set role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select set_config('request.test_college_id','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',false);

-- A College A member may report a globally visible College B post; evidence
-- must be routed to College B, not to the reporter's college.
insert into public.campus_post_reports(reporter_id,college_id,post_id,reason)
values ('33333333-3333-4333-8333-333333333333',
 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
 'dddddddd-dddd-4ddd-8ddd-dddddddddddd','New cross-college report');

-- A College A member must not report a College B college-only post.
do $$
begin
  begin
    insert into public.campus_post_reports(reporter_id,college_id,post_id,reason)
    values ('33333333-3333-4333-8333-333333333333',
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
      'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','Should be blocked');
    raise exception 'Cross-college private post report unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

do $$
begin
  if (select count(*) from public.hapn_inbox
      where source_type='campus_post_report'
        and source_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd'
        and college_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') <> 2 then
    raise exception 'New report evidence did not route to the owning college';
  end if;
  if exists (select 1 from public.hapn_inbox
      where source_type='campus_post_report'
        and source_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd'
        and college_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then
    raise exception 'Report evidence leaked into reporter college inbox';
  end if;
end $$;

\echo 'Campus report college-routing PostgreSQL runtime checks passed.'
