-- Phase 3: enforce MFA at the database boundary for privileged admin writes.
-- This complements UI redirects and Edge Function checks. It does not change
-- student/public submission paths or require MFA for ordinary campus members.

begin;

create or replace function public.require_admin_aal2_for_sensitive_writes()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor_role text;
  v_actor_active boolean;
  v_legacy_admin boolean := false;
begin
  if (select auth.uid()) is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  select p.role, p.is_active
    into v_actor_role, v_actor_active
  from public.profiles as p
  where p.user_id = (select auth.uid());

  if v_actor_active is not true or v_actor_role not in ('super_admin', 'college_admin') then
    select exists (
      select 1 from public.admins as a
      where a.user_id = (select auth.uid()) and a.role = 'admin'
    ) into v_legacy_admin;
  end if;

  if ((v_actor_active is true and v_actor_role in ('super_admin', 'college_admin'))
      or v_legacy_admin)
     and coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception 'Two-step verification is required for administrator changes'
      using errcode = '42501';
  end if;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

revoke all on function public.require_admin_aal2_for_sensitive_writes() from public, anon, authenticated;

drop trigger if exists require_admin_aal2_colleges on public.colleges;
create trigger require_admin_aal2_colleges
before insert or update or delete on public.colleges
for each row execute function public.require_admin_aal2_for_sensitive_writes();

drop trigger if exists require_admin_aal2_events on public.events;
create trigger require_admin_aal2_events
before insert or update or delete on public.events
for each row execute function public.require_admin_aal2_for_sensitive_writes();

drop trigger if exists require_admin_aal2_invitations on public.admin_invitations;
create trigger require_admin_aal2_invitations
before insert or update or delete on public.admin_invitations
for each row execute function public.require_admin_aal2_for_sensitive_writes();

drop trigger if exists require_admin_aal2_domains on public.college_email_domains;
create trigger require_admin_aal2_domains
before insert or update or delete on public.college_email_domains
for each row execute function public.require_admin_aal2_for_sensitive_writes();

drop trigger if exists require_admin_aal2_inbox on public.hapn_inbox;
create trigger require_admin_aal2_inbox
before insert or update or delete on public.hapn_inbox
for each row execute function public.require_admin_aal2_for_sensitive_writes();

drop trigger if exists require_admin_aal2_profiles on public.profiles;
create trigger require_admin_aal2_profiles
before insert or update or delete on public.profiles
for each row execute function public.require_admin_aal2_for_sensitive_writes();

-- Event poster objects are also managed by admin sessions. Non-admin student
-- submissions remain unaffected because the trigger only gates active admin roles.
drop trigger if exists require_admin_aal2_event_posters_write on storage.objects;
create trigger require_admin_aal2_event_posters_write
before insert or update on storage.objects
for each row
when (new.bucket_id = 'event-posters')
execute function public.require_admin_aal2_for_sensitive_writes();

drop trigger if exists require_admin_aal2_event_posters_delete on storage.objects;
create trigger require_admin_aal2_event_posters_delete
before delete on storage.objects
for each row
when (old.bucket_id = 'event-posters')
execute function public.require_admin_aal2_for_sensitive_writes();

commit;
