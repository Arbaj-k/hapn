begin;

-- The public profile projection must not run as a SECURITY DEFINER view.
-- Keep the privileged read behind a private, fixed-shape function that returns
-- only fields intentionally published on student profile cards.
create or replace function private.get_public_student_profiles()
returns table (
  id uuid,
  full_name text,
  avatar_url text,
  college_id uuid,
  department text,
  bio text,
  verified_campus_badge boolean
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    p.public_id,
    p.full_name,
    p.avatar_path,
    p.college_id,
    p.department,
    p.bio,
    p.verified_campus_badge
  from public.profiles p
  where p.is_active = true
    and p.role = 'student'::text;
$function$;

revoke all on function private.get_public_student_profiles() from public;
grant usage on schema private to anon;
grant execute on function private.get_public_student_profiles() to anon, authenticated;

create or replace view public.public_profiles
with (security_barrier = true, security_invoker = true)
as
select
  p.id,
  p.full_name,
  p.avatar_url,
  p.college_id,
  p.department,
  p.bio,
  p.verified_campus_badge
from private.get_public_student_profiles() p;

revoke all on public.public_profiles from public;
grant select on public.public_profiles to anon, authenticated;

commit;
