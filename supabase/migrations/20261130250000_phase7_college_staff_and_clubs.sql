-- Phase 7: college-scoped staff delegation and Clubs foundation.
-- Review-only migration. Do not apply to production without explicit approval.
begin;

create table if not exists public.college_staff (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  college_id uuid not null references public.colleges(id) on delete restrict,
  status text not null default 'active' check (status in ('active','suspended','revoked')),
  permissions text[] not null default '{}',
  invited_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, college_id),
  constraint college_staff_permissions_allowlist check (
    permissions <@ array['clubs_manage']::text[]
  )
);
create index if not exists college_staff_college_status_idx
  on public.college_staff (college_id, status);
create index if not exists college_staff_user_status_idx
  on public.college_staff (user_id, status);

create table if not exists public.college_staff_invitations (
  id uuid primary key default gen_random_uuid(),
  email text not null check (length(trim(email)) between 3 and 320),
  college_id uuid not null references public.colleges(id) on delete cascade,
  permissions text[] not null default '{}',
  token_hash text not null unique,
  invited_by uuid not null references auth.users(id) on delete restrict,
  status text not null default 'pending' check (status in ('pending','accepted','revoked','expired')),
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_by uuid references auth.users(id) on delete set null,
  accepted_at timestamptz,
  created_at timestamptz not null default now(),
  constraint college_staff_invite_permissions_allowlist check (
    permissions <@ array['clubs_manage']::text[]
  )
);
create unique index if not exists college_staff_one_pending_invite_email_idx
  on public.college_staff_invitations (college_id, lower(email))
  where status = 'pending';
create index if not exists college_staff_invites_expiry_idx
  on public.college_staff_invitations (expires_at)
  where status = 'pending';

create table if not exists public.clubs (
  id uuid primary key default gen_random_uuid(),
  college_id uuid not null references public.colleges(id) on delete restrict,
  name text not null check (length(trim(name)) between 2 and 100),
  slug text not null check (slug ~ '^[a-z0-9]+(?:-[a-z0-9]+)*$' and length(slug) <= 110),
  description text not null default '' check (length(description) <= 3000),
  category text not null default 'General' check (length(trim(category)) between 2 and 60),
  logo_url text check (logo_url is null or logo_url ~* '^https://'),
  status text not null default 'pending' check (status in ('pending','approved','suspended','rejected')),
  created_by uuid not null references auth.users(id) on delete restrict,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (college_id, slug)
);
create index if not exists clubs_public_discovery_idx
  on public.clubs (college_id, category, name)
  where status = 'approved';

create table if not exists public.club_memberships (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','active','left','removed')),
  club_role text not null default 'member' check (club_role in ('member','officer','lead')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (club_id, user_id)
);
create index if not exists club_memberships_user_status_idx
  on public.club_memberships (user_id, status);

create or replace function public.current_college_staff_has_permission(p_permission text)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.college_staff s
    join public.colleges c on c.id = s.college_id and c.is_active = true
    where s.user_id = (select auth.uid())
      and s.status = 'active'
      and p_permission = any(s.permissions)
  );
$$;
revoke all on function public.current_college_staff_has_permission(text) from public, anon;
grant execute on function public.current_college_staff_has_permission(text) to authenticated;



