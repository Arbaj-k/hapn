-- Phase 4: college verification and centralized student profiles.
-- Additive and compatibility-focused: existing admin profiles and campus memberships remain intact.
begin;

alter table public.profiles
  drop constraint if exists profiles_role_check;
alter table public.profiles
  add constraint profiles_role_check
  check (role in ('super_admin','college_admin','student'));

alter table public.profiles
  drop constraint if exists profile_college_role_check;
alter table public.profiles
  add constraint profile_college_role_check
  check (
    (role = 'super_admin' and college_id is null) or
    (role = 'college_admin' and college_id is not null) or
    (role = 'student')
  );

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

alter table public.profiles
  add constraint profiles_phone_length check (phone is null or char_length(phone) <= 24),
  add constraint profiles_roll_number_length check (roll_number is null or char_length(roll_number) <= 80),
  add constraint profiles_college_email_format check (
    college_email is null or (
      char_length(college_email) between 5 and 254
      and college_email = lower(college_email)
      and college_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    )
  ),
  add constraint profiles_verification_method_check check (
    verification_method is null or verification_method in ('email_domain','manual_admin')
  ),
  add constraint profiles_graduation_year_check check (
    graduation_year is null or graduation_year between 2000 and 2100
  ),
  add constraint profiles_department_length check (department is null or char_length(department) <= 120),
  add constraint profiles_bio_length check (bio is null or char_length(bio) <= 500),
  add constraint profiles_account_settings_object check (jsonb_typeof(account_settings) = 'object'),
  add constraint profiles_avatar_path_owner check (
    avatar_path is null or avatar_path ~ (
      '^' || user_id::text || '/[0-9a-fA-F-]{36}[.](jpg|jpeg|png|webp)$'
    )
  );

create index if not exists profiles_college_verified_idx
  on public.profiles (college_id, college_email_verified)
  where role = 'student';

-- Existing Campus Board members already passed the old domain verification flow.
-- Preserve their verified status while creating their centralized profile.
insert into public.profiles (
  user_id,email,full_name,role,college_id,is_active,
  college_email,college_email_verified,verified_campus_badge,
  campus_verified_at,verification_method
)
select
  m.user_id, lower(m.email), m.full_name, 'student', m.college_id, true,
  lower(m.email), true, true, coalesce(m.updated_at,m.created_at), 'email_domain'
from public.campus_members m
on conflict (user_id) do nothing;

-- Backfill all existing non-anonymous Auth identities. No existing admin row is replaced.
insert into public.profiles (user_id,email,full_name,role,is_active)
select
  u.id, lower(u.email),
  nullif(trim(coalesce(u.raw_user_meta_data->>'full_name',u.raw_user_meta_data->>'name','')),''),
  'student', true
from auth.users u
where u.email is not null
  and coalesce(u.is_anonymous,false) = false
  and not exists (select 1 from public.profiles p where p.user_id = u.id)
  and not exists (
    select 1 from public.admin_invitations i
    where lower(i.email) = lower(u.email) and i.status = 'pending' and i.expires_at > now()
  )
on conflict (user_id) do nothing;

-- A student may edit only their own ordinary profile fields. Privileged and
-- verification fields are server/admin controlled and are guarded below.
drop policy if exists "Students update own profile" on public.profiles;
create policy "Students update own profile"
  on public.profiles for update to authenticated
  using (user_id = (select auth.uid()) and role = 'student' and is_active = true)
  with check (user_id = (select auth.uid()) and role = 'student' and is_active = true);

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

revoke all on function public.guard_student_profile_update() from public, anon, authenticated;
drop trigger if exists profiles_guard_student_update on public.profiles;
create trigger profiles_guard_student_update
  before update on public.profiles
  for each row execute function public.guard_student_profile_update();

-- Changing the selected college invalidates any previous verification and
-- removes the old campus membership/private contact row. Existing posts remain
-- as historical records under their original college.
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
    delete from public.campus_members where user_id = old.user_id;
    delete from public.campus_member_private where user_id = old.user_id;
  end if;
  return new;
end
$function$;

revoke all on function public.reset_student_verification_on_college_change() from public, anon, authenticated;
drop trigger if exists profiles_reset_verification_on_college_change on public.profiles;
create trigger profiles_reset_verification_on_college_change
  before update of college_id on public.profiles
  for each row execute function public.reset_student_verification_on_college_change();

