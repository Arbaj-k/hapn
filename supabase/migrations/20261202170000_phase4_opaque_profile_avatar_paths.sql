-- Phase 4 privacy hardening: opaque public avatar object names.
-- Existing UUID-folder objects are retained but no longer exposed through public
-- profile or Campus Board projections. New uploads use root-level random names.
begin;

alter table public.profiles
  drop constraint if exists profiles_avatar_path_owner;
alter table public.profiles
  add constraint profiles_avatar_path_owner check (
    avatar_path is null or
    avatar_path ~ ('^' || user_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$') or
    avatar_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  );

create or replace function public.guard_student_profile_update()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if auth.uid() = old.user_id then
    if new.email is distinct from old.email
       or new.role is distinct from old.role
       or new.is_active is distinct from old.is_active
       or new.college_email is distinct from old.college_email
       or new.college_email_verified is distinct from old.college_email_verified
       or new.verified_campus_badge is distinct from old.verified_campus_badge
       or new.campus_verified_at is distinct from old.campus_verified_at
       or new.verification_method is distinct from old.verification_method
       or new.roll_number is distinct from old.roll_number
       or new.public_id is distinct from old.public_id then
      raise exception 'Protected profile fields can only be changed by Hapn verification or an authorized admin'
        using errcode = '42501';
    end if;
    if new.avatar_path is distinct from old.avatar_path and new.avatar_path is not null
       and new.avatar_path !~ ('^' || old.user_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$')
       and new.avatar_path !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$' then
      raise exception 'Invalid avatar storage path' using errcode = '22023';
    end if;
  end if;
  if new.college_id is not null and not exists (
    select 1 from public.colleges c where c.id = new.college_id and c.is_active = true
  ) then
    raise exception 'Choose an active college' using errcode = '23514';
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end
$function$;

revoke all on function public.guard_student_profile_update() from public, anon, authenticated;

-- New uploads are root-level opaque UUID filenames. The bucket remains public
-- for intentional avatar display; writes are restricted to active students.
drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'profile-avatars'
  and owner_id = (select auth.uid())::text
  and position('/' in name) = 0
  and storage.filename(name) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  and exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active = true
  )
);

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
on storage.objects for update to authenticated
using (
  bucket_id = 'profile-avatars'
  and owner_id = (select auth.uid())::text
  and exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active = true
  )
)
with check (
  bucket_id = 'profile-avatars'
  and owner_id = (select auth.uid())::text
  and position('/' in name) = 0
  and storage.filename(name) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  and exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active = true
  )
);

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
on storage.objects for delete to authenticated
using (
  bucket_id = 'profile-avatars'
  and owner_id = (select auth.uid())::text
  and exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active = true
  )
);

-- Keep old object bytes for rollback, but suppress their UUID-bearing paths from
-- public APIs until the owner uploads a new opaque-path avatar.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.public_id as id,
  p.full_name,
  case
    when p.avatar_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$' then p.avatar_path
    else null
  end as avatar_url,
  p.college_id,
  p.department,
  p.bio,
  p.verified_campus_badge
from public.profiles p
where p.is_active = true and p.role = 'student';

revoke all on public.public_profiles from public;
grant select on public.public_profiles to anon, authenticated;

create or replace function public.sync_student_avatar_to_campus_posts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  public_avatar text;
begin
  public_avatar := case
    when new.avatar_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$' then new.avatar_path
    else null
  end;
  if new.avatar_path is distinct from old.avatar_path then
    update public.campus_posts
      set public_avatar_path = public_avatar
    where user_id = new.user_id;
  end if;
  if new.full_name is distinct from old.full_name then
    update public.campus_posts
      set display_name = new.full_name
    where user_id = new.user_id;
  end if;
  return new;
end
$function$;

revoke all on function public.sync_student_avatar_to_campus_posts() from public, anon, authenticated;

-- New posts must also filter legacy Auth-UUID avatar paths. The earlier
-- public-profile migration has a BEFORE trigger that otherwise copies avatar_path
-- directly from profiles on every new post.
create or replace function public.sync_campus_post_public_profile_id()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  select p.public_id,
         case
           when p.avatar_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)
set public_avatar_path = case
  when p.avatar_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$' then p.avatar_path
  else null
end
from public.profiles p
where p.user_id = cp.user_id
  and cp.public_avatar_path is distinct from case
    when p.avatar_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$' then p.avatar_path
    else null
  end;

commit;

             then p.avatar_path
           else null
         end
    into new.public_profile_id,new.public_avatar_path
  from public.profiles p
  where p.user_id=new.user_id
    and p.role='student'
    and p.is_active=true;
  return new;
end
$function$;

revoke all on function public.sync_campus_post_public_profile_id() from public, anon, authenticated;

update public.campus_posts cp
set public_avatar_path = case
  when p.avatar_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$' then p.avatar_path
  else null
end
from public.profiles p
where p.user_id = cp.user_id
  and cp.public_avatar_path is distinct from case
    when p.avatar_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$' then p.avatar_path
    else null
  end;

commit;