create or replace function public.current_user_is_college_admin_for_college(p_college_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $college_admin_scope$
  select exists (
    select 1 from public.profiles p
    join public.colleges c on c.id = p.college_id and c.is_active = true
    where p.user_id = (select auth.uid())
      and p.college_id = p_college_id
      and p.role = 'college_admin'
      and p.is_active = true
  );
$college_admin_scope$;
revoke all on function public.current_user_is_college_admin_for_college(uuid) from public, anon;
grant execute on function public.current_user_is_college_admin_for_college(uuid) to authenticated;

create or replace function public.current_college_staff_has_permission_for_college(
  p_college_id uuid,
  p_permission text
)
returns boolean
language sql stable security definer
set search_path = ''
as $staff_scope$
  select exists (
    select 1 from public.college_staff s
    join public.colleges c on c.id = s.college_id and c.is_active = true
    where s.user_id = (select auth.uid())
      and s.college_id = p_college_id
      and s.status = 'active'
      and p_permission = any(s.permissions)
  );
$staff_scope$;
revoke all on function public.current_college_staff_has_permission_for_college(uuid,text) from public, anon;
grant execute on function public.current_college_staff_has_permission_for_college(uuid,text) to authenticated;

create or replace function public.require_live_college_admin_aal2()
returns uuid
language plpgsql security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_session uuid;
  v_college uuid;
begin
  if v_uid is null or coalesce(auth.jwt()->>'aal','') <> 'aal2' then
    raise exception 'AAL2 session required' using errcode = '42501';
  end if;
  v_session := nullif(auth.jwt()->>'session_id','')::uuid;
  if v_session is null or not exists (
    select 1 from auth.sessions s where s.id = v_session and s.user_id = v_uid
  ) then
    raise exception 'Live session required' using errcode = '42501';
  end if;
  select p.college_id into v_college
  from public.profiles p
  join public.colleges c on c.id = p.college_id and c.is_active = true
  where p.user_id = v_uid and p.role = 'college_admin' and p.is_active = true;
  if v_college is null then
    raise exception 'Active College Admin required' using errcode = '42501';
  end if;
  return v_college;
end;
$$;
revoke all on function public.require_live_college_admin_aal2() from public, anon, authenticated;

alter table public.college_staff enable row level security;
alter table public.college_staff_invitations enable row level security;
alter table public.clubs enable row level security;
alter table public.club_memberships enable row level security;

revoke all on public.college_staff, public.college_staff_invitations,
  public.clubs, public.club_memberships from public, anon, authenticated;
grant select on public.clubs to anon, authenticated;
grant insert, update, delete on public.clubs to authenticated;
grant select, insert, update on public.club_memberships to authenticated;

drop policy if exists "Active clubs are publicly discoverable" on public.clubs;
create policy "Active clubs are publicly discoverable"
  on public.clubs for select to anon, authenticated
  using (status = 'approved');
drop policy if exists "Super admins manage all clubs" on public.clubs;
create policy "Super admins manage all clubs" on public.clubs for all to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin());
drop policy if exists "College admins manage their clubs" on public.clubs;
create policy "College admins manage their clubs"
  on public.clubs for all to authenticated
  using (public.current_user_is_college_admin_for_college(college_id))
  with check (public.current_user_is_college_admin_for_college(college_id));
drop policy if exists "Authorized college staff manage clubs" on public.clubs;
create policy "Authorized college staff manage clubs"
  on public.clubs for all to authenticated
  using (
    public.current_college_staff_has_permission_for_college(college_id, 'clubs_manage')
  )
  with check (
    public.current_college_staff_has_permission_for_college(college_id, 'clubs_manage')
  );

drop policy if exists "Users read their own club memberships" on public.club_memberships;
create policy "Users read their own club memberships"
  on public.club_memberships for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists "Super admins manage all club memberships" on public.club_memberships;
create policy "Super admins manage all club memberships" on public.club_memberships for all to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin());
drop policy if exists "Club admins read memberships" on public.club_memberships;
create policy "Club admins read memberships"
  on public.club_memberships for select to authenticated
  using (exists (
    select 1 from public.clubs c
    where c.id = club_id
      and (
        public.current_user_is_college_admin_for_college(c.college_id)
        or (public.current_college_staff_has_permission_for_college(c.college_id, 'clubs_manage'))
      )
  ));
drop policy if exists "Students request club membership" on public.club_memberships;
create policy "Students request club membership"
  on public.club_memberships for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and status = 'pending'
    and club_role = 'member'
    and exists (select 1 from public.clubs c where c.id = club_id and c.status = 'approved' and c.college_id = public.current_college_id())
  );
drop policy if exists "Club admins manage memberships" on public.club_memberships;
create policy "Club admins manage memberships"
  on public.club_memberships for update to authenticated
  using (exists (
    select 1 from public.clubs c
    where c.id = club_id and (
      public.current_user_is_college_admin_for_college(c.college_id)
      or (public.current_college_staff_has_permission_for_college(c.college_id, 'clubs_manage'))
    )
  ))
  with check (exists (
    select 1 from public.clubs c
    where c.id = club_id and (
      c.college_id = public.current_college_id()
      or (public.current_college_staff_has_permission_for_college(c.college_id, 'clubs_manage'))
    )
  ));

-- Audit lifecycle changes without recording email addresses or invitation tokens.

create or replace function public.guard_phase7_club_identity()
returns trigger language plpgsql security definer set search_path = ''
as $guard$
begin
  if tg_op = 'INSERT' then
    if new.created_by is distinct from auth.uid() then
      raise exception 'Club creator must be the authenticated user' using errcode = '42501';
    end if;
  elsif new.college_id is distinct from old.college_id
     or new.created_by is distinct from old.created_by then
    raise exception 'Club college and creator are immutable' using errcode = '42501';
  end if;
  return new;
end;
$guard$;
revoke all on function public.guard_phase7_club_identity() from public, anon, authenticated;
drop trigger if exists clubs_phase7_identity_guard on public.clubs;
create trigger clubs_phase7_identity_guard
  before insert or update on public.clubs
  for each row execute function public.guard_phase7_club_identity();

create or replace function public.audit_phase7_club_change()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  v_id text;
  v_before jsonb;
  v_after jsonb;
