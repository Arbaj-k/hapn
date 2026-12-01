-- Phase 22: read-only preflight for replacing the legacy Auth signup trigger.
-- Run in Supabase SQL Editor only as a SELECT-only inspection. This script
-- performs no DDL/DML and does not alter Auth users, profiles, or migrations.

-- 1. Exact live trigger/function wiring on auth.users.
select
  t.tgname as trigger_name,
  pg_get_triggerdef(t.oid, true) as trigger_definition,
  p.oid::regprocedure as function_signature,
  pg_get_functiondef(p.oid) as function_definition
from pg_trigger t
join pg_class c on c.oid=t.tgrelid
join pg_namespace n on n.oid=c.relnamespace
join pg_proc p on p.oid=t.tgfoid
where n.nspname='auth'
  and c.relname='users'
  and not t.tgisinternal
  and t.tgname in (
    'on_auth_user_created_campus_member',
    'on_auth_user_email_confirmed_campus_member'
  )
order by t.tgname;

-- 2. Profile columns and role constraint required by the Phase 4 trigger.
select column_name,data_type,is_nullable,column_default
from information_schema.columns
where table_schema='public'
  and table_name='profiles'
order by ordinal_position;

select conname,pg_get_constraintdef(oid) as definition
from pg_constraint
where conrelid='public.profiles'::regclass
  and contype='c'
order by conname;

-- 3. Counts only: preserve admins, identify missing student provisioning.
select
  count(*) as profile_rows,
  count(*) filter(where role='student') as student_profiles,
  count(*) filter(where role in ('super_admin','college_admin')) as admin_profiles
from public.profiles;

select
  count(*) filter(where not coalesce(u.is_anonymous,false)) as non_anonymous_auth_users,
  count(*) filter(where not coalesce(u.is_anonymous,false)
                    and not exists(select 1 from public.profiles p where p.user_id=u.id))
    as non_anonymous_users_without_profile,
  count(*) filter(where not coalesce(u.is_anonymous,false)
                    and u.email_confirmed_at is not null) as confirmed_non_anonymous_users
from auth.users u;

-- 4. Dependencies required before the replacement migration can run.
select
  to_regclass('public.campus_members') as campus_members,
  to_regclass('public.campus_member_private') as campus_member_private,
  to_regclass('public.admin_invitations') as admin_invitations,
  to_regclass('public.college_email_domains') as college_email_domains,
  to_regclass('public.colleges') as colleges;

-- 5. Active domain mapping counts only; do not expose student email addresses.
select
  count(*) as domain_mappings,
  count(*) filter(where d.is_active) as active_domain_mappings,
  count(distinct d.college_id) filter(where d.is_active) as colleges_with_active_domains
from public.college_email_domains d;

-- 6. Migration history is evidence only; never repair or edit it from this script.
select version,name
from supabase_migrations.schema_migrations
where version like '20261130%'
   or version like '20261201%'
order by version;