create or replace function public.sync_student_name_to_campus_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.full_name is distinct from old.full_name then
    update public.campus_members set full_name = new.full_name, updated_at = pg_catalog.now()
    where user_id = new.user_id;
  end if;
  return new;
end
$function$;

revoke all on function public.sync_student_name_to_campus_member() from public, anon, authenticated;
drop trigger if exists profiles_sync_campus_member_name on public.profiles;
create trigger profiles_sync_campus_member_name
  after update of full_name on public.profiles
  for each row execute function public.sync_student_name_to_campus_member();

-- Normal Hapn accounts may use any confirmed email. College verification is a
-- separate step; only an approved, confirmed college domain creates membership.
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
    where p.user_id = new.id and (p.role <> 'student' or p.is_active is not true)
  ) or exists (
    select 1 from public.admin_invitations i
    where lower(i.email) = lower(new.email)
      and i.status = 'pending' and i.expires_at > pg_catalog.now()
  ) then
    return new;
  end if;

  display_name := nullif(trim(coalesce(new.raw_user_meta_data->>'full_name',new.raw_user_meta_data->>'name','')),'');
  insert into public.profiles (user_id,email,full_name,role,is_active)
  values (new.id,lower(new.email),display_name,'student',true)
  on conflict (user_id) do nothing;

  -- A confirmed primary Hapn login email is not, by itself, college verification.
  -- Students must verify the separately supplied college email or be approved
  -- through the assigned College Admin's manual review flow.
  return new;
end
$function$;
revoke all on function public.handle_campus_member_signup() from public, anon, authenticated;
drop trigger if exists on_auth_user_created_campus_member on auth.users;
create trigger on_auth_user_created_campus_member
  after insert on auth.users
  for each row execute function public.handle_campus_member_signup();

-- Also complete automatic campus verification when a new account confirms its
-- login email after the Auth user row was first inserted.
drop trigger if exists on_auth_user_email_confirmed_campus_member on auth.users;
create trigger on_auth_user_email_confirmed_campus_member
  after update of email_confirmed_at on auth.users
  for each row
  when (old.email_confirmed_at is null and new.email_confirmed_at is not null)
  execute function public.handle_campus_member_signup();

-- Keep the legacy Campus Board RPC compatible with the new student profile rows.
create or replace function public.ensure_campus_member()
returns table(user_id uuid,email text,college_id uuid,college_name text,full_name text,academic_year text)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  current_email text;
  mapped_college uuid;
  profile_role text;
  profile_active boolean;
  profile_college uuid;
  verified_email text;
  profile_verified boolean;
  display_name text;
