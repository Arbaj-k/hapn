create or replace function public.super_admin_student_growth_analytics(
  p_period text default 'daily',
  p_days integer default 30
)
returns table (bucket_start date, college_id uuid, college_name text, new_students bigint)
language plpgsql stable security definer set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_session_id uuid;
  v_today date := (pg_catalog.now() at time zone 'Asia/Kolkata')::date;
  v_start date;
  v_step interval;
  v_trunc text;
begin
  if v_user_id is null
     or coalesce(auth.jwt()->>'aal','') <> 'aal2'
     or not exists (select 1 from public.profiles p where p.user_id=v_user_id and p.role='super_admin' and p.is_active is true) then
    raise exception 'Active Super Admin AAL2 session required' using errcode='42501';
  end if;
  begin
    v_session_id := nullif(auth.jwt()->>'session_id','')::uuid;
  exception when invalid_text_representation then v_session_id := null;
  end;
  if v_session_id is null or not exists (select 1 from auth.sessions s where s.id=v_session_id and s.user_id=v_user_id) then
    raise exception 'Live Auth session required' using errcode='42501';
  end if;
  if p_period not in ('daily','weekly','monthly') then raise exception 'Period must be daily, weekly or monthly' using errcode='22023'; end if;
  if p_days not in (30,90,365) then raise exception 'Range must be 30, 90 or 365 days' using errcode='22023'; end if;
  v_start := v_today - (p_days - 1);
  v_trunc := case p_period when 'daily' then 'day' when 'weekly' then 'week' else 'month' end;
  v_step := case p_period when 'daily' then interval '1 day' when 'weekly' then interval '1 week' else interval '1 month' end;
  return query
  with bounds as (
    select pg_catalog.date_trunc(v_trunc,v_start::timestamp)::date first_bucket,
           pg_catalog.date_trunc(v_trunc,v_today::timestamp)::date last_bucket
  ), buckets as (
    select gs::date bucket_start from bounds b
    cross join lateral pg_catalog.generate_series(b.first_bucket::timestamp,b.last_bucket::timestamp,v_step) gs
  ), college_list as (
    select c.id,c.name from public.colleges c
  ), counts as (
    select case p_period
      when 'daily' then (p.created_at at time zone 'Asia/Kolkata')::date
      when 'weekly' then pg_catalog.date_trunc('week',p.created_at at time zone 'Asia/Kolkata')::date
      else pg_catalog.date_trunc('month',p.created_at at time zone 'Asia/Kolkata')::date
    end bucket_start,p.college_id,count(*)::bigint new_students
    from public.profiles p
    where p.role='student' and (p.created_at at time zone 'Asia/Kolkata')::date between v_start and v_today
    group by 1,2
  )
  select b.bucket_start,c.id,c.name,coalesce(x.new_students,0)::bigint
  from buckets b cross join college_list c
  left join counts x on x.bucket_start=b.bucket_start and x.college_id=c.id
  order by b.bucket_start,c.name;
end
$function$;
revoke all on function public.super_admin_student_growth_analytics(text,integer) from public,anon;
grant execute on function public.super_admin_student_growth_analytics(text,integer) to authenticated;