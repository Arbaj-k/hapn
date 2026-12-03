-- Phase 4 hardening: serialize manual verification requests per student.
-- The profile row lock keeps college selection stable while the request is validated.
-- The advisory transaction lock makes pending-request and 24-hour limits atomic.
begin;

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
  if auth.uid() is null then
    raise exception 'Sign in required' using errcode='42501';
  end if;

  -- Serialize simultaneous requests from this user before checking either limit.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(auth.uid()::text, 0)
  );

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

  select * into v_profile
  from public.profiles
  where user_id=auth.uid() and role='student' and is_active=true
  for update;

  if not found or v_profile.college_id is null then
    raise exception 'Choose your college in your profile first';
  end if;
  if not exists (
    select 1 from public.colleges c
    where c.id=v_profile.college_id and c.is_active=true
  ) then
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
    where r.user_id=auth.uid()
      and r.created_at > pg_catalog.now()-interval '24 hours'
    group by r.user_id having count(*) >= 3
  ) then
    raise exception 'You have submitted too many manual verification requests. Try again tomorrow';
  end if;

  insert into public.college_verification_requests(
    user_id,college_id,college_email,student_note
  )
  values (
    auth.uid(),v_profile.college_id,v_email,
    nullif(trim(coalesce(p_student_note,'')),'')
  )
  returning id into v_id;

  return v_id;
end
$function$;

revoke all on function public.request_manual_college_verification(text,text)
  from public, anon;
grant execute on function public.request_manual_college_verification(text,text)
  to authenticated;

commit;
