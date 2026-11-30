-- Phase 7 hardening: only verified active students may request a club membership.
-- This closes the gap between the student-facing UI and the database authorization boundary.
begin;

drop policy if exists "Students request club membership" on public.club_memberships;
create policy "Verified students request club membership"
  on public.club_memberships for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and status = 'pending'
    and club_role = 'member'
    and exists (
      select 1
      from public.profiles p
      join public.clubs c on c.id = public.club_memberships.club_id
      where p.user_id = (select auth.uid())
        and p.role = 'student'
        and p.is_active is true
        and p.college_email_verified is true
        and p.college_id = c.college_id
        and c.status = 'approved'
        and c.college_id = public.current_college_id()
    )
  );

commit;
