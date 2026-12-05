begin;

drop policy if exists "College admins manage club memberships" on public.club_memberships;
create policy "College admins manage club memberships"
on public.club_memberships
for update
to authenticated
using (
  exists (
    select 1
    from public.clubs c
    where c.id = club_memberships.club_id
      and c.college_id = public.require_live_college_admin_aal2()
  )
)
with check (
  exists (
    select 1
    from public.clubs c
    where c.id = club_memberships.club_id
      and c.college_id = public.require_live_college_admin_aal2()
  )
);

create or replace function public.audit_club_membership_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.admin_audit_log (
    actor_user_id, action, target_table, target_id, before_data, after_data
  ) values (
    auth.uid(),
    'club_membership_updated',
    'club_memberships',
    new.id::text,
    jsonb_build_object('club_id', old.club_id, 'user_id', old.user_id, 'status', old.status, 'club_role', old.club_role),
    jsonb_build_object('club_id', new.club_id, 'user_id', new.user_id, 'status', new.status, 'club_role', new.club_role)
  );
  return new;
end;
$$;

drop trigger if exists audit_club_membership_update on public.club_memberships;
create trigger audit_club_membership_update
after update on public.club_memberships
for each row
when (
  old.status is distinct from new.status
  or old.club_role is distinct from new.club_role
)
execute function public.audit_club_membership_update();

commit;
