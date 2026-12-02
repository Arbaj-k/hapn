\set ON_ERROR_STOP on

-- Minimal Supabase Storage-compatible fixture for Phase 19 avatar ownership.
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;

create schema auth;
create schema storage;
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create or replace function storage.foldername(name text)
returns text[] language sql immutable
as $$ select string_to_array(name,'/') $$;
create or replace function storage.filename(name text)
returns text language sql immutable
as $$ select (string_to_array(name,'/'))[array_length(string_to_array(name,'/'),1)] $$;

create table public.profiles(
  user_id uuid primary key,
  role text not null,
  is_active boolean not null default true
);
alter table public.profiles enable row level security;
create policy "Avatar test users read own profile" on public.profiles
for select to authenticated using(user_id=(select auth.uid()));
grant select on public.profiles to authenticated;

create table storage.buckets(
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[]
);
create table storage.objects(
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null,
  name text not null,
  owner_id text
);
alter table storage.objects enable row level security;
create policy "Public can view profile avatars" on storage.objects
for select to anon,authenticated using(bucket_id='profile-avatars');
grant usage on schema storage to authenticated, anon;
grant select,insert,update,delete on storage.objects to authenticated;
grant select on storage.buckets to authenticated, anon;

insert into public.profiles(user_id,role,is_active) values
('30000000-0000-4000-8000-000000000001','student',true),
('30000000-0000-4000-8000-000000000002','student',true),
('30000000-0000-4000-8000-000000000003','college_admin',true),
('30000000-0000-4000-8000-000000000004','student',false);

\ir ../supabase/migrations/20261201190000_phase19_profile_avatar_storage.sql

do $test$
begin
  if not exists(select 1 from storage.buckets where id='profile-avatars' and public and file_size_limit=2097152
    and allowed_mime_types=array['image/jpeg','image/png','image/webp']::text[]) then
    raise exception 'Avatar bucket settings are incorrect';
  end if;
  if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects'
    and policyname='Students upload own profile avatars') then
    raise exception 'Student avatar upload policy missing';
  end if;
end
$test$;

-- Active student can upload a UUID-named supported image under their own folder.
select set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000001',false);
set role authenticated;
insert into storage.objects(bucket_id,name,owner_id)
values('profile-avatars','30000000-0000-4000-8000-000000000001/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.webp',
'30000000-0000-4000-8000-000000000001');

-- Cross-user folder, unsafe filename, and non-student role must all be rejected.
do $test$
declare rejected boolean;
begin
  rejected:=false;
  begin
    insert into storage.objects(bucket_id,name,owner_id)
    values('profile-avatars','30000000-0000-4000-8000-000000000002/bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.png',
    '30000000-0000-4000-8000-000000000001');
  exception when insufficient_privilege then rejected:=true;
  end;
  if not rejected then raise exception 'Student uploaded into another user folder'; end if;

  rejected:=false;
  begin
    insert into storage.objects(bucket_id,name,owner_id)
    values('profile-avatars','30000000-0000-4000-8000-000000000001/avatar.svg',
    '30000000-0000-4000-8000-000000000001');
  exception when insufficient_privilege then rejected:=true;
  end;
  if not rejected then raise exception 'Unsupported avatar filename was accepted'; end if;
end
$test$;

update storage.objects
set name='30000000-0000-4000-8000-000000000001/cccccccc-cccc-4ccc-8ccc-cccccccccccc.jpg'
where bucket_id='profile-avatars';
do $test$
begin
  if not exists(select 1 from storage.objects where name like '%/cccccccc-cccc-4ccc-8ccc-cccccccccccc.jpg') then
    raise exception 'Owner could not update their avatar';
  end if;
end
$test$;
delete from storage.objects where bucket_id='profile-avatars';
reset role;

-- A College Admin cannot upload a student avatar; an inactive student cannot either.
select set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000003',false);
set role authenticated;
do $test$
declare rejected boolean:=false;
begin
  begin
    insert into storage.objects(bucket_id,name,owner_id)
    values('profile-avatars','30000000-0000-4000-8000-000000000003/dddddddd-dddd-4ddd-8ddd-dddddddddddd.png',
    '30000000-0000-4000-8000-000000000003');
  exception when insufficient_privilege then rejected:=true;
  end;
  if not rejected then raise exception 'College Admin uploaded a student avatar'; end if;
end
$test$;
reset role;

select set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000004',false);
set role authenticated;
do $test$
declare rejected boolean:=false;
begin
  begin
    insert into storage.objects(bucket_id,name,owner_id)
    values('profile-avatars','30000000-0000-4000-8000-000000000004/eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee.png',
    '30000000-0000-4000-8000-000000000004');
  exception when insufficient_privilege then rejected:=true;
  end;
  if not rejected then raise exception 'Inactive student uploaded an avatar'; end if;
end
$test$;
reset role;

select 'phase19 avatar storage runtime checks passed' as result;
