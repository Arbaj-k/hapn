-- A lead role is usable only while the owning Hapn student profile is active.
begin;
create or replace function public.is_my_club_event_admin()
returns boolean language sql stable security definer set search_path=''
as $fn$
  select exists (
    select 1 from public.profiles p
    join public.club_memberships m on m.user_id=p.user_id and m.status='active' and m.club_role='lead'
    join public.clubs c on c.id=m.club_id and c.status='approved'
    join public.colleges co on co.id=c.college_id and co.is_active=true
    where p.user_id=(select auth.uid()) and p.role='student' and p.is_active=true
  );
$fn$;
revoke all on function public.is_my_club_event_admin() from public,anon;
grant execute on function public.is_my_club_event_admin() to authenticated;

create or replace function public.is_live_club_lead_for_club(p_club_id uuid)
returns boolean language sql stable security definer set search_path=''
as $fn$
  select auth.uid() is not null
    and coalesce(auth.jwt()->>'aal','')='aal2'
    and exists(select 1 from auth.sessions s where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=auth.uid())
    and exists (
      select 1 from public.profiles p
      join public.club_memberships m on m.user_id=p.user_id and m.status='active' and m.club_role='lead'
      join public.clubs c on c.id=m.club_id and c.status='approved'
      join public.colleges co on co.id=c.college_id and co.is_active=true
      where p.user_id=auth.uid() and p.role='student' and p.is_active=true and m.club_id=p_club_id
    );
$fn$;
revoke all on function public.is_live_club_lead_for_club(uuid) from public,anon;
grant execute on function public.is_live_club_lead_for_club(uuid) to authenticated;

create or replace function public.is_live_club_lead_for_college_folder(p_folder text)
returns boolean language sql stable security definer set search_path=''
as $fn$
  select auth.uid() is not null and coalesce(auth.jwt()->>'aal','')='aal2'
    and exists(select 1 from auth.sessions s where s.id=nullif(auth.jwt()->>'session_id','')::uuid and s.user_id=auth.uid())
    and exists (
      select 1 from public.profiles p
      join public.club_memberships m on m.user_id=p.user_id and m.status='active' and m.club_role='lead'
      join public.clubs c on c.id=m.club_id and c.status='approved'
      join public.colleges co on co.id=c.college_id and co.is_active=true
      where p.user_id=auth.uid() and p.role='student' and p.is_active=true and c.college_id::text=p_folder
    );
$fn$;
revoke all on function public.is_live_club_lead_for_college_folder(text) from public,anon;
grant execute on function public.is_live_club_lead_for_college_folder(text) to authenticated;
commit;
