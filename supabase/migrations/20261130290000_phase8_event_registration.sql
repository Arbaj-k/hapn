-- Phase 8: first-party event registration. Additive; legacy events remain external.
begin;

alter table public.events
  add column if not exists registration_mode text not null default 'external',
  add column if not exists registration_capacity integer,
  add column if not exists internal_registration_deadline timestamptz;

alter table public.events
  drop constraint if exists events_registration_mode_check;
alter table public.events
  add constraint events_registration_mode_check
  check (registration_mode in ('external','internal'));
alter table public.events
  drop constraint if exists events_registration_capacity_check;
alter table public.events
  add constraint events_registration_capacity_check
  check (registration_capacity is null or registration_capacity between 1 and 1000000);

create table if not exists public.event_registrations (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'confirmed' check (status in ('confirmed','cancelled')),
  registered_at timestamptz not null default now(),
  cancelled_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint event_registrations_user_event_unique unique (event_id,user_id),
  constraint event_registrations_cancelled_at_check
    check ((status = 'cancelled' and cancelled_at is not null) or (status = 'confirmed' and cancelled_at is null))
);
create index if not exists event_registrations_user_recent_idx
  on public.event_registrations(user_id,registered_at desc);
create index if not exists event_registrations_event_status_idx
  on public.event_registrations(event_id,status,registered_at);

alter table public.event_registrations enable row level security;
revoke all on public.event_registrations from anon, authenticated;
grant select on public.event_registrations to authenticated;
drop policy if exists "Students read own event registrations" on public.event_registrations;
create policy "Students read own event registrations"
  on public.event_registrations for select to authenticated
  using (user_id = (select auth.uid()));

create or replace function public.register_for_event(p_event_id uuid)
returns table(registration_id uuid, registration_status text, registered_at timestamptz, seats_remaining integer)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile public.profiles%rowtype;
  v_event public.events%rowtype;
  v_count integer;
  v_start timestamptz;
  v_existing public.event_registrations%rowtype;
begin
  if auth.uid() is null then raise exception 'Sign in to register' using errcode='42501'; end if;

  select * into v_profile from public.profiles where user_id=auth.uid() for share;
  if not found or v_profile.role <> 'student' or v_profile.is_active is not true
     or v_profile.college_email_verified is not true or v_profile.college_id is null then
    raise exception 'An active, college-verified student account is required' using errcode='42501';
  end if;
  if not exists (select 1 from public.colleges c where c.id=v_profile.college_id and c.is_active=true) then
    raise exception 'Your college is not active on Hapn' using errcode='42501';
  end if;

  select * into v_event from public.events where id=p_event_id for update;
  if not found or v_event.is_published is not true then
    raise exception 'This event is not available for registration' using errcode='P0002';
  end if;
  if v_event.registration_mode <> 'internal' then
    raise exception 'This event uses its organiser registration link' using errcode='22023';
  end if;
  if v_event.visibility_scope <> 'all' and v_event.college_id is distinct from v_profile.college_id then
    raise exception 'This event is only available to students from its college' using errcode='42501';
  end if;

  v_start := (v_event.date::timestamp + coalesce(v_event.time::time, time '00:00')) at time zone 'Asia/Kolkata';
  if pg_catalog.now() >= v_start then raise exception 'Registration has closed because the event has started' using errcode='22023'; end if;
  if v_event.internal_registration_deadline is not null and pg_catalog.now() >= v_event.internal_registration_deadline then
    raise exception 'The registration deadline has passed' using errcode='22023';
  end if;

  select * into v_existing from public.event_registrations
   where event_id=p_event_id and user_id=auth.uid() for update;
  if found and v_existing.status='confirmed' then
    raise exception 'You are already registered for this event' using errcode='23505';
  end if;

  select count(*)::integer into v_count from public.event_registrations
   where event_id=p_event_id and status='confirmed';
  if v_event.registration_capacity is not null and v_count >= v_event.registration_capacity then
    raise exception 'This event is full' using errcode='P0001';
  end if;

  if found then
    update public.event_registrations
       set status='confirmed',registered_at=pg_catalog.now(),cancelled_at=null,updated_at=pg_catalog.now()
     where id=v_existing.id
     returning id,status,registered_at into registration_id,registration_status,registered_at;
  else
    insert into public.event_registrations(event_id,user_id)
      values(p_event_id,auth.uid())
      returning id,status,registered_at into registration_id,registration_status,registered_at;
  end if;
  seats_remaining := case when v_event.registration_capacity is null then null
    else greatest(v_event.registration_capacity-v_count-1,0) end;
  return next;
end
$function$;

create or replace function public.cancel_event_registration(p_event_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_event public.events%rowtype;
  v_start timestamptz;
begin
  if auth.uid() is null then raise exception 'Sign in required' using errcode='42501'; end if;
  select * into v_event from public.events where id=p_event_id;
  if not found then raise exception 'Event not found' using errcode='P0002'; end if;
  v_start := (v_event.date::timestamp + coalesce(v_event.time::time, time '00:00')) at time zone 'Asia/Kolkata';
  if pg_catalog.now() >= v_start then raise exception 'Registration cannot be cancelled after the event starts' using errcode='22023'; end if;
  update public.event_registrations
     set status='cancelled',cancelled_at=pg_catalog.now(),updated_at=pg_catalog.now()
   where event_id=p_event_id and user_id=auth.uid() and status='confirmed';
  return found;
end
$function$;

create or replace function public.my_event_registrations()
returns table(
  registration_id uuid,event_id uuid,registration_status text,registered_at timestamptz,
  event_title text,event_date date,event_time time,event_venue text,event_poster_url text,event_college_id uuid
)
language sql
stable
security definer
set search_path = ''
as $function$
  select r.id,r.event_id,r.status,r.registered_at,e.title,e.date,e.time,e.venue,e.poster_url,e.college_id
  from public.event_registrations r
  join public.events e on e.id=r.event_id
  where r.user_id=(select auth.uid())
  order by r.registered_at desc
$function$;

create or replace function public.college_event_registration_roster(p_event_id uuid)
returns table(
  registration_id uuid,student_name text,student_email text,registered_at timestamptz,registration_status text
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_college uuid;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','') <> 'aal2' then
    raise exception 'A verified MFA session is required' using errcode='42501';
  end if;
  select p.college_id into v_college from public.profiles p
   where p.user_id=auth.uid() and p.role='college_admin' and p.is_active=true;
  if v_college is null then raise exception 'Active College Admin access required' using errcode='42501'; end if;
  if not exists(select 1 from public.events e where e.id=p_event_id and e.college_id=v_college) then
    raise exception 'Event not found in your college' using errcode='42501';
  end if;
  return query
  select r.id,coalesce(p.full_name,'Hapn student'),p.email,r.registered_at,r.status
  from public.event_registrations r
  join public.profiles p on p.user_id=r.user_id
  where r.event_id=p_event_id
  order by r.registered_at;
end
$function$;

revoke all on function public.register_for_event(uuid) from public,anon;
revoke all on function public.cancel_event_registration(uuid) from public,anon;
revoke all on function public.my_event_registrations() from public,anon;
revoke all on function public.college_event_registration_roster(uuid) from public,anon;
grant execute on function public.register_for_event(uuid) to authenticated;
grant execute on function public.cancel_event_registration(uuid) to authenticated;
grant execute on function public.my_event_registrations() to authenticated;
grant execute on function public.college_event_registration_roster(uuid) to authenticated;

commit;
