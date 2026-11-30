-- Phase 3: revoke admin refresh sessions on deactivation and reject stale JWTs
-- on privileged database writes. Existing access tokens remain cryptographically
-- valid until expiry, so sensitive writes also require a live auth.sessions row.

begin;

create or replace function public.require_live_admin_session_for_sensitive_writes()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor_id uuid := (select auth.uid());
  v_actor_role text;
  v_actor_active boolean;
  v_profile_found boolean := false;
  v_admin_actor boolean := false;
  v_session_id uuid;
begin
  if v_actor_id is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  select p.role, p.is_active
    into v_actor_role, v_actor_active
  from public.profiles as p
  where p.user_id = v_actor_id;
  v_profile_found := found;

  if v_profile_found then
    if v_actor_role in ('super_admin', 'college_admin') then
      if v_actor_active is not true then
        raise exception 'Inactive administrator accounts cannot perform privileged writes'
          using errcode = '42501';
      end if;
      v_admin_actor := true;
    end if;
  else
    select exists (
      select 1 from public.admins as a
      where a.user_id = v_actor_id and a.role = 'admin'
    ) into v_admin_actor;
  end if;

  if v_admin_actor then
    begin
      v_session_id := nullif((select auth.jwt() ->> 'session_id'), '')::uuid;
    exception when invalid_text_representation then
      v_session_id := null;
    end;

    if v_session_id is null or not exists (
      select 1 from auth.sessions as s
      where s.id = v_session_id and s.user_id = v_actor_id
    ) then
      raise exception 'Administrator session is no longer active. Sign in again.'
        using errcode = '42501';
    end if;
  end if;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

revoke all on function public.require_live_admin_session_for_sensitive_writes() from public, anon, authenticated;

-- Run before the existing AAL2 trigger so stale sessions are rejected first.
drop trigger if exists aaa_require_live_admin_session_colleges on public.colleges;
create trigger aaa_require_live_admin_session_colleges
before insert or update or delete on public.colleges
for each row execute function public.require_live_admin_session_for_sensitive_writes();

drop trigger if exists aaa_require_live_admin_session_events on public.events;
create trigger aaa_require_live_admin_session_events
before insert or update or delete on public.events
for each row execute function public.require_live_admin_session_for_sensitive_writes();

drop trigger if exists aaa_require_live_admin_session_invitations on public.admin_invitations;
create trigger aaa_require_live_admin_session_invitations
before insert or update or delete on public.admin_invitations
for each row execute function public.require_live_admin_session_for_sensitive_writes();

drop trigger if exists aaa_require_live_admin_session_domains on public.college_email_domains;
create trigger aaa_require_live_admin_session_domains
before insert or update or delete on public.college_email_domains
for each row execute function public.require_live_admin_session_for_sensitive_writes();

drop trigger if exists aaa_require_live_admin_session_inbox on public.hapn_inbox;
create trigger aaa_require_live_admin_session_inbox
before insert or update or delete on public.hapn_inbox
for each row execute function public.require_live_admin_session_for_sensitive_writes();

drop trigger if exists aaa_require_live_admin_session_profiles on public.profiles;
create trigger aaa_require_live_admin_session_profiles
before insert or update or delete on public.profiles
for each row execute function public.require_live_admin_session_for_sensitive_writes();

drop trigger if exists aaa_require_live_admin_session_event_posters_write on storage.objects;
create trigger aaa_require_live_admin_session_event_posters_write
before insert or update on storage.objects
for each row
when (new.bucket_id = 'event-posters')
execute function public.require_live_admin_session_for_sensitive_writes();

drop trigger if exists aaa_require_live_admin_session_event_posters_delete on storage.objects;
create trigger aaa_require_live_admin_session_event_posters_delete
before delete on storage.objects
for each row
when (old.bucket_id = 'event-posters')
execute function public.require_live_admin_session_for_sensitive_writes();

create or replace function public.revoke_deactivated_college_admin_sessions()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.is_active is distinct from new.is_active
     and new.is_active is false
     and new.role = 'college_admin' then
    delete from auth.sessions as s where s.user_id = new.user_id;
  end if;
  return new;
end;
$$;

revoke all on function public.revoke_deactivated_college_admin_sessions() from public, anon, authenticated;

drop trigger if exists revoke_college_admin_sessions_on_deactivation on public.profiles;
create trigger revoke_college_admin_sessions_on_deactivation
after update of is_active on public.profiles
for each row execute function public.revoke_deactivated_college_admin_sessions();

commit;
