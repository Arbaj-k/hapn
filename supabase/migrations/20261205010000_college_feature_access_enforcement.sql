begin;
create or replace function public.current_feature_college_id()
returns uuid language sql stable security definer set search_path = ''
as $function$
  select coalesce(
    (select m.college_id from public.campus_members m where m.user_id=(select auth.uid()) limit 1),
    (select p.college_id from public.profiles p where p.user_id=(select auth.uid()) and p.is_active=true limit 1)
  );
$function$;
revoke all on function public.current_feature_college_id() from public, anon;
grant execute on function public.current_feature_college_id() to authenticated;

create or replace function public.is_college_feature_enabled(p_feature_key text,p_college_id uuid)
returns boolean language plpgsql stable security definer set search_path = ''
as $function$
declare v_enabled boolean;
begin
  if p_feature_key not in ('anonchat','hapnx','explore') or p_college_id is null then return false; end if;
  select f.enabled into v_enabled from public.college_feature_flags f
   where f.feature_key=p_feature_key and f.college_id=p_college_id;
  if found then return v_enabled; end if;
  select f.enabled into v_enabled from public.college_feature_flags f
   where f.feature_key=p_feature_key and f.college_id is null;
  if found then return v_enabled; end if;
  return true;
end
$function$;
revoke all on function public.is_college_feature_enabled(text,uuid) from public;
grant execute on function public.is_college_feature_enabled(text,uuid) to anon, authenticated;

create or replace function public.is_my_college_feature_enabled(p_feature_key text)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select coalesce(public.is_college_feature_enabled(p_feature_key,public.current_feature_college_id()),false);
$function$;
revoke all on function public.is_my_college_feature_enabled(text) from public, anon;
grant execute on function public.is_my_college_feature_enabled(text) to authenticated;

-- Chat access: preserve existing policies as additional ownership/participant guards.
drop policy if exists feature_gate_chat_rooms on public.chat_rooms;
create policy feature_gate_chat_rooms on public.chat_rooms as restrictive for select to authenticated using (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_messages on public.chat_messages;
create policy feature_gate_chat_messages on public.chat_messages as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_private_conversations on public.chat_private_conversations;
create policy feature_gate_chat_private_conversations on public.chat_private_conversations as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_private_messages on public.chat_private_messages;
create policy feature_gate_chat_private_messages on public.chat_private_messages as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_community_posts on public.chat_community_posts;
create policy feature_gate_chat_community_posts on public.chat_community_posts as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_community_comments on public.chat_community_comments;
create policy feature_gate_chat_community_comments on public.chat_community_comments as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_match_queue on public.chat_match_queue;
create policy feature_gate_chat_match_queue on public.chat_match_queue as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_user_blocks on public.chat_user_blocks;
create policy feature_gate_chat_user_blocks on public.chat_user_blocks as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_reports on public.chat_reports;
create policy feature_gate_chat_reports on public.chat_reports as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));
drop policy if exists feature_gate_chat_private_reports on public.chat_private_reports;
create policy feature_gate_chat_private_reports on public.chat_private_reports as restrictive for all to authenticated using (public.is_my_college_feature_enabled('anonchat')) with check (public.is_my_college_feature_enabled('anonchat'));

-- Posts table hosts both Hapn Connect and HapnX Marketplace listings.
drop policy if exists feature_gate_campus_posts on public.campus_posts;
create policy feature_gate_campus_posts on public.campus_posts as restrictive for all to authenticated
using (case when post_type='Buy / Sell' then public.is_my_college_feature_enabled('hapnx') else public.is_my_college_feature_enabled('explore') end)
with check (case when post_type='Buy / Sell' then public.is_my_college_feature_enabled('hapnx') else public.is_my_college_feature_enabled('explore') end);

drop policy if exists feature_gate_campus_connect_requests on public.campus_connect_requests;
create policy feature_gate_campus_connect_requests on public.campus_connect_requests as restrictive for all to authenticated using (public.is_my_college_feature_enabled('explore')) with check (public.is_my_college_feature_enabled('explore'));
drop policy if exists feature_gate_campus_post_saves on public.campus_post_saves;
create policy feature_gate_campus_post_saves on public.campus_post_saves as restrictive for all to authenticated using (public.is_my_college_feature_enabled('explore')) with check (public.is_my_college_feature_enabled('explore'));
drop policy if exists feature_gate_campus_post_reports on public.campus_post_reports;
create policy feature_gate_campus_post_reports on public.campus_post_reports as restrictive for all to authenticated using (public.is_my_college_feature_enabled('explore')) with check (public.is_my_college_feature_enabled('explore'));
drop policy if exists feature_gate_campus_notifications on public.campus_notifications;
create policy feature_gate_campus_notifications on public.campus_notifications as restrictive for all to authenticated using (public.is_my_college_feature_enabled('explore')) with check (public.is_my_college_feature_enabled('explore'));
drop policy if exists feature_gate_campus_member_private on public.campus_member_private;
create policy feature_gate_campus_member_private on public.campus_member_private as restrictive for all to authenticated using (public.is_my_college_feature_enabled('explore')) with check (public.is_my_college_feature_enabled('explore'));

