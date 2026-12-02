\set ON_ERROR_STOP on

-- Isolated runtime fixture for the forward event and poster tenant-scope migration.
do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $roles$;

create schema auth;
create schema storage;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb)
$$;
create function storage.foldername(name text) returns text[] language sql immutable as $$
  select case when position('/' in name)>0
    then string_to_array(regexp_replace(name,'/[^/]*$',''),'/')
    else array[]::text[] end
$$;
grant usage on schema auth, storage to anon, authenticated;
grant execute on function auth.uid(), auth.jwt(), storage.foldername(text) to anon, authenticated;

create table public.colleges(id uuid primary key, name text not null, is_active boolean not null default true);
insert into public.colleges values
 ('aaaaaaaa-1111-4111-8111-111111111111','College A',true),
 ('bbbbbbbb-2222-4222-8222-222222222222','College B',true);
create table public.profiles(user_id uuid primary key, role text not null, college_id uuid, is_active boolean not null default true);
insert into public.profiles values
 ('11111111-1111-4111-8111-111111111111','college_admin','aaaaaaaa-1111-4111-8111-111111111111',true),
 ('22222222-2222-4222-8222-222222222222','super_admin',null,true);
create table public.events(
 id uuid primary key default gen_random_uuid(),
 college_id uuid references public.colleges(id),
 title text not null,
 is_published boolean not null default true
);
create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text not null,name text not null);

create function public.is_super_admin() returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='super_admin' and p.is_active) $$;
create function public.is_college_admin() returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.profiles p join public.colleges c on c.id=p.college_id and c.is_active where p.user_id=auth.uid() and p.role='college_admin' and p.is_active) $$;
create function public.current_college_id() returns uuid language sql stable security definer set search_path=''
as $$ select p.college_id from public.profiles p join public.colleges c on c.id=p.college_id and c.is_active where p.user_id=auth.uid() and p.role='college_admin' and p.is_active limit 1 $$;
grant execute on function public.is_super_admin(), public.is_college_admin(), public.current_college_id() to authenticated;

alter table public.events enable row level security;
alter table storage.objects enable row level security;
grant select,insert,update,delete on public.events to authenticated;
grant select on public.events to anon;
grant select,insert,update,delete on storage.objects to authenticated;
create policy "Public read published events" on public.events for select to anon using(is_published=true);

-- Simulate permissive legacy global policies. PostgreSQL ORs permissive policies.
create policy "Admins with MFA can read all events" on public.events for select to authenticated using(true);
create policy "Admins with MFA can insert events" on public.events for insert to authenticated with check(true);
create policy "Admins with MFA can update events" on public.events for update to authenticated using(true) with check(true);
create policy "Admins with MFA can delete events" on public.events for delete to authenticated using(true);
create policy "Admins with MFA can upload event posters" on storage.objects for insert to authenticated with check(bucket_id='event-posters');
create policy "Admins with MFA can update event posters" on storage.objects for update to authenticated using(bucket_id='event-posters') with check(bucket_id='event-posters');
create policy "Admins with MFA can delete event posters" on storage.objects for delete to authenticated using(bucket_id='event-posters');

\i supabase/migrations/20261202123000_harden_event_poster_college_scope.sql

-- College Admin AAL2 can publish and upload only in College A's folder.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2"}',false);
set role authenticated;
insert into public.events(college_id,title) values ('aaaaaaaa-1111-4111-8111-111111111111','College A event');
insert into storage.objects(bucket_id,name) values ('event-posters','aaaaaaaa-1111-4111-8111-111111111111/poster.png');

do $college_admin_boundary$ begin
  begin
    insert into public.events(college_id,title) values ('bbbbbbbb-2222-4222-8222-222222222222','Cross-college event');
    raise exception 'FAIL: College Admin created event for another college';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into storage.objects(bucket_id,name) values ('event-posters','bbbbbbbb-2222-4222-8222-222222222222/poster.png');
    raise exception 'FAIL: College Admin uploaded poster into another college folder';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.events set college_id='bbbbbbbb-2222-4222-8222-222222222222'
    where title='College A event';
    raise exception 'FAIL: College Admin reassigned event to another college';
  exception when insufficient_privilege then null;
  end;
  raise notice 'PASS: College Admin is tenant-scoped for event and poster writes';
end $college_admin_boundary$;
reset role;

-- Super Admin AAL2 can create events and upload posters across colleges.
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2"}',false);
set role authenticated;
insert into public.events(college_id,title) values ('bbbbbbbb-2222-4222-8222-222222222222','Super Admin cross-college event');
insert into storage.objects(bucket_id,name) values ('event-posters','super-admin/global-poster.png');
reset role;

-- AAL1 is denied even when the role and tenant match.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',false);
set role authenticated;
do $aal1_boundary$ begin
  begin
    insert into public.events(college_id,title) values ('aaaaaaaa-1111-4111-8111-111111111111','AAL1 event');
    raise exception 'FAIL: AAL1 College Admin event write accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into storage.objects(bucket_id,name) values ('event-posters','aaaaaaaa-1111-4111-8111-111111111111/aal1.png');
    raise exception 'FAIL: AAL1 College Admin poster upload accepted';
  exception when insufficient_privilege then null;
  end;
  raise notice 'PASS: AAL1 event and poster writes denied';
end $aal1_boundary$;
reset role;

do $final_assertions$ begin
  if exists(select 1 from pg_policies where schemaname='public' and tablename='events' and policyname like 'Admins with MFA can %') then
    raise exception 'FAIL: legacy global event policies remain';
  end if;
  if exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname like 'Admins with MFA can %') then
    raise exception 'FAIL: legacy global poster policies remain';
  end if;
  if not exists(select 1 from public.events where title='College A event')
     or not exists(select 1 from public.events where title='Super Admin cross-college event')
     or (select count(*) from storage.objects where bucket_id='event-posters') <> 2 then
    raise exception 'FAIL: expected authorized event/poster records missing';
  end if;
  raise notice 'PASS: forward event/poster migration runtime assertions';
end $final_assertions$;
