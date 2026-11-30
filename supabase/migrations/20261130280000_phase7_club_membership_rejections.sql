-- Phase 7: make membership decisions explicit for students and admins.
begin;

alter table public.club_memberships
  drop constraint if exists club_memberships_status_check;

alter table public.club_memberships
  add constraint club_memberships_status_check
  check (status in ('pending','active','rejected','left','removed'));

commit;
