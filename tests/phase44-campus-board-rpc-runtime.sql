\set ON_ERROR_STOP on
-- Isolated PostgreSQL 17 runtime test: execute the actual Campus Board RPC hardening migration.
create role authenticated nologin;
create role anon nologin;
create schema auth;
create or replace function auth.uid() returns uuid
language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;

create table public.campus_members(
 user_id uuid primary key, college_id uuid not null, full_name text not null,
 academic_year text, updated_at timestamptz default now()
);
create table public.campus_member_private(
 user_id uuid primary key, college_id uuid not null, whatsapp_phone text,
 updated_at timestamptz default now()
);
create table public.campus_connect_requests(
 id uuid primary key, college_id uuid not null, post_id uuid not null,
 requester_id uuid not null, owner_id uuid not null, requester_name text not null,
 owner_name text not null, message text not null default '',
 status text not null default 'pending', created_at timestamptz default now(),
 responded_at timestamptz
);
create table public.campus_notifications(
 id uuid primary key default gen_random_uuid(), user_id uuid not null,
 college_id uuid not null, notification_type text not null, message text not null,
 post_id uuid, request_id uuid, read_at timestamptz, created_at timestamptz default now()
);
insert into campus_members(user_id,college_id,full_name) values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Owner'),
 ('10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Requester'),
 ('20000000-0000-4000-8000-000000000003','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Other College');
insert into campus_member_private(user_id,college_id,whatsapp_phone) values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',null);
insert into campus_connect_requests(id,college_id,post_id,requester_id,owner_id,requester_name,owner_name,status) values
 ('60000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','Requester','Owner','pending'),
 ('60000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','40000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','Requester','Owner','pending'),
 ('60000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','40000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','Requester','Owner','pending');
\ir ../supabase/migrations/20261119_harden_campus_profile_and_request_rpcs.sql

-- SQL privilege boundary: authenticated can call, anon and PUBLIC cannot.
do $$ begin
 if has_function_privilege('anon','public.respond_to_campus_connect_request(uuid,boolean)','EXECUTE') then raise exception 'anon can execute response RPC'; end if;
 if has_function_privilege('anon','public.update_campus_member_profile(text,text,text)','EXECUTE') then raise exception 'anon can execute profile RPC'; end if;
 if not has_function_privilege('authenticated','public.respond_to_campus_connect_request(uuid,boolean)','EXECUTE') then raise exception 'authenticated cannot execute response RPC'; end if;
end $$;

-- No end-user identity must fail closed, including when invoked by a privileged DB session.
do $$ begin
 begin
  perform public.respond_to_campus_connect_request('60000000-0000-4000-8000-000000000001',true);
  raise exception 'NULL auth.uid unexpectedly responded to request';
 exception when insufficient_privilege then null; end;
 begin
  perform public.update_campus_member_profile('No User','1st Year','');
  raise exception 'NULL auth.uid unexpectedly updated profile';
 exception when insufficient_privilege then null; end;
end $$;

-- Requester cannot act as owner; null arguments and repeat responses fail closed.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
do $$ begin
 begin
  perform public.respond_to_campus_connect_request('60000000-0000-4000-8000-000000000001',true);
  raise exception 'non-owner responded to request';
 exception when insufficient_privilege then null; end;
 begin
  perform public.respond_to_campus_connect_request(null,true);
  raise exception 'NULL request id accepted';
 exception when others then
  if sqlerrm='NULL request id accepted' then raise; end if;
 end;
 begin
  perform public.respond_to_campus_connect_request('60000000-0000-4000-8000-000000000001',null);
  raise exception 'NULL decision accepted';
 exception when others then
  if sqlerrm='NULL decision accepted' then raise; end if;
 end;
end $$;
reset role;

-- Owner cannot approve without a phone number; failed transaction leaves request pending.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
do $$ begin
 begin
  perform public.respond_to_campus_connect_request('60000000-0000-4000-8000-000000000001',true);
  raise exception 'approval without phone unexpectedly succeeded';
 exception when others then
  if sqlerrm='approval without phone unexpectedly succeeded' then raise; end if;
 end;
end $$;
reset role;
do $$ begin
 if (select status from campus_connect_requests where id='60000000-0000-4000-8000-000000000001') <> 'pending' then raise exception 'failed approval changed request status'; end if;
end $$;

-- Profile RPC validates NULL fields and writes only the authenticated member's row/contact.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
do $$ begin
 begin
  perform public.update_campus_member_profile('Owner',null,'');
  raise exception 'NULL academic year accepted';
 exception when others then
  if sqlerrm='NULL academic year accepted' then raise; end if;
 end;
 perform public.update_campus_member_profile('  Owner Updated  ','2nd Year','+911234567890');
end $$;
reset role;
do $$ begin
 if (select full_name from campus_members where user_id='10000000-0000-4000-8000-000000000001') <> 'Owner Updated' then raise exception 'profile name not normalized'; end if;
 if (select academic_year from campus_members where user_id='10000000-0000-4000-8000-000000000001') <> '2nd Year' then raise exception 'academic year not saved'; end if;
 if (select whatsapp_phone from campus_member_private where user_id='10000000-0000-4000-8000-000000000001') <> '+911234567890' then raise exception 'private phone not saved'; end if;
 if exists(select 1 from campus_members where user_id='10000000-0000-4000-8000-000000000002' and full_name<>'Requester') then raise exception 'another member profile was modified'; end if;
end $$;

-- Owner approval is atomic with notification creation; repeat response is rejected.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
do $$ begin
 perform public.respond_to_campus_connect_request('60000000-0000-4000-8000-000000000001',true);
 begin
  perform public.respond_to_campus_connect_request('60000000-0000-4000-8000-000000000001',false);
  raise exception 'repeat response unexpectedly succeeded';
 exception when others then
  if sqlerrm='repeat response unexpectedly succeeded' then raise; end if;
 end;
end $$;
reset role;
do $$ begin
 if (select status from campus_connect_requests where id='60000000-0000-4000-8000-000000000001') <> 'approved' then raise exception 'request not approved'; end if;
 if not exists(select 1 from campus_notifications where request_id='60000000-0000-4000-8000-000000000001' and user_id='10000000-0000-4000-8000-000000000002' and notification_type='approved') then raise exception 'approval notification missing'; end if;
end $$;

-- Decline creates the matching notification without requiring an owner phone number.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
do $$ begin
 perform public.respond_to_campus_connect_request('60000000-0000-4000-8000-000000000002',false);
end $$;
reset role;
do $$ begin
 if (select status from campus_connect_requests where id='60000000-0000-4000-8000-000000000002') <> 'declined' then raise exception 'request not declined'; end if;
 if not exists(select 1 from campus_notifications where request_id='60000000-0000-4000-8000-000000000002' and notification_type='declined') then raise exception 'decline notification missing'; end if;
end $$;

select 'Phase 44 Campus Board RPC runtime passed' as result;
