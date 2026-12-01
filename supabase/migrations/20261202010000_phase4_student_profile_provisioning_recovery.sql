-- Phase 4 recovery: restore safe student profile provisioning on installations
-- where the legacy Campus Board signup trigger exists but Phase 4's role/schema
-- migration has not been reconciled. Idempotent by user_id; never overwrites admins.
begin;

alter table public.profiles
  add column if not exists phone text,
  add column if not exists roll_number text,
  add column if not exists college_email text,
  add column if not exists college_email_verified boolean not null default false,
  add column if not exists verified_campus_badge boolean not null default false,
  add column if not exists campus_verified_at timestamptz,
  add column if not exists verification_method text,
  add column if not exists department text,
  add column if not exists graduation_year integer,
  add column if not exists bio text,
  add column if not exists avatar_path text,
  add column if not exists account_settings jsonb not null default '{}'::jsonb;

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('super_admin','college_admin','student'));
alter table public.profiles drop constraint if exists profile_college_role_check;
alter table public.profiles add constraint profile_college_role_check
  check (
    (role='super_admin' and college_id is null) or
    (role='college_admin' and college_id is not null) or
    role='student'
  );

do $preflight$
begin
  if exists (
    select 1 from public.profiles
    where role not in ('super_admin','college_admin','student')
  ) then
    raise exception 'Unexpected profiles.role values; aborting Phase 4 recovery';
  end if;
  if exists (
    select 1 from public.profiles p
    join public.campus_members m on m.user_id=p.user_id
    where p.role <> 'student'
  ) then
    raise exception 'A Campus Board member is already mapped to a non-student profile; manual reconciliation required';
  end if;
end
$preflight$;

-- Keep legacy verified members verified. A Campus Board membership was only
-- created after the old college-domain check, so this is a trusted migration.
insert into public.profiles (
  user_id,email,full_name,role,college_id,is_active,
  college_email,college_email_verified,verified_campus_badge,
  campus_verified_at,verification_method
)
select m.user_id,lower(coalesce(u.email,m.email)),m.full_name,'student',m.college_id,true,
       lower(m.email),true,true,coalesce(m.updated_at,m.created_at),'email_domain'
from public.campus_members m
join auth.users u on u.id=m.user_id
on conflict (user_id) do nothing;

-- Provision every other real (non-anonymous) Auth identity as an unverified
-- student. Admin profiles and pending admin invitations are never overwritten.
insert into public.profiles (user_id,email,full_name,role,is_active)
select u.id,lower(u.email),
       nullif(trim(coalesce(u.raw_user_meta_data->>'full_name',u.raw_user_meta_data->>'name','')),''),
       'student',true
from auth.users u
where u.email is not null
  and coalesce(u.is_anonymous,false)=false
  and not exists (select 1 from public.profiles p where p.user_id=u.id)
  and not exists (
    select 1 from public.admin_invitations i
    where lower(i.email)=lower(u.email)
      and i.status='pending' and i.expires_at>now()
  )
on conflict (user_id) do nothing;

create index if not exists profiles_college_verified_idx
  on public.profiles(college_id,college_email_verified) where role='student';

-- Profile creation is server-side. Client-side signup never gets permission to
-- assign its own role or verification status.
create or replace function public.handle_campus_member_signup()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  display_name text;
begin
  if coalesce(new.is_anonymous,false) or new.email is null then
    return new;
  end if;

  if exists (
    select 1 from public.profiles p
    where p.user_id=new.id and (p.role <> 'student' or p.is_active is not true)
  ) or exists (
    select 1 from public.admin_invitations i
    where lower(i.email)=lower(new.email)
      and i.status='pending' and i.expires_at>pg_catalog.now()
  ) then
    return new;
  end if;

  display_name := nullif(trim(coalesce(
    new.raw_user_meta_data->>'full_name',new.raw_user_meta_data->>'name',''
  )),'');
  insert into public.profiles(user_id,email,full_name,role,is_active)
  values(new.id,lower(new.email),display_name,'student',true)
  on conflict(user_id) do nothing;
  return new;
end
$function$;
revoke all on function public.handle_campus_member_signup() from public,anon,authenticated;

drop trigger if exists on_auth_user_created_campus_member on auth.users;
create trigger on_auth_user_created_campus_member
  after insert on auth.users
  for each row execute function public.handle_campus_member_signup();

drop trigger if exists on_auth_user_email_confirmed_campus_member on auth.users;
create trigger on_auth_user_email_confirmed_campus_member
  after update of email_confirmed_at on auth.users
  for each row
  when (old.email_confirmed_at is null and new.email_confirmed_at is not null)
  execute function public.handle_campus_member_signup();

-- Student self-service edits are limited to ordinary profile fields.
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
       or new.roll_number is distinct from old.roll_number then
      raise exception 'Protected profile fields can only be changed by Hapn verification or an authorized admin'
        using errcode='42501';
    end if;
  end if;

  if new.college_id is distinct from old.college_id then
    new.college_email := null;
    new.college_email_verified := false;
    new.verified_campus_badge := false;
    new.campus_verified_at := null;
    new.verification_method := null;
  end if;

  if new.college_id is not null and not exists (
    select 1 from public.colleges c where c.id=new.college_id and c.is_active=true
  ) then
    raise exception 'Choose an active college' using errcode='23514';
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end
$function$;
revoke all on function public.guard_student_profile_update() from public,anon,authenticated;
drop trigger if exists profiles_guard_student_update on public.profiles;
create trigger profiles_guard_student_update
  before update on public.profiles
  for each row execute function public.guard_student_profile_update();


-- College changes revoke the previous membership projection as well as the
-- verification state. This is deliberately separate from the ordinary-field
-- guard so the cleanup runs with a narrowly scoped SECURITY DEFINER function.
create or replace function public.reset_student_verification_on_college_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.college_id is distinct from old.college_id then
    new.college_email := null;
    new.college_email_verified := false;
    new.verified_campus_badge := false;
    new.campus_verified_at := null;
    new.verification_method := null;
    delete from public.campus_members where user_id=old.user_id;
    delete from public.campus_member_private where user_id=old.user_id;
  end if;
  return new;
end
$function$;
revoke all on function public.reset_student_verification_on_college_change() from public,anon,authenticated;
drop trigger if exists profiles_reset_verification_on_college_change on public.profiles;
create trigger profiles_reset_verification_on_college_change
  before update of college_id on public.profiles
  for each row execute function public.reset_student_verification_on_college_change();

drop policy if exists "Students update own profile" on public.profiles;
create policy "Students update own profile"
  on public.profiles for update to authenticated
  using(user_id=(select auth.uid()) and role='student' and is_active=true)
  with check(user_id=(select auth.uid()) and role='student' and is_active=true);

commit;
