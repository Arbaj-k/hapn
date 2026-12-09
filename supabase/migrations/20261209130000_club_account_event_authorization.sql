-- Club-account event authorization (no club_memberships / President / Secretary model).
-- Invitation delivery is handled by a separate Edge Function using service_role.
-- Tokens are stored only as SHA-256 digests. This migration is additive and is not
-- applied to production by this change.
begin;

create table if not exists public.club_accounts (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  invited_email text not null,
  status text not null default 'active' check (status in ('active','suspended','revoked')),
  invited_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (club_id,user_id),
  constraint club_accounts_email_format check (
    invited_email = lower(trim(invited_email))
    and invited_email ~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
  )
);
create index if not exists club_accounts_user_status_idx
  on public.club_accounts(user_id,status);
create unique index if not exists club_accounts_one_active_per_club_idx
  on public.club_accounts(club_id) where status='active';
create index if not exists club_accounts_club_status_idx
  on public.club_accounts(club_id,status);

create table if not exists public.club_account_invitations (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs(id) on delete cascade,
  email text not null,
  token_hash text not null unique,
  status text not null default 'pending'
    check (status in ('pending','accepted','revoked','expired')),
  invited_by uuid not null references auth.users(id) on delete restrict,
  expires_at timestamptz not null,
  accepted_by uuid references auth.users(id) on delete set null,
  accepted_at timestamptz,
  created_at timestamptz not null default now(),
  constraint club_account_invites_email_format check (
    email = lower(trim(email))
    and email ~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
  ),
  constraint club_account_invites_token_hash_format check (token_hash ~ '^[a-f0-9]{64}$')
);
create index if not exists club_account_invites_pending_idx
  on public.club_account_invitations(club_id,lower(email),created_at desc)
  where status='pending';

alter table public.club_accounts enable row level security;
alter table public.club_account_invitations enable row level security;
revoke all on public.club_accounts,public.club_account_invitations from public,anon,authenticated;
grant select on public.club_accounts to authenticated;
grant all on public.club_accounts,public.club_account_invitations to service_role;

drop policy if exists "Club accounts read own assignments" on public.club_accounts;
create policy "Club accounts read own assignments"
  on public.club_accounts for select to authenticated
  using (user_id=(select auth.uid()) and status='active');


-- Narrow, authenticated wrapper: the underlying MFA/live-session guard is
-- intentionally not directly executable by browser clients.
create or replace function public.club_invitation_college_id()
returns uuid
language sql stable security definer set search_path=''
as $fn$
  select public.require_live_college_admin_aal2();
$fn$;
revoke all on function public.club_invitation_college_id() from public,anon;
grant execute on function public.club_invitation_college_id() to authenticated;

create or replace function public.is_live_club_account_for_club(p_club_id uuid)
returns boolean
language sql stable security definer set search_path=''
as $fn$
  select auth.uid() is not null
    and exists (
      select 1 from auth.sessions s
      where s.id=nullif(auth.jwt()->>'session_id','')::uuid
        and s.user_id=auth.uid()
    )
    and exists (
      select 1
      from public.club_accounts ca
      join public.clubs c on c.id=ca.club_id and c.status='approved'
      join public.colleges co on co.id=c.college_id and co.is_active=true
      where ca.user_id=auth.uid()
        and ca.club_id=p_club_id
        and ca.status='active'
    );
$fn$;
revoke all on function public.is_live_club_account_for_club(uuid) from public,anon;
grant execute on function public.is_live_club_account_for_club(uuid) to authenticated;

-- A false-returning AAL2 guard avoids throwing for non-admin club accounts when
-- PostgreSQL evaluates the College Admin clubs policy alongside public-read policy.
create or replace function public.is_live_college_admin_for_club_scope(p_college_id uuid)
returns boolean
language sql stable security definer set search_path=''
as $fn$
  select auth.uid() is not null
    and coalesce(auth.jwt()->>'aal','')='aal2'
    and exists (
      select 1 from auth.sessions s
      where s.id=nullif(auth.jwt()->>'session_id','')::uuid
        and s.user_id=auth.uid()
    )
    and exists (
      select 1 from public.profiles p
      join public.colleges co on co.id=p.college_id and co.is_active=true
      where p.user_id=auth.uid() and p.college_id=p_college_id
        and p.role='college_admin' and p.is_active=true
    );
$fn$;
revoke all on function public.is_live_college_admin_for_club_scope(uuid) from public,anon;
grant execute on function public.is_live_college_admin_for_club_scope(uuid) to authenticated;

drop policy if exists "College admins manage their clubs" on public.clubs;
create policy "College admins manage their clubs" on public.clubs
for all to authenticated
using (public.is_live_college_admin_for_club_scope(college_id))
with check (public.is_live_college_admin_for_club_scope(college_id));

create or replace function public.my_club_accounts()
returns table(club_id uuid,club_name text,college_id uuid)
language sql stable security definer set search_path=''
as $fn$
  select c.id,c.name,c.college_id
  from public.club_accounts ca
  join public.clubs c on c.id=ca.club_id and c.status='approved'
  join public.colleges co on co.id=c.college_id and co.is_active=true
  where ca.user_id=auth.uid() and ca.status='active'
    and exists (
      select 1 from auth.sessions s
      where s.id=nullif(auth.jwt()->>'session_id','')::uuid
        and s.user_id=auth.uid()
    )
  order by c.name;
