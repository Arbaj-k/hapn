-- Phase 26: READ-ONLY Phase 4 production dependency and backfill preflight.
-- Safe to run in Supabase SQL Editor: SELECT statements only. No schema/data changes.
-- Project: xeablvxtlxdwuiiawsgq

-- 1) Student profile backfill preview. This mirrors the Phase 4 source selection,
-- without writing any profile rows. Existing campus_members are mapped to
-- verified student profiles; remaining non-anonymous Auth users are unverified
-- students unless a pending, unexpired admin invitation exists.
with eligible_campus as (
  select m.user_id, lower(coalesce(u.email,m.email)) as profile_email,
         m.college_id, lower(m.email) as college_email
  from public.campus_members m
  join auth.users u on u.id=m.user_id
  where coalesce(u.is_anonymous,false)=false
),
auth_missing as (
  select u.id,u.email
  from auth.users u
  where u.email is not null
    and coalesce(u.is_anonymous,false)=false
    and not exists(select 1 from public.profiles p where p.user_id=u.id)
    and not exists(select 1 from public.admin_invitations i
                   where lower(i.email)=lower(u.email)
                     and i.status='pending' and i.expires_at>now())
)
select 'backfill_preview' as check_name,
       (select count(*) from eligible_campus) as campus_members_to_student_profiles,
       (select count(*) from eligible_campus c join public.profiles p on p.user_id=c.user_id) as campus_members_already_profiled,
       (select count(*) from eligible_campus c where exists(select 1 from public.profiles p where p.user_id=c.user_id and p.role not in ('student'))) as campus_admin_role_conflicts,
       (select count(*) from auth_missing) as remaining_auth_users_to_unverified_profiles,
       (select count(*) from auth.users u where not coalesce(u.is_anonymous,false)
          and not exists(select 1 from public.profiles p where p.user_id=u.id)
          and exists(select 1 from public.admin_invitations i where lower(i.email)=lower(u.email)
                     and i.status='pending' and i.expires_at>now())) as pending_admin_invitation_exclusions;

-- 2) Current profile schema, constraints and RLS. Expected Phase 4 columns are
-- absent before activation; do not assume that absence alone proves migration history.
select c.column_name,c.data_type,c.is_nullable
from information_schema.columns c
where c.table_schema='public' and c.table_name='profiles'
order by c.ordinal_position;

select conname,contype,pg_get_constraintdef(oid) as definition
from pg_constraint
where conrelid='public.profiles'::regclass
order by conname;

select n.nspname as schema_name,cl.relname as table_name,
       cl.relrowsecurity as rls_enabled,cl.relforcerowsecurity as force_rls
from pg_class cl join pg_namespace n on n.oid=cl.relnamespace
where n.nspname='public' and cl.relname in
 ('profiles','campus_members','campus_member_private','colleges','college_email_domains',
  'admin_invitations','admin_audit_log','campus_posts')
order by cl.relname;

-- 3) Required Phase 4 dependencies and verification objects.
with required(object_name,object_kind) as (
 values
 ('public.profiles','table'),('public.campus_members','table'),
 ('public.campus_member_private','table'),('public.colleges','table'),
 ('public.college_email_domains','table'),('public.admin_invitations','table'),
 ('public.college_verification_tokens','table'),
 ('public.college_verification_requests','table'),
 ('public.public_profiles','view')
)
select object_name,object_kind,
       case when object_kind='table' then to_regclass(object_name) is not null
            when object_kind='view' then to_regclass(object_name) is not null end as exists_now
from required order by object_name;

-- 4) Auth user triggers and their current function bodies.
select t.tgname as trigger_name,pg_get_triggerdef(t.oid) as trigger_definition,
       p.proname as function_name,pg_get_functiondef(p.oid) as function_definition
from pg_trigger t
join pg_class c on c.oid=t.tgrelid
join pg_namespace n on n.oid=c.relnamespace
join pg_proc p on p.oid=t.tgfoid
where n.nspname='auth' and c.relname='users' and not t.tgisinternal
order by t.tgname;

-- 5) Current profile policies and effective grants. RLS and SQL grants both matter.
select polname,polcmd,polroles::regrole[] as roles,
       pg_get_expr(polqual,polrelid) as using_expression,
       pg_get_expr(polwithcheck,polrelid) as check_expression
from pg_policy where polrelid='public.profiles'::regclass order by polname;

select grantee,privilege_type,is_grantable
from information_schema.role_table_grants
where table_schema='public' and table_name in ('profiles','campus_members','campus_member_private')
order by table_name,grantee,privilege_type;

-- 6) Existing profile audit trigger and relevant SECURITY DEFINER function posture.
select c.relname as table_name,t.tgname as trigger_name,
       p.proname as function_name,pg_get_triggerdef(t.oid) as trigger_definition,
       p.prosecdef as security_definer,p.proconfig as function_config,
       coalesce(p.proacl::text,'(default ACL)') as execute_acl
from pg_trigger t
join pg_class c on c.oid=t.tgrelid
join pg_namespace n on n.oid=c.relnamespace
join pg_proc p on p.oid=t.tgfoid
where n.nspname='public'
  and (c.relname in ('profiles','campus_members') or p.proname in
       ('handle_campus_member_signup','ensure_campus_member','update_campus_member_profile',
        'capture_admin_security_audit'))
  and not t.tgisinternal
order by c.relname,t.tgname;

-- 7) Student avatar bucket readiness (Phase 19 / Phase 4 dependency).
select id,public,file_size_limit,allowed_mime_types
from storage.buckets where id='profile-avatars';

-- 8) High-level counts to compare before and after a reviewed migration.
select
 (select count(*) from auth.users where not coalesce(is_anonymous,false)) as non_anonymous_auth_users,
 (select count(*) from public.profiles) as existing_profiles,
 (select count(*) from auth.users u where not coalesce(u.is_anonymous,false)
    and not exists(select 1 from public.profiles p where p.user_id=u.id)) as missing_profiles,
 (select count(*) from public.campus_members) as existing_campus_members,
 (select count(*) from public.profiles where role='super_admin') as super_admin_profiles,
 (select count(*) from public.profiles where role='college_admin') as college_admin_profiles;
