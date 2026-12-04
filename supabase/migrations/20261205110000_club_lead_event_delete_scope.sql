-- Club leads may remove only their own club's events; registration FK restricts
-- deletion once student registration records exist.
begin;
drop policy if exists "Club leads delete own club events" on public.events;
create policy "Club leads delete own club events" on public.events
for delete to authenticated
using (public.is_live_club_lead_for_club(club_id));
commit;
