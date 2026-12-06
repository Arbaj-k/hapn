begin;

-- Keep the feature-flag table private to the database owner/service role.
-- Super Admins read the settings only through this live-AAL2 guarded RPC.
create or replace function public.list_college_feature_flags()
returns setof public.college_feature_flags
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid;
begin
  v_actor := public.require_live_super_admin_aal2();
  if not coalesce(public.is_real_campus_user(), false)
     or not coalesce(public.is_super_admin(), false) then
    raise exception 'Super Admin access required' using errcode = '42501';
  end if;

  return query
    select f.*
    from public.college_feature_flags f
    order by f.feature_key, f.college_id nulls first;
end
$function$;

revoke all on function public.list_college_feature_flags() from public, anon;
grant execute on function public.list_college_feature_flags() to authenticated;

commit;
