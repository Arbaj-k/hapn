begin;
create or replace function public.current_feature_college_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(
    (select p.college_id
       from public.profiles p
      where p.user_id = (select auth.uid())
        and p.is_active = true
      limit 1),
    (select m.college_id
       from public.campus_members m
      where m.user_id = (select auth.uid())
      limit 1)
  );
$function$;
revoke all on function public.current_feature_college_id() from public, anon;
grant execute on function public.current_feature_college_id() to authenticated;
commit;