begin
  if auth.uid() is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select p.role,p.is_active,p.full_name,p.college_id,p.college_email,p.college_email_verified
    into profile_role,profile_active,display_name,profile_college,verified_email,profile_verified
  from public.profiles p
  where p.user_id=auth.uid();

  if profile_role is null or profile_role <> 'student' or profile_active is not true then
    raise exception 'Active student account required' using errcode = '42501';
  end if;

  if profile_verified is not true or verified_email is null or profile_college is null then
    raise exception 'Verify your college email from your Hapn profile before entering Campus Board';
  end if;

  if not exists (
    select 1 from public.colleges c
    where c.id=profile_college and c.is_active=true
  ) then
    raise exception 'Your verified college is not currently active on Hapn';
  end if;

  current_email := verified_email;
  mapped_college := profile_college;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (auth.uid(),current_email,mapped_college,display_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return query
  select m.user_id,m.email,m.college_id,c.name,m.full_name,m.academic_year
  from public.campus_members m
  join public.colleges c on c.id=m.college_id
  where m.user_id=auth.uid();
end
$function$;
revoke all on function public.ensure_campus_member() from public, anon;
grant execute on function public.ensure_campus_member() to authenticated;

-- campus_members is a membership projection, not a second editable profile.
-- Clients can read their own row but cannot directly change email or college_id.
drop policy if exists "Campus members update own profile" on public.campus_members;
revoke insert, update, delete on public.campus_members from public, anon, authenticated;

create or replace function public.update_campus_member_profile(
  p_full_name text,
  p_academic_year text,
  p_whatsapp_phone text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_college uuid;
begin
  if v_uid is null then
    raise exception 'Please sign in first.' using errcode = '42501';
  end if;

  select p.college_id into v_college
  from public.profiles p
  where p.user_id=v_uid
    and p.role='student'
    and p.is_active=true
    and p.college_email_verified=true
    and p.verified_campus_badge=true;

  if v_college is null then
    raise exception 'Verified campus membership is required.' using errcode = '42501';
  end if;
  if not exists(select 1 from public.campus_members m where m.user_id=v_uid and m.college_id=v_college) then
    raise exception 'Verified campus membership is required.' using errcode = '42501';
  end if;

  if pg_catalog.length(pg_catalog.btrim(coalesce(p_full_name,''))) not between 1 and 50 then
    raise exception 'Enter a valid display name.';
  end if;
  if p_academic_year is null or p_academic_year not in ('1st Year','2nd Year','3rd Year','4th Year','Postgraduate') then
    raise exception 'Choose a valid academic year.';
  end if;
  if coalesce(p_whatsapp_phone,'')<>'' and p_whatsapp_phone !~ '^[+]?[0-9][0-9 -]{6,15}$' then
    raise exception 'Enter a valid WhatsApp number.';
  end if;

  update public.profiles
    set full_name=pg_catalog.btrim(p_full_name)
  where user_id=v_uid and role='student' and is_active=true;

  update public.campus_members
    set academic_year=p_academic_year,updated_at=pg_catalog.now()
  where user_id=v_uid and college_id=v_college;

  insert into public.campus_member_private(user_id,college_id,whatsapp_phone,updated_at)
  values (v_uid,v_college,nullif(pg_catalog.btrim(p_whatsapp_phone),''),pg_catalog.now())
  on conflict (user_id) do update
    set whatsapp_phone=excluded.whatsapp_phone,updated_at=excluded.updated_at;
end
$function$;
revoke all on function public.update_campus_member_profile(text,text,text) from public, anon;
grant execute on function public.update_campus_member_profile(text,text,text) to authenticated;

create table if not exists public.college_verification_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  college_id uuid not null references public.colleges(id) on delete restrict,
  college_email text not null,
  student_note text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references auth.users(id) on delete set null,
  admin_note text,
  created_at timestamptz not null default pg_catalog.now(),
  reviewed_at timestamptz,
  constraint college_verification_request_email check (
    char_length(college_email) between 5 and 254
    and college_email=lower(college_email)
    and college_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
  ),
  constraint college_verification_request_notes check (
    (student_note is null or char_length(student_note)<=500)
    and (admin_note is null or char_length(admin_note)<=1000)
  )
);
create unique index if not exists college_verification_one_pending_per_student
  on public.college_verification_requests(user_id) where status='pending';
create index if not exists college_verification_college_queue
  on public.college_verification_requests(college_id,status,created_at desc);

alter table public.college_verification_requests enable row level security;
-- No direct Data API access is granted to this queue. All reads and writes
-- go through the narrowly scoped SECURITY DEFINER RPCs below.
revoke all on public.college_verification_requests from public, anon, authenticated;

create or replace function public.close_stale_college_verification_requests()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.college_id is distinct from old.college_id then
    update public.college_verification_requests
      set status='rejected',
          admin_note='This request was closed because the student changed their selected college.',
          reviewed_at=pg_catalog.now()
    where user_id=old.user_id and status='pending';
  end if;
  return new;
end
$function$;
revoke all on function public.close_stale_college_verification_requests() from public, anon, authenticated;
drop trigger if exists profiles_close_stale_verification_requests on public.profiles;
create trigger profiles_close_stale_verification_requests
  after update of college_id on public.profiles
  for each row execute function public.close_stale_college_verification_requests();

create or replace function public.request_manual_college_verification(
  p_college_email text,
  p_student_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile public.profiles;
  v_id uuid;
  v_email text;
begin
  if auth.uid() is null then raise exception 'Sign in required' using errcode='42501'; end if;
  v_email := lower(trim(coalesce(p_college_email,'')));
  if char_length(v_email)<5 or char_length(v_email)>254
     or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' then
    raise exception 'Enter a valid college email address';
  end if;
  if p_student_note is not null and char_length(p_student_note)>500 then
    raise exception 'Note must be 500 characters or fewer';
  end if;
  if not exists (
    select 1 from auth.users u
    where u.id=auth.uid() and u.email_confirmed_at is not null
  ) then
    raise exception 'Verify your Hapn account email before requesting college verification';
  end if;

  select * into v_profile from public.profiles
  where user_id=auth.uid() and role='student' and is_active=true;
  if not found or v_profile.college_id is null then
    raise exception 'Choose your college in your profile first';
  end if;
  if not exists(select 1 from public.colleges c where c.id=v_profile.college_id and c.is_active=true) then
    raise exception 'Your selected college is not currently active on Hapn';
  end if;
  if exists (
    select 1 from public.college_verification_requests r
    where r.user_id=auth.uid() and r.status='pending'
  ) then
    raise exception 'You already have a pending verification request';
  end if;

  if exists (
    select 1 from public.college_verification_requests r
    where r.user_id=auth.uid() and r.created_at > pg_catalog.now()-interval '24 hours'
    group by r.user_id having count(*) >= 3
  ) then
    raise exception 'You have submitted too many manual verification requests. Try again tomorrow';
  end if;

  insert into public.college_verification_requests(user_id,college_id,college_email,student_note)
  values (auth.uid(),v_profile.college_id,v_email,nullif(trim(coalesce(p_student_note,'')),''))
  returning id into v_id;
  return v_id;
end
$function$;

revoke all on function public.request_manual_college_verification(text,text) from public, anon;
grant execute on function public.request_manual_college_verification(text,text) to authenticated;

create or replace function public.is_live_aal2_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    (select auth.uid()) is not null
    and (select auth.jwt())->>'aal' = 'aal2'
    and exists (
      select 1
      from auth.sessions s
      where s.id::text = (select auth.jwt())->>'session_id'
        and s.user_id = (select auth.uid())
        and s.aal::text = 'aal2'
        and (s.not_after is null or s.not_after > pg_catalog.now())
    );
$function$;
revoke all on function public.is_live_aal2_admin() from public, anon;
grant execute on function public.is_live_aal2_admin() to authenticated;

create or replace function public.review_college_verification_request(
  p_request_id uuid,
  p_approve boolean,
  p_admin_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_request public.college_verification_requests;
  v_admin uuid := auth.uid();
  v_name text;
begin
  if v_admin is null
     or not public.is_real_campus_user()
     or not public.is_live_aal2_admin()
     or not (public.is_super_admin() or public.is_college_admin()) then
    raise exception 'Active College Admin or Super Admin access required' using errcode='42501';
  end if;
  if p_admin_note is not null and char_length(p_admin_note)>1000 then
    raise exception 'Admin note must be 1000 characters or fewer';
  end if;

  select * into v_request
  from public.college_verification_requests
  where id=p_request_id
  for update;
  if not found then raise exception 'Verification request not found'; end if;
  if not exists(select 1 from public.colleges c where c.id=v_request.college_id and c.is_active=true) then
    raise exception 'This college is not currently active on Hapn';
  end if;
  if public.is_college_admin() and not public.is_super_admin()
     and public.current_college_id() is distinct from v_request.college_id then
    raise exception 'This request belongs to another college' using errcode='42501';
  end if;
  if v_request.status<>'pending' then raise exception 'This request has already been reviewed'; end if;

  update public.college_verification_requests
    set status=case when p_approve then 'approved' else 'rejected' end,
        reviewed_by=v_admin,admin_note=nullif(trim(coalesce(p_admin_note,'')),''),
        reviewed_at=pg_catalog.now()
  where id=p_request_id;

  if p_approve then
    update public.profiles
      set college_id=v_request.college_id
      where user_id=v_request.user_id and role='student' and is_active=true;
    update public.profiles
      set college_email=v_request.college_email,
          college_email_verified=true,
          verified_campus_badge=true,
          campus_verified_at=pg_catalog.now(),
          verification_method='manual_admin'
      where user_id=v_request.user_id and role='student' and is_active=true
      returning full_name into v_name;
    if not found then raise exception 'Student profile is unavailable'; end if;

    insert into public.campus_members(user_id,email,college_id,full_name)
    values (v_request.user_id,v_request.college_email,v_request.college_id,v_name)
    on conflict (user_id) do update
      set email=excluded.email,college_id=excluded.college_id,
          full_name=coalesce(excluded.full_name,campus_members.full_name),
          updated_at=pg_catalog.now();
  end if;

  return jsonb_build_object('success',true,'status',case when p_approve then 'approved' else 'rejected' end);
end
$function$;

revoke all on function public.review_college_verification_request(uuid,boolean,text) from public, anon;
grant execute on function public.review_college_verification_request(uuid,boolean,text) to authenticated;

create or replace function public.get_my_college_verification_request()
returns table(
  request_id uuid,
  college_id uuid,
  college_name text,
  college_email text,
  status text,
  student_note text,
  admin_note text,
  created_at timestamptz,
  reviewed_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null then raise exception 'Sign in required' using errcode='42501'; end if;
  return query
  select r.id,r.college_id,c.name,r.college_email,r.status,r.student_note,r.admin_note,r.created_at,r.reviewed_at
  from public.college_verification_requests r
  join public.colleges c on c.id=r.college_id
  where r.user_id=auth.uid()
  order by r.created_at desc
  limit 1;
end
$function$;
revoke all on function public.get_my_college_verification_request() from public, anon;
grant execute on function public.get_my_college_verification_request() to authenticated;

create or replace function public.get_college_verification_queue()
returns table(
  request_id uuid,
  student_id uuid,
  student_name text,
  college_id uuid,
  college_name text,
  college_email text,
  student_note text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null
     or not public.is_real_campus_user()
     or not public.is_live_aal2_admin()
     or not (public.is_super_admin() or public.is_college_admin()) then
    raise exception 'Active College Admin or Super Admin access required' using errcode='42501';
  end if;
  return query
  select r.id,r.user_id,p.full_name,r.college_id,c.name,r.college_email,r.student_note,r.created_at
  from public.college_verification_requests r
  join public.colleges c on c.id=r.college_id
  left join public.profiles p on p.user_id=r.user_id
  where r.status='pending'
    and (public.is_super_admin() or r.college_id=public.current_college_id())
  order by r.created_at asc;
end
$function$;
revoke all on function public.get_college_verification_queue() from public, anon;
grant execute on function public.get_college_verification_queue() to authenticated;

-- Opaque, short-lived, single-use tokens for college-email ownership checks.
create table if not exists public.college_verification_tokens (
  token_hash text primary key check (token_hash ~ '^[0-9a-f]{64}$'),
  user_id uuid not null references auth.users(id) on delete cascade,
  college_id uuid not null references public.colleges(id) on delete cascade,
  college_email text not null,
  return_path text not null default '/profile/',
  created_at timestamptz not null default pg_catalog.now(),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  constraint college_verification_token_return_path check (return_path like '/%' and return_path not like '//%'),
  constraint college_verification_token_email check (
    char_length(college_email) between 5 and 254
    and college_email=lower(college_email)
    and college_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
  )
);
create index if not exists college_verification_tokens_user_created
  on public.college_verification_tokens(user_id,created_at desc);
alter table public.college_verification_tokens enable row level security;
revoke all on public.college_verification_tokens from public, anon, authenticated;
grant all on public.college_verification_tokens to service_role;

create or replace function public.expire_college_verification_tokens_on_college_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.college_id is distinct from old.college_id then
    update public.college_verification_tokens
      set consumed_at=pg_catalog.now()
    where user_id=old.user_id and consumed_at is null;
  end if;
  return new;
end
$function$;
revoke all on function public.expire_college_verification_tokens_on_college_change() from public, anon, authenticated;
drop trigger if exists profiles_expire_college_verification_tokens on public.profiles;
create trigger profiles_expire_college_verification_tokens
  after update of college_id on public.profiles
  for each row execute function public.expire_college_verification_tokens_on_college_change();

create or replace function public.complete_college_email_verification(p_token_hash text,p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_token public.college_verification_tokens;
  v_name text;
begin
  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}
  where token_hash=p_token_hash and user_id=p_user_id and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then raise exception 'This verification link is invalid, expired, or already used'; end if;

  if not exists (
    select 1 from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then raise exception 'This college email domain is no longer approved'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_token.user_id and p.role='student' and p.is_active=true
  ) then raise exception 'Student profile is unavailable'; end if;

  update public.college_verification_tokens set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  -- Separate college change from verification so the reset trigger always runs.
  update public.profiles set college_id=v_token.college_id
  where user_id=v_token.user_id and college_id is distinct from v_token.college_id;
  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
    where user_id=v_token.user_id and role='student'
    returning full_name into v_name;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (v_token.user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text,uuid) from public, anon, authenticated;
grant execute on function public.complete_college_email_verification(text,uuid) to service_role;

-- Public profile projection deliberately exposes only the approved public fields.
-- The view owner is the only role that reads the private base table for this view.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.user_id as id,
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

-- Public avatars contain no profile PII. Uploads are private to the owner folder.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public=excluded.public,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view profile avatars" on storage.objects;
create policy "Public can view profile avatars"
  on storage.objects for select to anon,authenticated
  using (bucket_id='profile-avatars');

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  )
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

commit; or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then raise exception 'This verification link is invalid, expired, or already used'; end if;

  if not exists (
    select 1 from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then raise exception 'This college email domain is no longer approved'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_token.user_id and p.role='student' and p.is_active=true
  ) then raise exception 'Student profile is unavailable'; end if;

  update public.college_verification_tokens set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  -- Separate college change from verification so the reset trigger always runs.
  update public.profiles set college_id=v_token.college_id
  where user_id=v_token.user_id and college_id is distinct from v_token.college_id;
  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
    where user_id=v_token.user_id and role='student'
    returning full_name into v_name;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (v_token.user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text) from public, anon, authenticated;
grant execute on function public.complete_college_email_verification(text) to service_role;

-- Public profile projection deliberately exposes only the approved public fields.
-- The view owner is the only role that reads the private base table for this view.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.user_id as id,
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

-- Public avatars contain no profile PII. Uploads are private to the owner folder.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public=excluded.public,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view profile avatars" on storage.objects;
create policy "Public can view profile avatars"
  on storage.objects for select to anon,authenticated
  using (bucket_id='profile-avatars');

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  )
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

commit; or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then raise exception 'This verification link is invalid, expired, or already used'; end if;

  if not exists (
    select 1 from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then raise exception 'This college email domain is no longer approved'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_token.user_id and p.role='student' and p.is_active=true
  ) then raise exception 'Student profile is unavailable'; end if;

  update public.college_verification_tokens set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  -- Separate college change from verification so the reset trigger always runs.
  update public.profiles set college_id=v_token.college_id
  where user_id=v_token.user_id and college_id is distinct from v_token.college_id;
  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
    where user_id=v_token.user_id and role='student'
    returning full_name into v_name;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (v_token.user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text,uuid) from public, anon, authenticated;
grant execute on function public.complete_college_email_verification(text,uuid) to service_role;

-- Public profile projection deliberately exposes only the approved public fields.
-- The view owner is the only role that reads the private base table for this view.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.user_id as id,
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

-- Public avatars contain no profile PII. Uploads are private to the owner folder.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public=excluded.public,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view profile avatars" on storage.objects;
create policy "Public can view profile avatars"
  on storage.objects for select to anon,authenticated
  using (bucket_id='profile-avatars');

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  )
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

commit; or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then raise exception 'This verification link is invalid, expired, or already used'; end if;

  if not exists (
    select 1 from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then raise exception 'This college email domain is no longer approved'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_token.user_id and p.role='student' and p.is_active=true
  ) then raise exception 'Student profile is unavailable'; end if;

  update public.college_verification_tokens set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  -- Separate college change from verification so the reset trigger always runs.
  update public.profiles set college_id=v_token.college_id
  where user_id=v_token.user_id and college_id is distinct from v_token.college_id;
  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
    where user_id=v_token.user_id and role='student'
    returning full_name into v_name;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (v_token.user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text) from public, anon, authenticated;
grant execute on function public.complete_college_email_verification(text) to service_role;

-- Public profile projection deliberately exposes only the approved public fields.
-- The view owner is the only role that reads the private base table for this view.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.user_id as id,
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

-- Public avatars contain no profile PII. Uploads are private to the owner folder.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public=excluded.public,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view profile avatars" on storage.objects;
create policy "Public can view profile avatars"
  on storage.objects for select to anon,authenticated
  using (bucket_id='profile-avatars');

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  )
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

commit; or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then raise exception 'This verification link is invalid, expired, or already used'; end if;

  if not exists (
    select 1 from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then raise exception 'This college email domain is no longer approved'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_token.user_id and p.role='student' and p.is_active=true
  ) then raise exception 'Student profile is unavailable'; end if;

  update public.college_verification_tokens set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  -- Separate college change from verification so the reset trigger always runs.
  update public.profiles set college_id=v_token.college_id
  where user_id=v_token.user_id and college_id is distinct from v_token.college_id;
  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
    where user_id=v_token.user_id and role='student'
    returning full_name into v_name;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (v_token.user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text,uuid) from public, anon, authenticated;
grant execute on function public.complete_college_email_verification(text,uuid) to service_role;

-- Public profile projection deliberately exposes only the approved public fields.
-- The view owner is the only role that reads the private base table for this view.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.user_id as id,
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

-- Public avatars contain no profile PII. Uploads are private to the owner folder.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public=excluded.public,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view profile avatars" on storage.objects;
create policy "Public can view profile avatars"
  on storage.objects for select to anon,authenticated
  using (bucket_id='profile-avatars');

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  )
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

