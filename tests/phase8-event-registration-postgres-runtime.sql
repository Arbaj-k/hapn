\set ON_ERROR_STOP on
create extension if not exists pgcrypto;
do $$ begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema auth;
create table auth.users(id uuid primary key,email text);
create table auth.sessions(id uuid primary key,user_id uuid not null references auth.users(id));
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb)
$$;
grant usage on schema auth,public to anon,authenticated;
create table public.colleges(id uuid primary key,name text,is_active boolean not null default true);
create table public.profiles(
  user_id uuid primary key references auth.users(id),email text,full_name text,department text,
  role text not null,is_active boolean not null default true,college_id uuid references public.colleges(id),
  college_email_verified boolean not null default false
);
create table public.events(
  id uuid primary key default gen_random_uuid(),title text,"date" date,"time" time,
  end_date date,end_time time,venue text,poster_url text,category text,
  is_published boolean not null default true,visibility_scope text not null default 'college',
  college_id uuid references public.colleges(id)
);
insert into public.colleges(id,name,is_active) values
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','College A',true),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','College B',true),
('cccccccc-cccc-4ccc-8ccc-cccccccccccc','Inactive College',false);
insert into auth.users(id,email) values
('11111111-1111-4111-8111-111111111111','one@a.edu'),
('22222222-2222-4222-8222-222222222222','two@a.edu'),
('33333333-3333-4333-8333-333333333333','three@a.edu'),
('44444444-4444-4444-8444-444444444444','four@b.edu'),
('99999999-9999-4999-8999-999999999999','admin@a.edu'),
('55555555-5555-4555-8555-555555555555','inactive@a.edu'),
('66666666-6666-4666-8666-666666666666','inactivecollege@c.edu'),
('77777777-7777-4777-8777-777777777777','admin@b.edu');
insert into public.profiles(user_id,email,full_name,department,role,is_active,college_id,college_email_verified) values
('11111111-1111-4111-8111-111111111111','one@a.edu','Student One','CS','student',true,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
('22222222-2222-4222-8222-222222222222','two@a.edu','Student Two','IT','student',true,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
('33333333-3333-4333-8333-333333333333','three@a.edu','Student Three','CS','student',true,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',false),
('44444444-4444-4444-8444-444444444444','four@b.edu','Student Four','ME','student',true,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true),
('99999999-9999-4999-8999-999999999999','admin@a.edu','College Admin','Admin','college_admin',true,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',false),
('55555555-5555-4555-8555-555555555555','inactive@a.edu','Inactive Student','CS','student',false,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
('66666666-6666-4666-8666-666666666666','inactivecollege@c.edu','Inactive College Student','CS','student',true,'cccccccc-cccc-4ccc-8ccc-cccccccccccc',true),
('77777777-7777-4777-8777-777777777777','admin@b.edu','College B Admin','Admin','college_admin',true,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',false);
insert into public.events(id,title,"date","time",is_published,visibility_scope,college_id)
values
('aaaaaaaa-0000-4000-8000-000000000001','Capacity One',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000002','External Event',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000003','Draft Event',date '2099-12-01',time '12:00',false,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000004','Expired Deadline',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000005','Other College',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000006','Already Started',date '2000-01-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000007','Missing Start Date',null,null,true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000008','Cancellation After Start',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
alter table public.events add column registration_mode text not null default 'external';
alter table public.events add column registration_capacity integer;
alter table public.events add column internal_registration_deadline timestamptz;
update public.events set registration_mode='internal',registration_capacity=1
 where id='aaaaaaaa-0000-4000-8000-000000000001';
update public.events set internal_registration_deadline=now()-interval '1 day'
 where id='aaaaaaaa-0000-4000-8000-000000000004';
update public.events set registration_mode='internal' where id in (
 'aaaaaaaa-0000-4000-8000-000000000003','aaaaaaaa-0000-4000-8000-000000000004',
 'aaaaaaaa-0000-4000-8000-000000000005','aaaaaaaa-0000-4000-8000-000000000006',
 'aaaaaaaa-0000-4000-8000-000000000007','aaaaaaaa-0000-4000-8000-000000000008'
);
\ir ../supabase/migrations/20261130290000_phase8_event_registration.sql
-- Test-only trigger simulates the event starting immediately after registration, without granting students event-table writes.
create or replace function public.phase8_test_start_event_after_registration()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.event_id='aaaaaaaa-0000-4000-8000-000000000008'::uuid then
    update public.events set "date"=date '2000-01-01' where id=new.event_id;
  end if;
  return new;
end;
$$;
create trigger phase8_test_start_event_after_registration
  after insert on public.event_registrations
  for each row execute function public.phase8_test_start_event_after_registration();


insert into auth.sessions(id,user_id) values
('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','99999999-9999-4999-8999-999999999999'),
('ffffffff-ffff-4fff-8fff-ffffffffffff','77777777-7777-4777-8777-777777777777');
set role authenticated;
do $$
declare v record; v_count integer; v_failed boolean;
begin
  perform set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  perform set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',true);
  select * into v from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000001');
  if v.registration_status<>'registered' or v.seats_remaining<>0 then raise exception 'first registration did not reserve the only seat'; end if;
  select count(*) into v_count from public.event_registrations;
  if v_count<>1 then raise exception 'student did not see exactly their own registration'; end if;
  select count(*) into v_count from public.my_event_registrations();
  if v_count<>1 then raise exception 'my_event_registrations did not return the student own record'; end if;

  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='23505' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'duplicate registration was accepted'; end if;

  perform set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='P0001' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'registration exceeded event capacity'; end if;

  -- A student cannot cancel another student's registration.
  v_failed:=false;
  begin perform public.cancel_event_registration('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='P0002' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'student cancelled another student registration'; end if;

  perform set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  perform set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',true);
  perform public.cancel_event_registration('aaaaaaaa-0000-4000-8000-000000000001');
  perform set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal1"}',true);
  select * into v from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000001');
  if v.registration_status<>'registered' then raise exception 'cancelled seat was not released'; end if;
  select count(*) into v_count from public.event_registrations;
  if v_count<>1 then raise exception 'registration RLS exposed another student record'; end if;

  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='23505' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'second duplicate registration was accepted'; end if;

  -- A cancelled student may re-register after the active seat is freed.
  perform public.cancel_event_registration('aaaaaaaa-0000-4000-8000-000000000001');
  perform set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  perform set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',true);
  select * into v from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000001');
  if v.registration_status<>'registered' then raise exception 'cancelled student could not re-register'; end if;
  select count(*) into v_count from public.event_registrations;
  if v_count<>1 then raise exception 're-registration RLS exposed another student record'; end if;


  -- Inactive students and students whose college is inactive are rejected.
  perform set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',true);
  perform set_config('request.jwt.claims','{"sub":"55555555-5555-4555-8555-555555555555","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000008');
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'inactive student registration was accepted'; end if;

  perform set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',true);
  perform set_config('request.jwt.claims','{"sub":"66666666-6666-4666-8666-666666666666","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000008');
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'student from inactive college was accepted'; end if;

  -- Cancellation must be rejected once the event has started.
  perform set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  perform set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',true);
  perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000008');
  v_failed:=false;
  begin perform public.cancel_event_registration('aaaaaaaa-0000-4000-8000-000000000008');
  exception when others then if sqlstate='22023' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'cancellation after event start was accepted'; end if;

  perform set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
  perform set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'unverified student registration was accepted'; end if;

  perform set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
  perform set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'cross-college registration was accepted'; end if;

  perform set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  perform set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000002');
  exception when others then if sqlstate='22023' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'external event accepted internal registration'; end if;
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000003');
  exception when others then if sqlstate='P0002' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'unpublished event accepted registration'; end if;
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000004');
  exception when others then if sqlstate='22023' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'expired deadline accepted registration'; end if;
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000006');
  exception when others then if sqlstate='22023' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'already-started event accepted registration'; end if;
  v_failed:=false;
  begin perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000007');
  exception when others then if sqlstate='22023' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'event without a start date accepted registration'; end if;

  perform set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true);
  perform set_config('request.jwt.claims','{"sub":"99999999-9999-4999-8999-999999999999","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',true);
  select count(*) into v_count from public.college_event_registration_roster('aaaaaaaa-0000-4000-8000-000000000001');
  if v_count<>2 then raise exception 'College Admin roster did not return the two historical registration records'; end if;

  -- A College B Admin must not read a College A event roster.
  perform set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777777',true);
  perform set_config('request.jwt.claims','{"sub":"77777777-7777-4777-8777-777777777777","aal":"aal2","session_id":"ffffffff-ffff-4fff-8fff-ffffffffffff"}',true);
  v_failed:=false;
  begin perform * from public.college_event_registration_roster('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'cross-college College Admin read another college roster'; end if;

end $$;
reset role;
do $$ begin
  begin delete from public.events where id='aaaaaaaa-0000-4000-8000-000000000001';
    raise exception 'event with registration history was deleted';
  exception when foreign_key_violation then null; end;
  if not exists(select 1 from public.event_registrations where event_id='aaaaaaaa-0000-4000-8000-000000000001') then
    raise exception 'registration history was not preserved';
  end if;
end $$;
select 'Phase 8 PostgreSQL registration runtime checks passed' as result;
