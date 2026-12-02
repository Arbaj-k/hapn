-- Disposable PostgreSQL fixture for the public Hapn Inbox RPC migration.
-- This file creates only the minimum schema needed to execute the exact migration.
\set ON_ERROR_STOP on
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create table auth.users (id uuid primary key);
create table public.colleges (id uuid primary key, is_active boolean not null default true);
create table public.events (id uuid primary key, college_id uuid, title text);
create table public.campus_posts (id uuid primary key, college_id uuid);
create table public.campus_members (user_id uuid, college_id uuid);
create table public.hapn_inbox (
  id uuid primary key default gen_random_uuid(),
  college_id uuid,
  user_id uuid,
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
\ir ../supabase/migrations/20261130180000_inbox_turnstile_server_verification.sql

-- Execute a real RPC call while operating as service_role.
set role service_role;
select public.submit_hapn_inbox(
  null,null,'Role','Check','service-role@example.test',null,
  'Called with SET ROLE service_role','message',null,null
);
reset role;

do $$
declare
  v_rpc regprocedure := 'public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)'::regprocedure;
  v_id uuid;
  v_failed boolean;
begin
  if has_function_privilege('anon', v_rpc, 'EXECUTE') then
    raise exception 'anon unexpectedly has EXECUTE on inbox RPC';
  end if;
  if has_function_privilege('authenticated', v_rpc, 'EXECUTE') then
    raise exception 'authenticated unexpectedly has EXECUTE on inbox RPC';
  end if;
  if not has_function_privilege('service_role', v_rpc, 'EXECUTE') then
    raise exception 'service_role is missing EXECUTE on inbox RPC';
  end if;

  insert into public.colleges(id,is_active) values
    ('10000000-0000-0000-0000-000000000001',true),
    ('10000000-0000-0000-0000-000000000002',true);
  insert into public.events(id,college_id,title) values
    ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','Test event');

  -- Valid service-role submission succeeds.
  v_id := public.submit_hapn_inbox(
    null,'10000000-0000-0000-0000-000000000001',
    'Test','Student','runtime-valid@example.test',null,'Runtime verification message',
    'message',null,null
  );
  if v_id is null or not exists(select 1 from public.hapn_inbox where id=v_id) then
    raise exception 'valid service_role submission did not persist';
  end if;

  -- Database validation rejects invalid email.
  v_failed := false;
  begin
    perform public.submit_hapn_inbox(null,null,'Test','Student','not-an-email',null,
      'Runtime verification message','message',null,null);
  exception when others then
    v_failed := sqlerrm = 'Enter a valid email address.';
  end;
  if not v_failed then raise exception 'invalid email was not rejected with expected validation'; end if;

  -- A report cannot claim a college different from its source event.
  v_failed := false;
  begin
    perform public.submit_hapn_inbox(null,'10000000-0000-0000-0000-000000000002',
      'Test','Student','event-report@example.test',null,'Report message',
      'event_report','20000000-0000-0000-0000-000000000001',null);
  exception when others then
    v_failed := sqlerrm = 'Event college does not match.';
  end;
  if not v_failed then raise exception 'event college mismatch was not rejected'; end if;

  -- Three recent messages from one normalized email trigger the fourth-request limit.
  insert into public.hapn_inbox(first_name,last_name,email,message,source_type)
  values
    ('A','B','limit@example.test','Existing message one','message'),
    ('A','B','LIMIT@example.test','Existing message two','message'),
    ('A','B','limit@example.test','Existing message three','message');
  v_failed := false;
  begin
    perform public.submit_hapn_inbox(null,null,'Test','Student','Limit@Example.Test',null,
      'Fourth request must be throttled','message',null,null);
  exception when others then
    v_failed := sqlerrm = 'Too many messages from this email. Please try again later.';
  end;
  if not v_failed then raise exception 'email rate limit did not reject fourth request'; end if;
end $$;

-- Verify the grants at SQL privilege level, not only via source inspection.
select
  has_function_privilege('anon',
    'public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)','EXECUTE') = false
    as anon_execute_revoked,
  has_function_privilege('authenticated',
    'public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)','EXECUTE') = false
    as authenticated_execute_revoked,
  has_function_privilege('service_role',
    'public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)','EXECUTE') = true
    as service_role_execute_granted;
