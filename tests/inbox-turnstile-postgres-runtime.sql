-- Disposable PostgreSQL runtime checks for the Turnstile-protected inbox RPC.
\set ON_ERROR_STOP on

do $block$
begin
  create role anon;
exception when duplicate_object then null;
end $block$;
do $block$
begin
  create role authenticated;
exception when duplicate_object then null;
end $block$;
do $block$
begin
  create role service_role;
exception when duplicate_object then null;
end $block$;
create schema auth;
create table auth.users (id uuid primary key);
create table public.colleges (
  id uuid primary key,
  name text not null,
  is_active boolean not null default true
);
create table public.events (
  id uuid primary key,
  college_id uuid references public.colleges(id),
  title text not null
);
create table public.campus_posts (
  id uuid primary key,
  college_id uuid references public.colleges(id)
);
create table public.campus_members (
  user_id uuid primary key references auth.users(id),
  college_id uuid references public.colleges(id)
);
create table public.hapn_inbox (
  id uuid primary key default gen_random_uuid(),
  college_id uuid references public.colleges(id),
  user_id uuid references auth.users(id),
  first_name text not null,
  last_name text not null,
  email text not null,
  phone text,
  message text not null,
  source_type text not null,
  source_id uuid,
  source_label text,
  created_at timestamptz not null default now()
);

insert into public.colleges(id,name,is_active) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','College A',true),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','College B',true);
insert into public.events(id,college_id,title) values
 ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Campus Fest');
insert into public.campus_posts(id,college_id) values
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into auth.users(id) values ('11111111-1111-4111-8111-111111111111');

\i supabase/migrations/20261130180000_inbox_turnstile_server_verification.sql

do $block$
begin
  if has_function_privilege('anon',
    'public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)', 'EXECUTE') then
    raise exception 'anon must not execute the inbox RPC directly';
  end if;
  if has_function_privilege('authenticated',
    'public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)', 'EXECUTE') then
    raise exception 'authenticated must not execute the inbox RPC directly';
  end if;
  if not has_function_privilege('service_role',
    'public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)', 'EXECUTE') then
    raise exception 'service_role must execute the inbox RPC';
  end if;
end $block$;

set role service_role;

-- Normal public message is accepted by the privileged service role.
select public.submit_hapn_inbox(
  null,null,'Public','Person','public@example.com',null,'A valid message','message',null,null
);

-- Email throttling is serialized and capped at three submissions per hour.
select public.submit_hapn_inbox(null,null,'Spam','Person','limit@example.com',null,'Message one','message',null,null);
select public.submit_hapn_inbox(null,null,'Spam','Person','limit@example.com',null,'Message two','message',null,null);
select public.submit_hapn_inbox(null,null,'Spam','Person','limit@example.com',null,'Message three','message',null,null);
do $block$
begin
  perform public.submit_hapn_inbox(null,null,'Spam','Person','limit@example.com',null,'Message four','message',null,null);
  raise exception 'Expected email rate limit to reject the fourth message';
exception when others then
  if sqlerrm not like 'Too many messages from this email.%' then raise; end if;
end $block$;

-- Authenticated-user throttling is enforced independently of email rotation.
select public.submit_hapn_inbox(
  '11111111-1111-4111-8111-111111111111',null,'Member','One','member1@example.com',null,'Member message 1','message',null,null
);
select public.submit_hapn_inbox(
  '11111111-1111-4111-8111-111111111111',null,'Member','One','member2@example.com',null,'Member message 2','message',null,null
);
select public.submit_hapn_inbox(
  '11111111-1111-4111-8111-111111111111',null,'Member','One','member3@example.com',null,'Member message 3','message',null,null
);
select public.submit_hapn_inbox(
  '11111111-1111-4111-8111-111111111111',null,'Member','One','member4@example.com',null,'Member message 4','message',null,null
);
select public.submit_hapn_inbox(
  '11111111-1111-4111-8111-111111111111',null,'Member','One','member5@example.com',null,'Member message 5','message',null,null
);
do $block$
begin
  perform public.submit_hapn_inbox(
    '11111111-1111-4111-8111-111111111111',null,'Member','One','member6@example.com',null,'Member message 6','message',null,null
  );
  raise exception 'Expected account rate limit to reject the sixth message';
exception when others then
  if sqlerrm not like 'Too many messages from this account.%' then raise; end if;
end $block$;

-- Event and Campus Board reports are routed from the source row, not client input.
select public.submit_hapn_inbox(
  null,null,'Reporter','One','event@example.com',null,'Incorrect event date','event_report',
  'cccccccc-cccc-4ccc-8ccc-cccccccccccc',null
);
select public.submit_hapn_inbox(
  null,null,'Reporter','Two','post@example.com',null,'Concerning post','campus_post_report',
  'dddddddd-dddd-4ddd-8ddd-dddddddddddd',null
);

reset role;

do $block$
begin
  if not exists (
    select 1 from public.hapn_inbox
    where email='event@example.com' and college_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
  ) then raise exception 'Event report did not route to the event college'; end if;
  if not exists (
    select 1 from public.hapn_inbox
    where email='post@example.com' and college_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
  ) then raise exception 'Campus post report did not route to the post owner college'; end if;
end $block$;

reset role;
\echo 'Inbox Turnstile PostgreSQL runtime checks passed.'