commit; or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then raise exception 'This verification link is invalid, expired, or already used'; end if;

  if not exists (
    select 1 from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then raise exception 'This college email domain is no longer approved'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_token.user_id and p.role='student' and p.is_active=true
  ) then raise exception 'Student profile is unavailable'; end if;

  update public.college_verification_tokens set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  -- Separate college change from verification so the reset trigger always runs.
  update public.profiles set college_id=v_token.college_id
  where user_id=v_token.user_id and college_id is distinct from v_token.college_id;
  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
    where user_id=v_token.user_id and role='student'
    returning full_name into v_name;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (v_token.user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text) from public, anon, authenticated;
grant execute on function public.complete_college_email_verification(text) to service_role;

-- Public profile projection deliberately exposes only the approved public fields.
-- The view owner is the only role that reads the private base table for this view.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.user_id as id,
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

-- Public avatars contain no profile PII. Uploads are private to the owner folder.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public=excluded.public,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view profile avatars" on storage.objects;
create policy "Public can view profile avatars"
  on storage.objects for select to anon,authenticated
  using (bucket_id='profile-avatars');

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  )
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

commit; or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then raise exception 'This verification link is invalid, expired, or already used'; end if;

  if not exists (
    select 1 from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then raise exception 'This college email domain is no longer approved'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_token.user_id and p.role='student' and p.is_active=true
  ) then raise exception 'Student profile is unavailable'; end if;

  update public.college_verification_tokens set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  -- Separate college change from verification so the reset trigger always runs.
  update public.profiles set college_id=v_token.college_id
  where user_id=v_token.user_id and college_id is distinct from v_token.college_id;
  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
    where user_id=v_token.user_id and role='student'
    returning full_name into v_name;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (v_token.user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text,uuid) from public, anon, authenticated;