$fn$;
revoke all on function public.my_club_accounts() from public,anon;
grant execute on function public.my_club_accounts() to authenticated;

-- Called after the invited person has authenticated and confirmed the exact email.
-- One Auth user may manage more than one club only when separately invited to each.
create or replace function public.accept_club_account_invitation(p_token_hash text)
returns jsonb
language plpgsql security definer set search_path=''
as $accept$
declare
  v_uid uuid:=auth.uid();
  v_email text;
  v_invite public.club_account_invitations%rowtype;
  v_college uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode='42501';
  end if;
  select lower(trim(u.email)) into v_email
  from auth.users u
  where u.id=v_uid and u.email_confirmed_at is not null;
  if v_email is null then
    raise exception 'Verified email required' using errcode='42501';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'Invalid invitation' using errcode='22023';
  end if;

  select * into v_invite
  from public.club_account_invitations i
  where i.token_hash=p_token_hash
  for update;
  if not found or v_invite.status<>'pending' then
    raise exception 'Invitation is invalid or already used' using errcode='22023';
  end if;
  if v_invite.expires_at<=now() then
    raise exception 'Invitation has expired' using errcode='22023';
  end if;
  if lower(trim(v_invite.email))<>v_email then
    raise exception 'Invitation email does not match signed-in account' using errcode='42501';
  end if;
  select c.college_id into v_college
  from public.clubs c join public.colleges co on co.id=c.college_id and co.is_active=true
  where c.id=v_invite.club_id and c.status='approved';
  if v_college is null then
    raise exception 'Club or college is not active' using errcode='42501';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_invite.invited_by
      and p.role='college_admin'
      and p.college_id=v_college
      and p.is_active=true
  ) then
    raise exception 'Inviting College Admin is no longer active' using errcode='42501';
  end if;

  update public.club_accounts
    set status='revoked',updated_at=now()
    where club_id=v_invite.club_id and status='active' and user_id<>v_uid;

  insert into public.club_accounts(club_id,user_id,invited_email,status,invited_by)
  values(v_invite.club_id,v_uid,v_email,'active',v_invite.invited_by)
  on conflict(club_id,user_id) do update
    set invited_email=excluded.invited_email,status='active',
        invited_by=excluded.invited_by,updated_at=now();

  update public.club_account_invitations
    set status='accepted',accepted_by=v_uid,accepted_at=now()
    where id=v_invite.id and status='pending';
  if not found then
    raise exception 'Invitation was already consumed' using errcode='40001';
  end if;

  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(v_uid,'club_account.invitation.accepted','club_accounts',v_invite.club_id::text,null,
    jsonb_build_object('club_id',v_invite.club_id,'college_id',v_college));
  return jsonb_build_object('accepted',true,'club_id',v_invite.club_id,'college_id',v_college);
end;
$accept$;
revoke all on function public.accept_club_account_invitation(text) from public,anon;
grant execute on function public.accept_club_account_invitation(text) to authenticated;

-- Replace the old student-membership event policies. Club accounts can submit and
-- edit only their assigned club's events; every club write stays unpublished/pending.
drop policy if exists "Club leads read own club events" on public.events;
drop policy if exists "Club leads create own club events" on public.events;
drop policy if exists "Club leads update own club events" on public.events;
drop policy if exists "Club accounts read own events" on public.events;
create policy "Club accounts read own events" on public.events
for select to authenticated
using (club_id is not null and public.is_live_club_account_for_club(club_id));

drop policy if exists "Club accounts submit events for approval" on public.events;
create policy "Club accounts submit events for approval" on public.events
for insert to authenticated
with check (
  club_id is not null
  and is_published=false
  and club_review_status='pending'
  and club_review_note is null
  and visibility_scope='college'
  and is_featured=false
  and is_pinned=false
  and exists (
    select 1 from public.clubs c
    where c.id=events.club_id
      and c.college_id=events.college_id
      and c.status='approved'
      and public.is_live_club_account_for_club(c.id)
  )
);

drop policy if exists "Club accounts edit own events pending review" on public.events;
create policy "Club accounts edit own events pending review" on public.events
for update to authenticated
using (
  club_id is not null
  and public.is_live_club_account_for_club(club_id)
)
with check (
  club_id is not null
  and is_published=false
  and club_review_status='pending'
  and club_review_note is null
  and visibility_scope='college'
  and is_featured=false
  and is_pinned=false
  and exists (
    select 1 from public.clubs c
    where c.id=events.club_id
      and c.college_id=events.college_id
      and c.status='approved'
      and public.is_live_club_account_for_club(c.id)
  )
);