create or replace function public.get_public_campus_board_posts(p_college_id uuid)
returns table(id uuid,display_name text,academic_year text,post_type text,custom_type text,body text,image_url text,status text,expires_at timestamptz,created_at timestamptz,college_name text,public_profile_id uuid,public_avatar_path text)
language sql stable security definer set search_path = ''
as $function$
  select p.id,p.display_name,p.academic_year,p.post_type,p.custom_type,p.body,p.image_url,p.status,p.expires_at,p.created_at,c.name,p.public_profile_id,p.public_avatar_path
  from public.campus_posts p join public.colleges c on c.id=p.college_id and c.is_active=true
  where p.college_id=p_college_id and p.visibility='all' and p.status='active'
    and (p.expires_at is null or p.expires_at>pg_catalog.now())
    and public.is_college_feature_enabled(case when p.post_type='Buy / Sell' then 'hapnx' else 'explore' end,p_college_id)
    and not exists(select 1 from public.campus_post_reports r where r.post_id=p.id)
  order by p.created_at desc limit 100;
$function$;

create or replace function public.get_sharencare_home_preview(p_college_id uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $function$
declare v_college_name text; v_posts jsonb; v_recent_count integer;
begin
  select c.name into v_college_name from public.colleges c where c.id=p_college_id and c.is_active=true;
  if v_college_name is null then raise exception 'Choose an active college to view Share N Care previews'; end if;
  if not public.is_college_feature_enabled('explore',p_college_id) then raise exception 'Hapn Connect is currently unavailable for this college'; end if;
  with visible_posts as (
    select p.id,p.display_name,p.post_type,p.custom_type,p.body,p.created_at from public.campus_posts p
    where p.college_id=p_college_id and p.post_type<>'Buy / Sell' and p.status='active'
      and (p.expires_at is null or p.expires_at>pg_catalog.now())
      and (p.visibility='all' or (p.visibility='college' and (
        exists(select 1 from public.campus_members cm where cm.user_id=(select auth.uid()) and cm.college_id=p_college_id)
        or exists(select 1 from public.profiles pr where pr.user_id=(select auth.uid()) and pr.role='college_admin' and pr.is_active=true and pr.college_id=p_college_id)
      )))
      and not exists(select 1 from public.campus_post_reports r where r.post_id=p.id)
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'initials',q.initials,'body',q.body,'post_type',q.post_type,'custom_type',q.custom_type,'created_at',q.created_at) order by q.created_at desc),'[]'::jsonb)
  into v_posts from (
    select v.id,upper(left(parts[1],1)||case when cardinality(parts)>1 then left(parts[cardinality(parts)],1) else '' end) as initials,
      v.body,v.post_type,v.custom_type,v.created_at
    from visible_posts v cross join lateral (select regexp_split_to_array(trim(v.display_name),'\\s+') as parts) n
    order by v.created_at desc limit 4
  ) q;
  select count(*)::integer into v_recent_count from public.campus_posts p
  where p.college_id=p_college_id and p.post_type<>'Buy / Sell' and p.status='active'
    and (p.expires_at is null or p.expires_at>pg_catalog.now())
    and (p.visibility='all' or (p.visibility='college' and (
      exists(select 1 from public.campus_members cm where cm.user_id=(select auth.uid()) and cm.college_id=p_college_id)
      or exists(select 1 from public.profiles pr where pr.user_id=(select auth.uid()) and pr.role='college_admin' and pr.is_active=true and pr.college_id=p_college_id)
    )))
    and p.created_at>=pg_catalog.now()-interval '24 hours'
    and not exists(select 1 from public.campus_post_reports r where r.post_id=p.id);
  return jsonb_build_object('college_name',v_college_name,'posts',v_posts,'more_today',greatest(v_recent_count-4,0));
end
$function$;
commit;