begin
  if tg_op <> 'INSERT' then
    v_id := old.id::text;
    v_before := jsonb_build_object('status',old.status,'college_id',old.college_id,'name',old.name);
  end if;
  if tg_op <> 'DELETE' then
    v_id := new.id::text;
    v_after := jsonb_build_object('status',new.status,'college_id',new.college_id,'name',new.name);
  end if;
  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(auth.uid(),'clubs.'||lower(tg_op),'clubs',v_id,v_before,v_after);
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;
revoke all on function public.audit_phase7_club_change() from public, anon, authenticated;
drop trigger if exists clubs_phase7_audit on public.clubs;
create trigger clubs_phase7_audit
  after insert or update or delete on public.clubs
  for each row execute function public.audit_phase7_club_change();


create or replace function public.audit_phase7_club_membership_change()
returns trigger language plpgsql security definer set search_path = ''
as $membership_audit$
declare
  v_id text;
  v_club_id uuid;
  v_before jsonb;
  v_after jsonb;
begin
  if tg_op <> 'INSERT' then
    v_id := old.id::text;
    v_club_id := old.club_id;
    v_before := jsonb_build_object('status',old.status,'club_role',old.club_role,'club_id',old.club_id);
  end if;
  if tg_op <> 'DELETE' then
    v_id := new.id::text;
    v_club_id := new.club_id;
    v_after := jsonb_build_object('status',new.status,'club_role',new.club_role,'club_id',new.club_id);
  end if;
  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(auth.uid(),'club_memberships.'||lower(tg_op),'club_memberships',v_id,v_before,v_after);
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$membership_audit$;
revoke all on function public.audit_phase7_club_membership_change() from public, anon, authenticated;
drop trigger if exists club_memberships_phase7_audit on public.club_memberships;
create trigger club_memberships_phase7_audit
  after insert or update or delete on public.club_memberships
  for each row execute function public.audit_phase7_club_membership_change();


-- Consume a staff invitation and activate its membership atomically.
-- The Edge Function supplies only a SHA-256 token digest; the database binds
-- the invitation to the authenticated, verified Supabase Auth email.
create or replace function public.accept_college_staff_invitation(p_token_hash text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $accept_staff$
declare
  v_uid uuid := auth.uid();
  v_email text;
  v_invite public.college_staff_invitations%rowtype;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select lower(trim(u.email)) into v_email
  from auth.users u
  where u.id = v_uid and u.email_confirmed_at is not null;
  if v_email is null or v_email = '' then
    raise exception 'Verified email required' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_uid and p.is_active=true
  ) then
    raise exception 'An active Hapn profile is required' using errcode = '42501';
  end if;
  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'Invalid invitation' using errcode = '22023';
  end if;

  select * into v_invite
  from public.college_staff_invitations i
  where i.token_hash = p_token_hash
  for update;

  if not found or v_invite.status <> 'pending' then
    raise exception 'Invitation is invalid or already used' using errcode = '22023';
  end if;
  if v_invite.expires_at <= now() then
    -- Raising rolls back this transaction, so expiry is represented by expires_at
    -- and normalized to status='expired' when a replacement invite is issued.
    raise exception 'Invitation has expired' using errcode = '22023';
  end if;
  if lower(trim(v_invite.email)) <> v_email then
    raise exception 'Invitation email does not match signed-in account' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.colleges c
    where c.id = v_invite.college_id and c.is_active = true
  ) then
    raise exception 'College is not active' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.user_id=v_invite.invited_by
      and p.college_id=v_invite.college_id
      and p.role='college_admin' and p.is_active=true
  ) then
    raise exception 'The inviting College Admin is no longer active' using errcode = '42501';
  end if;
  if not (v_invite.permissions <@ array['clubs_manage']::text[]) then
    raise exception 'Invitation contains unsupported permissions' using errcode = '42501';
  end if;

  insert into public.college_staff(user_id,college_id,status,permissions,invited_by)
  values(v_uid,v_invite.college_id,'active',v_invite.permissions,v_invite.invited_by)
  on conflict (user_id,college_id) do update
    set status = 'active',
        permissions = excluded.permissions,
        invited_by = excluded.invited_by,
        updated_at = now();

  update public.college_staff_invitations
    set status = 'accepted', accepted_by = v_uid, accepted_at = now()
    where id = v_invite.id and status = 'pending';

  if not found then
    raise exception 'Invitation was already consumed' using errcode = '40001';
  end if;

  insert into public.admin_audit_log(actor_user_id,action,target_table,target_id,before_data,after_data)
  values(v_uid,'college_staff.invitation.accepted','college_staff',v_uid::text,null,
    jsonb_build_object('college_id',v_invite.college_id,'permissions',v_invite.permissions));

  return jsonb_build_object('accepted',true,'college_id',v_invite.college_id);
end;
$accept_staff$;
revoke all on function public.accept_college_staff_invitation(text) from public, anon;
grant execute on function public.accept_college_staff_invitation(text) to authenticated;

commit;
