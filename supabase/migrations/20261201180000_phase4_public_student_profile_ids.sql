begin;

-- Phase 4 follow-up: opaque public student IDs and privacy-safe Campus Board links.
-- Kept separate from the original Phase 4 migration so current mainline history is preserved.
alter table public.profiles
  add column if not exists public_id uuid not null default gen_random_uuid();

create unique index if not exists profiles_public_id_uidx on public.profiles(public_id);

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
       and new.avatar_path !~ ('^' || old.user_id::text || '/[0-9a-fA-F-]{36}[.](jpg|jpeg|png|webp)$') then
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



create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.public_id as id,
  p.full_name,
  p.avatar_path as avatar_url,
  p.college_id,
  p.department,
  p.bio,
  p.verified_campus_badge
from public.profiles p
where p.is_active=true and p.role='student';



revoke all on public.public_profiles from public;
grant select on public.public_profiles to anon, authenticated;

-- Campus Board posts carry a public, opaque profile reference. The Auth UUID is
-- never exposed through the public profile view or public post preview RPC.
alter table public.campus_posts
  add column if not exists public_profile_id uuid,
  add column if not exists public_avatar_path text;

do $public_profile_fk$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid='public.campus_posts'::regclass
      and conname='campus_posts_public_profile_id_fkey'
  ) then
    alter table public.campus_posts
      add constraint campus_posts_public_profile_id_fkey
      foreign key (public_profile_id) references public.profiles(public_id)
      on delete set null;
  end if;
end
$public_profile_fk$;

create index if not exists campus_posts_public_profile_id_idx
  on public.campus_posts(public_profile_id);

update public.campus_posts cp
set public_profile_id=p.public_id,
    public_avatar_path=p.avatar_path
from public.profiles p
where p.user_id=cp.user_id
  and (cp.public_profile_id is distinct from p.public_id
    or cp.public_avatar_path is distinct from p.avatar_path);

create or replace function public.sync_campus_post_public_profile_id()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  select p.public_id,p.avatar_path
    into new.public_profile_id,new.public_avatar_path
  from public.profiles p
  where p.user_id=new.user_id
    and p.role='student'
    and p.is_active=true;
  return new;
end
$function$;

revoke all on function public.sync_campus_post_public_profile_id() from public, anon, authenticated;
drop trigger if exists campus_posts_sync_public_profile_id on public.campus_posts;
create trigger campus_posts_sync_public_profile_id
before insert or update of user_id on public.campus_posts
for each row execute function public.sync_campus_post_public_profile_id();

create or replace function public.sync_student_avatar_to_campus_posts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.avatar_path is distinct from old.avatar_path then
    update public.campus_posts
      set public_avatar_path=new.avatar_path
    where user_id=new.user_id;
  end if;
  if new.full_name is distinct from old.full_name then
    update public.campus_posts
      set display_name=new.full_name
    where user_id=new.user_id;
  end if;
  return new;
end
$function$;
revoke all on function public.sync_student_avatar_to_campus_posts() from public, anon, authenticated;
drop trigger if exists profiles_sync_campus_post_avatar on public.profiles;
create trigger profiles_sync_campus_post_public_identity
after update of avatar_path,full_name on public.profiles
for each row execute function public.sync_student_avatar_to_campus_posts();

drop function if exists public.get_public_campus_board_posts(uuid);
create function public.get_public_campus_board_posts(p_college_id uuid)
returns table (
  id uuid,
  display_name text,
  academic_year text,
  post_type text,
  custom_type text,
  body text,
  image_url text,
  status text,
  expires_at timestamptz,
  created_at timestamptz,
  college_name text,
  public_profile_id uuid,
  public_avatar_path text
)
language sql
stable
security definer
set search_path = ''
as $function$
  select p.id, p.display_name, p.academic_year, p.post_type, p.custom_type,
         p.body, p.image_url, p.status, p.expires_at, p.created_at, c.name,
         p.public_profile_id,p.public_avatar_path
  from public.campus_posts p
  join public.colleges c on c.id=p.college_id and c.is_active=true
  where p.college_id=p_college_id
    and p.visibility='all'
    and p.status='active'
    and (p.expires_at is null or p.expires_at>pg_catalog.now())
    and not exists (
      select 1 from public.campus_post_reports r where r.post_id=p.id
    )
  order by p.created_at desc
  limit 100;
$function$;
revoke all on function public.get_public_campus_board_posts(uuid) from public, authenticated;
grant execute on function public.get_public_campus_board_posts(uuid) to anon;

commit;
