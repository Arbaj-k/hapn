-- The events INSERT/UPDATE RLS policies inspect club_event_publish_policies.
-- The table was created with SELECT revoked from authenticated, causing even
-- standalone College Admin event inserts to fail during policy evaluation.
-- Restore SELECT with narrow RLS visibility: own college for College Admins,
-- own managed club for active Club Leads only.
begin;

grant select on table public.club_event_publish_policies to authenticated;

drop policy if exists "Admins and club leads read scoped publish policies"
  on public.club_event_publish_policies;

create policy "Admins and club leads read scoped publish policies"
on public.club_event_publish_policies
for select
to authenticated
using (
  (
    public.is_college_admin()
    and exists (
      select 1
      from public.clubs c
      where c.id = club_event_publish_policies.club_id
        and c.college_id = public.current_college_id()
    )
  )
  or exists (
    select 1
    from public.club_memberships m
    where m.club_id = club_event_publish_policies.club_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
      and m.club_role = 'lead'
  )
);

commit;
