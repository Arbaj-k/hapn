-- Phase 9: short-lived QR attendance, scoped admin controls and aggregate metrics.
begin;

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.event_attendance_sessions (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete restrict,
  college_id uuid not null references public.colleges(id) on delete restrict,
  status text not null default 'open' check (status in ('open','closed')),
  opened_by uuid references auth.users(id) on delete set null,
  opened_at timestamptz not null default pg_catalog.now(),
  closed_at timestamptz,
  created_at timestamptz not null default pg_catalog.now(),
  constraint event_attendance_session_closed_at check (
    (status='open' and closed_at is null) or (status='closed' and closed_at is not null)
  )
);
create unique index if not exists event_attendance_one_open_session_per_event
  on public.event_attendance_sessions(event_id) where status='open';
create index if not exists event_attendance_sessions_college_recent_idx
  on public.event_attendance_sessions(college_id,opened_at desc);

create table if not exists public.event_attendance_challenges (
  token_digest bytea primary key,
  session_id uuid not null references public.event_attendance_sessions(id) on delete cascade,
  expires_at timestamptz not null,
  created_at timestamptz not null default pg_catalog.now()
);
create index if not exists event_attendance_challenges_session_expiry_idx
  on public.event_attendance_challenges(session_id,expires_at);

create table if not exists public.event_attendance (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.event_attendance_sessions(id) on delete restrict,
  event_id uuid not null references public.events(id) on delete restrict,
  registration_id uuid references public.event_registrations(id) on delete set null,
  user_id uuid references auth.users(id) on delete set null,
  checked_in_at timestamptz not null default pg_catalog.now(),
  created_at timestamptz not null default pg_catalog.now(),
  unique(registration_id),
  unique(event_id,user_id)
);
create index if not exists event_attendance_event_checked_idx
  on public.event_attendance(event_id,checked_in_at desc);
create index if not exists event_attendance_user_recent_idx
  on public.event_attendance(user_id,checked_in_at desc);

alter table public.event_attendance_sessions enable row level security;
alter table public.event_attendance_challenges enable row level security;
alter table public.event_attendance enable row level security;
revoke all on public.event_attendance_sessions,public.event_attendance_challenges,public.event_attendance
  from public,anon,authenticated,service_role;
grant select on public.event_attendance to authenticated;
drop policy if exists "Students read own event attendance" on public.event_attendance;
create policy "Students read own event attendance"
  on public.event_attendance for select to authenticated
  using (user_id=(select auth.uid()));

