-- Phase 7 hardening: only verified active students may request a club membership.
-- The SECURITY DEFINER helper avoids requiring browser SELECT access to profile rows.
begin;

create or replace function public.is_verified_student_for_college(p_college_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $verified_student$
  select exists (
    select 1 from public.profiles p
    where p.user_id = (select auth.uid())
      and p.role = 'student'
      and p.is_active is true
      and p.college_email_verified is true
      and p.college_id = p_college_id
  );
$verified_student$;
revoke all on function public.is_verified_student_for_college(uuid) from public, anon;
grant execute on function public.is_verified_student_for_college(uuid) to authenticated;

drop policy if exists "Students request club membership" on public.club_memberships;
drop policy if exists "Verified students request club membership" on public.club_memberships;
create policy "Verified students request club membership"
  on public.club_memberships for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and status = 'pending'
    and club_role = 'member'
    and exists (
      select 1 from public.clubs c
      where c.id = public.club_memberships.club_id
        and c.status = 'approved'
        and c.college_id = public.current_college_id()
        and public.is_verified_student_for_college(c.college_id)
    )
  );

commit;
