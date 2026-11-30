\set ON_ERROR_STOP on
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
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
  user_id uuid primary key references auth.users(id) on delete cascade,email text,full_name text,department text,
  role text not null,is_active boolean not null default true,college_id uuid references public.colleges(id),
  college_email_verified boolean not null default false
);
create table public.events(
  id uuid primary key default gen_random_uuid(),title text,"date" date,"time" time,
  end_date date,end_time time,venue text,poster_url text,category text,
  is_published boolean not null default true,visibility_scope text not null default 'college',
  college_id uuid references public.colleges(id)
);
insert into public.colleges(id,name) values
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','College A'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','College B');
insert into auth.users(id,email) values
('11111111-1111-4111-8111-111111111111','one@a.edu'),
('22222222-2222-4222-8222-222222222222','two@a.edu'),
('33333333-3333-4333-8333-333333333333','three@a.edu'),
('44444444-4444-4444-8444-444444444444','four@b.edu'),
('99999999-9999-4999-8999-999999999999','admin@a.edu');
insert into public.profiles(user_id,email,full_name,department,role,is_active,college_id,college_email_verified) values
('11111111-1111-4111-8111-111111111111','one@a.edu','Student One','CS','student',true,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
('22222222-2222-4222-8222-222222222222','two@a.edu','Student Two','IT','student',true,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
('33333333-3333-4333-8333-333333333333','three@a.edu','Student Three','CS','student',true,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',false),
('44444444-4444-4444-8444-444444444444','four@b.edu','Student Four','ME','student',true,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true),
('99999999-9999-4999-8999-999999999999','admin@a.edu','College Admin','Admin','college_admin',true,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',false);
insert into public.events(id,title,"date","time",is_published,visibility_scope,college_id)
values
('aaaaaaaa-0000-4000-8000-000000000001','Capacity One',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000002','External Event',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000003','Draft Event',date '2099-12-01',time '12:00',false,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000004','Expired Deadline',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('aaaaaaaa-0000-4000-8000-000000000005','Other College',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
alter table public.events add column registration_mode text not null default 'external';
alter table public.events add column registration_capacity integer;
alter table public.events add column internal_registration_deadline timestamptz;
update public.events set registration_mode='internal',registration_capacity=1
 where id='aaaaaaaa-0000-4000-8000-000000000001';
update public.events set internal_registration_deadline=now()-interval '1 day'
 where id='aaaaaaaa-0000-4000-8000-000000000004';
update public.events set registration_mode='internal' where id in (
 'aaaaaaaa-0000-4000-8000-000000000003','aaaaaaaa-0000-4000-8000-000000000004','aaaaaaaa-0000-4000-8000-000000000005'
);
\ir ../supabase/migrations/20261130290000_phase8_event_registration.sql
insert into auth.sessions(id,user_id) values
('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','99999999-9999-4999-8999-999999999999');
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

  perform set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true);
  perform set_config('request.jwt.claims','{"sub":"99999999-9999-4999-8999-999999999999","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',true);
  select count(*) into v_count from public.college_event_registration_roster('aaaaaaaa-0000-4000-8000-000000000001');
  if v_count<>2 then raise exception 'College Admin roster did not return the two historical registration records'; end if;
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


\ir ../supabase/migrations/20261130300000_phase9_qr_attendance.sql
update public.events set "date"=(pg_catalog.now() at time zone 'Asia/Kolkata')::date,
  "time"=time '00:00',end_date=(pg_catalog.now() at time zone 'Asia/Kolkata')::date,end_time=time '23:59'
where id='aaaaaaaa-0000-4000-8000-000000000001';

create table public.phase9_qr_test_tokens(token text,rotated text);
grant select,insert on public.phase9_qr_test_tokens to authenticated;
set role authenticated;
do $$
declare
  v_session uuid;
  v_same_session uuid;
  v_token text;
  v_rotated text;
  v_count bigint;
  v_summary record;
  v_failed boolean;
begin
  -- College Admin must have an active live AAL2 session scoped to this event's college.
  perform set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true);
  perform set_config('request.jwt.claims','{"sub":"99999999-9999-4999-8999-999999999999","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',true);
  v_failed:=false;
  begin perform public.open_event_attendance('aaaaaaaa-0000-4000-8000-000000000005');
  exception when others then if sqlstate='22023' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'attendance session opened outside the event check-in window'; end if;
  v_session:=public.open_event_attendance('aaaaaaaa-0000-4000-8000-000000000001');
  v_same_session:=public.open_event_attendance('aaaaaaaa-0000-4000-8000-000000000001');
  if v_session is null or v_same_session<>v_session then raise exception 'attendance session was not idempotently opened'; end if;
  select qr_token into v_token from public.issue_event_attendance_qr('aaaaaaaa-0000-4000-8000-000000000001');
  if length(v_token)<>64 then raise exception 'QR token is not a 256-bit hex value'; end if;
  select qr_token into v_rotated from public.issue_event_attendance_qr('aaaaaaaa-0000-4000-8000-000000000001');
  if v_rotated=v_token then raise exception 'QR challenge did not rotate'; end if;
  insert into public.phase9_qr_test_tokens(token,rotated) values(v_token,v_rotated);

  -- The registered student can check in once.
  perform set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal1","is_anonymous":true}',true);
  v_failed:=false;
  begin perform * from public.check_in_event_with_qr(v_token);
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'anonymous auth user checked in'; end if;
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal1","is_anonymous":false}',true);
  select count(*) into v_count from public.check_in_event_with_qr(v_token);
  if v_count<>1 then raise exception 'valid student check-in did not return one receipt'; end if;
  select count(*) into v_count from public.my_event_attendance();
  if v_count<>1 then raise exception 'student attendance receipt was not visible to its owner'; end if;
  select count(*) into v_count from public.event_attendance;
  if v_count<>1 then raise exception 'student attendance RLS exposed unexpected rows'; end if;

  v_failed:=false;
  begin perform * from public.check_in_event_with_qr(v_token);
  exception when others then if sqlstate='23505' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'duplicate check-in was accepted'; end if;

  -- A cancelled registration, unverified student, and different-college student cannot check in.
  perform set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  perform set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.check_in_event_with_qr(v_token);
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'cancelled student registration checked in'; end if;

  perform set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
  perform set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.check_in_event_with_qr(v_token);
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'unverified student checked in'; end if;

  perform set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
  perform set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1"}',true);
  v_failed:=false;
  begin perform * from public.check_in_event_with_qr(v_token);
  exception when others then if sqlstate='42501' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'cross-college student checked in'; end if;

  -- Admin aggregate/roster is scoped to the same college and contains no email addresses.
  perform set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true);
  perform set_config('request.jwt.claims','{"sub":"99999999-9999-4999-8999-999999999999","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',true);
  select * into v_summary from public.college_event_attendance_summary('aaaaaaaa-0000-4000-8000-000000000001');
  if v_summary.registered_count<>1 or v_summary.checked_in_count<>1 or v_summary.pending_count<>0 or v_summary.attendance_rate<>100 then
    raise exception 'college attendance summary is inaccurate';
  end if;
  select count(*) into v_count from public.college_event_attendance_roster('aaaaaaaa-0000-4000-8000-000000000001');
  if v_count<>1 then raise exception 'college attendance roster did not match active registrations'; end if;

  v_failed:=false;
  begin perform public.close_event_attendance('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then raise; end;
  v_failed:=false;
  begin perform * from public.issue_event_attendance_qr('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='P0002' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'closed attendance session issued another QR'; end if;
end $$;
reset role;
update public.event_attendance_challenges
  set expires_at=pg_catalog.now()-interval '1 second'
  where token_digest=extensions.digest(convert_to((select rotated from public.phase9_qr_test_tokens limit 1),'UTF8'),'sha256');
set role authenticated;
do $$
declare v_token text; v_failed boolean:=false;
begin
  select rotated into v_token from public.phase9_qr_test_tokens limit 1;
  perform set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal1"}',true);
  begin perform * from public.check_in_event_with_qr(v_token);
  exception when others then if sqlstate='22023' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'expired QR challenge was accepted'; end if;
end $$;

reset role;
update public.profiles set role='super_admin' where user_id='99999999-9999-4999-8999-999999999999';
set role authenticated;
do $$
declare v_global record; v_college record;
begin
  perform set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true);
  perform set_config('request.jwt.claims','{"sub":"99999999-9999-4999-8999-999999999999","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',true);
  select * into v_global from public.super_admin_attendance_analytics();
  if v_global.registered_count<>1 or v_global.checked_in_count<>1 or v_global.attendance_rate<>100 then
    raise exception 'Super Admin global attendance aggregates are inaccurate';
  end if;
  select * into v_college from public.super_admin_attendance_by_college();
  if v_college.college_id<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid
     or v_college.college_name<>'College A' or v_college.registered_count<>1
     or v_college.checked_in_count<>1 or v_college.pending_count<>0 then
    raise exception 'Super Admin per-college attendance aggregates are inaccurate';
  end if;
end $$;
reset role;
update public.profiles set role='college_admin' where user_id='99999999-9999-4999-8999-999999999999';
set role authenticated;
do $$
declare v_session uuid; v_count bigint; v_failed boolean:=false;
begin
  perform set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true);
  perform set_config('request.jwt.claims','{"sub":"99999999-9999-4999-8999-999999999999","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',true);
  v_session:=public.open_event_attendance('aaaaaaaa-0000-4000-8000-000000000001');
  if v_session is null then raise exception 'second attendance session did not open'; end if;
end $$;
reset role;
update public.events set registration_mode='external'
  where id='aaaaaaaa-0000-4000-8000-000000000001';
set role authenticated;
do $$
declare v_count bigint; v_failed boolean:=false;
begin
  perform set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true);
  perform set_config('request.jwt.claims','{"sub":"99999999-9999-4999-8999-999999999999","aal":"aal2","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',true);
  select count(*) into v_count from public.college_event_attendance_session_status('aaaaaaaa-0000-4000-8000-000000000001');
  if v_count<>0 then raise exception 'event mode change did not close the attendance session'; end if;
  begin perform * from public.issue_event_attendance_qr('aaaaaaaa-0000-4000-8000-000000000001');
  exception when others then if sqlstate='P0002' then v_failed:=true; else raise; end if; end;
  if not v_failed then raise exception 'unavailable event continued issuing QR challenges'; end if;
end $$;
reset role;

-- A checked-in registration cannot be cancelled and attendance evidence prevents event deletion.
do $$
declare v_failed boolean:=false;
begin
  begin
    update public.event_registrations set status='cancelled',cancelled_at=pg_catalog.now()
      where event_id='aaaaaaaa-0000-4000-8000-000000000001'
        and user_id='22222222-2222-4222-8222-222222222222';
  exception when check_violation then v_failed:=true; end;
  if not v_failed then raise exception 'checked-in registration was allowed to be cancelled'; end if;

  -- Account deletion anonymizes the attendance receipt instead of blocking deletion or erasing event evidence.
  delete from auth.users where id='22222222-2222-4222-8222-222222222222';
  if not exists(select 1 from public.event_attendance
    where event_id='aaaaaaaa-0000-4000-8000-000000000001' and user_id is null and registration_id is null) then
    raise exception 'account deletion did not preserve anonymized attendance evidence';
  end if;

  v_failed:=false;
  begin delete from public.events where id='aaaaaaaa-0000-4000-8000-000000000001';
  exception when foreign_key_violation then v_failed:=true; end;
  if not v_failed then raise exception 'event with attendance history was deleted'; end if;
  if not exists(select 1 from public.event_attendance where event_id='aaaaaaaa-0000-4000-8000-000000000001') then
    raise exception 'attendance history was not preserved';
  end if;
end $$;
drop table public.phase9_qr_test_tokens;
select 'Phase 9 PostgreSQL QR attendance runtime checks passed' as result;