-- Old membership-based Storage policies must no longer authorize uploads.
-- Storage policies run as the authenticated browser role. Resolve the club's
-- college folder through a SECURITY DEFINER helper so club accounts do not
-- depend on College Admin/student visibility policies on public.clubs.
create or replace function public.is_live_club_account_for_poster(
  p_club_id uuid,
  p_college_folder text
)
returns boolean
language sql stable security definer set search_path=''
as $fn$
  select public.is_live_club_account_for_club(p_club_id)
    and exists (
      select 1 from public.clubs c
      join public.colleges co on co.id=c.college_id and co.is_active=true
      where c.id=p_club_id and c.status='approved'
        and c.college_id::text=p_college_folder
    );
$fn$;
revoke all on function public.is_live_club_account_for_poster(uuid,text) from public,anon;
grant execute on function public.is_live_club_account_for_poster(uuid,text) to authenticated;

drop policy if exists "Club leads upload own event posters" on storage.objects;
drop policy if exists "Club leads update own event posters" on storage.objects;
drop policy if exists "Club leads delete own event posters" on storage.objects;
drop policy if exists "Club accounts upload own event posters" on storage.objects;
create policy "Club accounts upload own event posters" on storage.objects
for insert to authenticated
with check (
  bucket_id='event-posters'
  and public.is_live_club_account_for_poster(
    nullif((storage.foldername(name))[2],'')::uuid,
    (storage.foldername(name))[1]
  )
);
drop policy if exists "Club accounts update own event posters" on storage.objects;
create policy "Club accounts update own event posters" on storage.objects
for update to authenticated
using (
  bucket_id='event-posters'
  and public.is_live_club_account_for_poster(
    nullif((storage.foldername(name))[2],'')::uuid,
    (storage.foldername(name))[1]
  )
)
with check (
  bucket_id='event-posters'
  and public.is_live_club_account_for_poster(
    nullif((storage.foldername(name))[2],'')::uuid,
    (storage.foldername(name))[1]
  )
);
drop policy if exists "Club accounts delete own event posters" on storage.objects;
create policy "Club accounts delete own event posters" on storage.objects
for delete to authenticated
using (
  bucket_id='event-posters'
  and public.is_live_club_account_for_poster(
    nullif((storage.foldername(name))[2],'')::uuid,
    (storage.foldername(name))[1]
  )
);


-- This product deliberately has no student club-membership workflow. Preserve
-- historical rows for audit/compatibility, but remove browser access and all
-- membership-based event authorization surfaces.
drop policy if exists "Users read their own club memberships" on public.club_memberships;
drop policy if exists "Super admins manage all club memberships" on public.club_memberships;
drop policy if exists "Club admins read memberships" on public.club_memberships;
drop policy if exists "Students request club membership" on public.club_memberships;
drop policy if exists "Verified students request club membership" on public.club_memberships;
drop policy if exists "Club admins manage memberships" on public.club_memberships;
revoke all on public.club_memberships from public,anon,authenticated;

-- Legacy admin routing must not treat student lead-membership rows as admin
-- credentials. Club accounts use /club/ and my_club_accounts() instead.
create or replace function public.is_my_club_event_admin()
returns boolean language sql stable security definer set search_path=''
as $fn$
  select false;
$fn$;
revoke all on function public.is_my_club_event_admin() from public,anon;
grant execute on function public.is_my_club_event_admin() to authenticated;

create or replace function public.my_managed_clubs()
returns table(club_id uuid,club_name text,college_id uuid,direct_publish boolean)
language sql stable security definer set search_path=''
as $fn$
  select null::uuid,null::text,null::uuid,false where false;
$fn$;
revoke all on function public.my_managed_clubs() from public,anon;
grant execute on function public.my_managed_clubs() to authenticated;

-- Registration rosters contain student information and remain College Admin-only.
create or replace function public.college_event_registration_roster(p_event_id uuid)
returns table(
  registration_id uuid,student_name text,department text,registered_at timestamptz,
  registration_status text,cancelled_at timestamptz
)
language plpgsql stable security definer set search_path=''
as $roster$
declare
  v_college uuid;
begin
  v_college:=public.require_live_college_admin_aal2();
  if not exists(select 1 from public.events e where e.id=p_event_id and e.college_id=v_college) then
    raise exception 'Event not found in your college' using errcode='42501';
  end if;
  return query
    select r.id,coalesce(nullif(p.full_name,''),'Hapn student'),p.department,
      r.registered_at,r.status,r.cancelled_at
    from public.event_registrations r
    join public.profiles p on p.user_id=r.user_id
    where r.event_id=p_event_id
    order by r.registered_at desc;
end;
$roster$;
revoke all on function public.college_event_registration_roster(uuid) from public,anon;
grant execute on function public.college_event_registration_roster(uuid) to authenticated;

drop policy if exists "Club leads delete own club events" on public.events;

-- Disable the superseded lead-membership and direct-publish RPC surface.
revoke all on function public.is_live_club_lead_for_club(uuid) from public,anon,authenticated;
revoke all on function public.is_live_club_lead_for_college_folder(text) from public,anon,authenticated;
revoke all on function public.set_club_event_publish_policy(uuid,boolean) from public,anon,authenticated;
revoke all on function public.list_college_club_event_policies() from public,anon,authenticated;
revoke all on function public.my_managed_clubs() from public,anon,authenticated;

commit;
