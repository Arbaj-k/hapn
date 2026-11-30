-- Phase 3 follow-up: inactive admin profiles must never inherit legacy admin privileges.
-- Legacy admins-table compatibility is permitted only when no profiles row exists.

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
  v_profile_found boolean := false;
  v_admin_actor boolean := false;
begin
  if (select auth.uid()) is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  select p.role, p.is_active
    into v_actor_role, v_actor_active
  from public.profiles as p
  where p.user_id = (select auth.uid());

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
    -- Only accounts with no profiles row may use the legacy admins table.
    select exists (
      select 1 from public.admins as a
      where a.user_id = (select auth.uid()) and a.role = 'admin'
    ) into v_admin_actor;
  end if;

  if v_admin_actor
     and coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception 'Two-step verification is required for administrator changes'
      using errcode = '42501';
  end if;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

revoke all on function public.require_admin_aal2_for_sensitive_writes() from public, anon, authenticated;

commit;