grant execute on function public.complete_college_email_verification(text,uuid) to service_role;

-- Public profile projection deliberately exposes only the approved public fields.
-- The view owner is the only role that reads the private base table for this view.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.user_id as id,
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

-- Public avatars contain no profile PII. Uploads are private to the owner folder.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public=excluded.public,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view profile avatars" on storage.objects;
create policy "Public can view profile avatars"
  on storage.objects for select to anon,authenticated
  using (bucket_id='profile-avatars');

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  )
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

commit; or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then raise exception 'This verification link is invalid, expired, or already used'; end if;

  if not exists (
    select 1 from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then raise exception 'This college email domain is no longer approved'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_token.user_id and p.role='student' and p.is_active=true
  ) then raise exception 'Student profile is unavailable'; end if;

  update public.college_verification_tokens set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  -- Separate college change from verification so the reset trigger always runs.
  update public.profiles set college_id=v_token.college_id
  where user_id=v_token.user_id and college_id is distinct from v_token.college_id;
  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
    where user_id=v_token.user_id and role='student'
    returning full_name into v_name;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (v_token.user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text) from public, anon, authenticated;
grant execute on function public.complete_college_email_verification(text) to service_role;

-- Public profile projection deliberately exposes only the approved public fields.
-- The view owner is the only role that reads the private base table for this view.
create or replace view public.public_profiles
with (security_barrier = true)
as
select
  p.user_id as id,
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

-- Public avatars contain no profile PII. Uploads are private to the owner folder.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public=excluded.public,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Public can view profile avatars" on storage.objects;
create policy "Public can view profile avatars"
  on storage.objects for select to anon,authenticated
  using (bucket_id='profile-avatars');

drop policy if exists "Students upload own profile avatars" on storage.objects;
create policy "Students upload own profile avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students update own profile avatars" on storage.objects;
create policy "Students update own profile avatars"
  on storage.objects for update to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  )
  with check (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

drop policy if exists "Students delete own profile avatars" on storage.objects;
create policy "Students delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id='profile-avatars'
    and public.is_real_campus_user()
    and (storage.foldername(name))[1]=(select auth.uid())::text
  );

commit;