create or replace function public.phase9_is_live_college_admin(p_event_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select exists (
    select 1
    from public.profiles p
    join public.colleges c on c.id=p.college_id and c.is_active is true
    join public.events e on e.id=p_event_id and e.college_id=p.college_id
    join auth.sessions s on s.user_id=p.user_id
      and s.id::text=(select auth.jwt())->>'session_id'
    where p.user_id=(select auth.uid())
      and p.role='college_admin' and p.is_active is true
      and coalesce((select auth.jwt())->>'aal','')='aal2'
  );
$function$;

create or replace function public.open_event_attendance(p_event_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $function$
declare v_college uuid; v_session uuid; v_event record; v_start timestamptz; v_end timestamptz;
begin
  if not public.phase9_is_live_college_admin(p_event_id) then
    raise exception 'Live AAL2 College Admin access for this event is required' using errcode='42501';
  end if;
  select e.college_id,e."date",e."time",e.end_date,e.end_time into v_event from public.events e
    where e.id=p_event_id and e.is_published is true and e.registration_mode='internal';
  if not found or v_event.college_id is null or v_event."date" is null then
    raise exception 'Published Hapn-registration event with a start date not found' using errcode='P0002';
  end if;
  v_college:=v_event.college_id;
  v_start:=(v_event."date"::timestamp+coalesce(v_event."time",time '00:00')) at time zone 'Asia/Kolkata';
  v_end:=(coalesce(v_event.end_date,v_event."date")::timestamp+
    coalesce(v_event.end_time,time '23:59')) at time zone 'Asia/Kolkata';
  if pg_catalog.now()<v_start-interval '2 hours' or pg_catalog.now()>v_end+interval '12 hours' then
    raise exception 'Attendance can only open within the event check-in window' using errcode='22023';
  end if;

  insert into public.event_attendance_sessions(event_id,college_id,opened_by)
    values(p_event_id,v_college,(select auth.uid()))
    on conflict (event_id) where status='open' do nothing
    returning id into v_session;
  if v_session is null then
    select s.id into v_session from public.event_attendance_sessions s
      where s.event_id=p_event_id and s.status='open' for update;
  end if;
  return v_session;
end
$function$;

create or replace function public.close_event_attendance(p_event_id uuid)
returns boolean language plpgsql security definer set search_path=''
as $function$
declare v_rows integer;
begin
  if not public.phase9_is_live_college_admin(p_event_id) then
    raise exception 'Live AAL2 College Admin access for this event is required' using errcode='42501';
  end if;
  update public.event_attendance_sessions s set status='closed',closed_at=pg_catalog.now()
    where s.event_id=p_event_id and s.college_id=(
      select p.college_id from public.profiles p where p.user_id=(select auth.uid())
    ) and s.status='open';
  get diagnostics v_rows=row_count;
  if v_rows=0 then raise exception 'No open attendance session found' using errcode='P0002'; end if;
  return true;
end
$function$;

create or replace function public.college_event_attendance_session_status(p_event_id uuid)
returns table(session_id uuid,opened_at timestamptz)
language plpgsql stable security definer set search_path=''
as $function$
begin
  if not public.phase9_is_live_college_admin(p_event_id) then
    raise exception 'Live AAL2 College Admin access for this event is required' using errcode='42501';
  end if;
  return query
    select s.id,s.opened_at from public.event_attendance_sessions s
    where s.event_id=p_event_id and s.status='open'
      and s.college_id=(select p.college_id from public.profiles p where p.user_id=(select auth.uid()))
    limit 1;
end
$function$;

create or replace function public.issue_event_attendance_qr(p_event_id uuid)
returns table(qr_token text,expires_at timestamptz)
language plpgsql security definer set search_path=''
as $function$
declare v_session uuid; v_token text; v_expiry timestamptz;
begin
  if not public.phase9_is_live_college_admin(p_event_id) then
    raise exception 'Live AAL2 College Admin access for this event is required' using errcode='42501';
  end if;
  select s.id into v_session from public.event_attendance_sessions s
    where s.event_id=p_event_id and s.status='open'
      and s.college_id=(select p.college_id from public.profiles p where p.user_id=(select auth.uid()))
    for update;
  if v_session is null then raise exception 'Open attendance session not found' using errcode='P0002'; end if;

  delete from public.event_attendance_challenges c
    where c.session_id=v_session and c.expires_at<pg_catalog.now()-interval '2 minutes';
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_expiry:=pg_catalog.now()+interval '45 seconds';
  insert into public.event_attendance_challenges(token_digest,session_id,expires_at)
    values(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),v_session,v_expiry);
  return query select v_token,v_expiry;
end
$function$;

create or replace function public.check_in_event_with_qr(p_qr_token text)
returns table(attendance_id uuid,event_title text,checked_in_at timestamptz)
language plpgsql security definer set search_path=''
as $function$
declare
  v_user uuid:=(select auth.uid());
  v_challenge record;
  v_profile record;
  v_registration uuid;
  v_attendance uuid;
  v_start timestamptz;
  v_end timestamptz;
begin
  if v_user is null or coalesce((select auth.jwt())->>'is_anonymous','false')::boolean then
    raise exception 'Sign in with your Hapn student account to check in' using errcode='42501';
  end if;
  if p_qr_token is null or p_qr_token !~ '^[0-9a-f]{64}$' then
    raise exception 'Invalid QR code. Scan the current Hapn code again.' using errcode='22023';
  end if;
  select c.session_id,c.expires_at,s.event_id,s.college_id,s.status as session_status,
         e.college_id as event_college_id,e.title,e."date",e."time",e.end_date,e.end_time,e.visibility_scope,e.is_published,e.registration_mode
    into v_challenge
    from public.event_attendance_challenges c
    join public.event_attendance_sessions s on s.id=c.session_id
    join public.events e on e.id=s.event_id
    where c.token_digest=extensions.digest(convert_to(p_qr_token,'UTF8'),'sha256')
      and c.expires_at>pg_catalog.now()
    for share of s,e;
  if not found or v_challenge.session_status<>'open' or v_challenge.is_published is not true
     or v_challenge.registration_mode<>'internal' then
    raise exception 'This QR code has expired or attendance is closed. Scan the latest code.' using errcode='22023';
  end if;

  select p.role,p.is_active,p.college_id,p.college_email_verified
    into v_profile from public.profiles p where p.user_id=v_user for share;
  if not found or v_profile.role<>'student' or v_profile.is_active is not true
     or v_profile.college_email_verified is not true or v_profile.college_id is null then
    raise exception 'An active, college-verified student account is required' using errcode='42501';
  end if;
  if not exists(select 1 from public.colleges c where c.id=v_profile.college_id and c.is_active is true) then
    raise exception 'Your college is not active on Hapn' using errcode='42501';
  end if;
  if v_challenge.event_college_id is distinct from v_challenge.college_id then
    raise exception 'Event ownership changed. Ask the organiser to reopen attendance.' using errcode='42501';
  end if;
  if not exists(select 1 from public.colleges c where c.id=v_challenge.event_college_id and c.is_active is true) then
    raise exception 'The event college is not active on Hapn' using errcode='42501';
  end if;
  if v_challenge.visibility_scope<>'all' and v_profile.college_id is distinct from v_challenge.college_id then
    raise exception 'This event is only available to students from its college' using errcode='42501';
  end if;
  if v_challenge."date" is null then raise exception 'Event date is unavailable' using errcode='22023'; end if;
  v_start:=(v_challenge."date"::timestamp+coalesce(v_challenge."time",time '00:00')) at time zone 'Asia/Kolkata';
  v_end:=(coalesce(v_challenge.end_date,v_challenge."date")::timestamp+
    coalesce(v_challenge.end_time,time '23:59')) at time zone 'Asia/Kolkata';
  if pg_catalog.now()<v_start-interval '2 hours' or pg_catalog.now()>v_end+interval '12 hours' then
    raise exception 'Attendance is outside the event check-in window' using errcode='22023';
  end if;

  select r.id into v_registration from public.event_registrations r
    where r.event_id=v_challenge.event_id and r.user_id=v_user and r.status='registered'
    for update;
  if v_registration is null then
    raise exception 'An active Hapn registration is required before check-in' using errcode='42501';
  end if;

  insert into public.event_attendance(session_id,event_id,registration_id,user_id)
    values(v_challenge.session_id,v_challenge.event_id,v_registration,v_user)
    on conflict (registration_id) do nothing
    returning id into v_attendance;
  if v_attendance is null then raise exception 'You are already checked in for this event' using errcode='23505'; end if;

  return query select v_attendance,v_challenge.title,pg_catalog.now();
end
$function$;

create or replace function public.my_event_attendance()
returns table(event_id uuid,event_title text,checked_in_at timestamptz)
language sql stable security definer set search_path=''
as $function$
  select a.event_id,e.title,a.checked_in_at
  from public.event_attendance a join public.events e on e.id=a.event_id
  where a.user_id=(select auth.uid())
  order by a.checked_in_at desc
$function$;

create or replace function public.college_event_attendance_roster(p_event_id uuid)
returns table(student_name text,department text,registered_at timestamptz,checked_in_at timestamptz)
language plpgsql stable security definer set search_path=''
as $function$
begin
  if not public.phase9_is_live_college_admin(p_event_id) then
    raise exception 'Live AAL2 College Admin access for this event is required' using errcode='42501';
  end if;
  return query
    select coalesce(nullif(p.full_name,''),'Hapn student'),p.department,r.registered_at,a.checked_in_at
    from public.event_registrations r
    join public.profiles p on p.user_id=r.user_id
    left join public.event_attendance a on a.registration_id=r.id
    where r.event_id=p_event_id and r.status='registered'
    order by a.checked_in_at desc nulls last,r.registered_at desc;
end
$function$;

create or replace function public.college_event_attendance_summary(p_event_id uuid)
returns table(registered_count bigint,checked_in_count bigint,pending_count bigint,attendance_rate numeric)
language plpgsql stable security definer set search_path=''
as $function$
begin
  if not public.phase9_is_live_college_admin(p_event_id) then
    raise exception 'Live AAL2 College Admin access for this event is required' using errcode='42501';
  end if;
  return query
    select count(r.id),count(a.id),count(r.id)-count(a.id),
      case when count(r.id)=0 then 0::numeric else round(count(a.id)::numeric*100/count(r.id)::numeric,1) end
    from public.event_registrations r
    left join public.event_attendance a on a.registration_id=r.id
    where r.event_id=p_event_id and r.status='registered';
end
$function$;

create or replace function public.super_admin_attendance_analytics()
returns table(registered_count bigint,checked_in_count bigint,pending_count bigint,attendance_rate numeric,events_with_attendance bigint)
language plpgsql stable security definer set search_path=''
as $function$
declare v_user uuid:=(select auth.uid()); v_session uuid;
begin
  if v_user is null or coalesce((select auth.jwt())->>'aal','')<>'aal2' then
    raise exception 'AAL2 Super Admin session required' using errcode='42501';
  end if;
  begin v_session:=nullif((select auth.jwt())->>'session_id','')::uuid;
  exception when invalid_text_representation then v_session:=null; end;
  if v_session is null or not exists(select 1 from auth.sessions s where s.id=v_session and s.user_id=v_user)
     or not exists(select 1 from public.profiles p where p.user_id=v_user and p.role='super_admin' and p.is_active is true) then
    raise exception 'Live Super Admin access required' using errcode='42501';
  end if;
  return query
    select count(r.id),count(a.id),count(r.id)-count(a.id),
      case when count(r.id)=0 then 0::numeric else round(count(a.id)::numeric*100/count(r.id)::numeric,1) end,
      count(distinct a.event_id)
    from public.event_registrations r
    join public.events e on e.id=r.event_id and e.registration_mode='internal'
    left join public.event_attendance a on a.registration_id=r.id
    where r.status='registered';
end
$function$;

create or replace function public.super_admin_attendance_by_college()
returns table(
  college_id uuid,college_name text,events_with_registrations bigint,
  registered_count bigint,checked_in_count bigint,pending_count bigint,attendance_rate numeric
)
language plpgsql stable security definer set search_path=''
as $function$
declare v_user uuid:=(select auth.uid()); v_session uuid;
begin
  if v_user is null or coalesce((select auth.jwt())->>'aal','')<>'aal2' then
    raise exception 'AAL2 Super Admin session required' using errcode='42501';
  end if;
  begin v_session:=nullif((select auth.jwt())->>'session_id','')::uuid;
  exception when invalid_text_representation then v_session:=null; end;
  if v_session is null or not exists(select 1 from auth.sessions s where s.id=v_session and s.user_id=v_user)
     or not exists(select 1 from public.profiles p where p.user_id=v_user and p.role='super_admin' and p.is_active is true) then
    raise exception 'Live Super Admin access required' using errcode='42501';
  end if;
  return query
    select e.college_id,coalesce(c.name,'Unassigned'),count(distinct r.event_id),
      count(r.id),count(a.id),count(r.id)-count(a.id),
      case when count(r.id)=0 then 0::numeric else round(count(a.id)::numeric*100/count(r.id)::numeric,1) end
    from public.event_registrations r
    join public.events e on e.id=r.event_id and e.registration_mode='internal'
    left join public.colleges c on c.id=e.college_id
    left join public.event_attendance a on a.registration_id=r.id
    where r.status='registered'
    group by e.college_id,c.name
    order by count(r.id) desc,coalesce(c.name,'Unassigned');
end
$function$;

create or replace function public.phase9_close_attendance_on_event_change()
returns trigger language plpgsql security definer set search_path=''
as $function$
begin
  if new.is_published is not true or new.registration_mode<>'internal'
     or new.college_id is distinct from old.college_id then
    update public.event_attendance_sessions s
      set status='closed',closed_at=pg_catalog.now()
      where s.event_id=old.id and s.status='open';
  end if;
  return new;
end
$function$;
drop trigger if exists events_close_attendance_when_unavailable on public.events;
create trigger events_close_attendance_when_unavailable
  before update of is_published,registration_mode,college_id on public.events
  for each row execute function public.phase9_close_attendance_on_event_change();

create or replace function public.phase9_prevent_cancel_after_checkin()
returns trigger language plpgsql security definer set search_path=''
as $function$
begin
  if old.status='registered' and new.status='cancelled' and exists(
    select 1 from public.event_attendance a where a.registration_id=old.id
  ) then
    raise exception 'A checked-in registration cannot be cancelled' using errcode='23514';
  end if;
  return new;
end
$function$;
drop trigger if exists event_registration_prevent_cancel_after_checkin on public.event_registrations;
create trigger event_registration_prevent_cancel_after_checkin
  before update of status on public.event_registrations
  for each row execute function public.phase9_prevent_cancel_after_checkin();

revoke all on function public.phase9_is_live_college_admin(uuid) from public,anon,authenticated;
revoke all on function public.phase9_prevent_cancel_after_checkin() from public,anon,authenticated;
revoke all on function public.phase9_close_attendance_on_event_change() from public,anon,authenticated;
revoke all on function public.open_event_attendance(uuid) from public,anon;
revoke all on function public.close_event_attendance(uuid) from public,anon;
revoke all on function public.college_event_attendance_session_status(uuid) from public,anon;
revoke all on function public.issue_event_attendance_qr(uuid) from public,anon;
revoke all on function public.check_in_event_with_qr(text) from public,anon;
revoke all on function public.my_event_attendance() from public,anon;
revoke all on function public.college_event_attendance_roster(uuid) from public,anon;
revoke all on function public.college_event_attendance_summary(uuid) from public,anon;
revoke all on function public.super_admin_attendance_analytics() from public,anon;
revoke all on function public.super_admin_attendance_by_college() from public,anon;
grant execute on function public.open_event_attendance(uuid) to authenticated;
grant execute on function public.close_event_attendance(uuid) to authenticated;
grant execute on function public.college_event_attendance_session_status(uuid) to authenticated;
grant execute on function public.issue_event_attendance_qr(uuid) to authenticated;
grant execute on function public.check_in_event_with_qr(text) to authenticated;
grant execute on function public.my_event_attendance() to authenticated;
grant execute on function public.college_event_attendance_roster(uuid) to authenticated;
grant execute on function public.college_event_attendance_summary(uuid) to authenticated;
grant execute on function public.super_admin_attendance_analytics() to authenticated;
grant execute on function public.super_admin_attendance_by_college() to authenticated;

commit;
