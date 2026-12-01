-- PHASE 16 — READ-ONLY Phase 4 production preflight
-- Run in Supabase SQL Editor using a read-only connection/context.
-- Every statement is SELECT-only. This file does not apply migrations or alter data.

-- 1) Required base tables and critical legacy columns.
with required(table_name, column_name) as (
  values
    ('profiles','user_id'),('profiles','email'),('profiles','full_name'),
    ('profiles','role'),('profiles','college_id'),('profiles','is_active'),
    ('profiles','created_at'),('profiles','updated_at'),
    ('campus_members','user_id'),('campus_members','email'),
    ('campus_members','college_id'),('campus_members','full_name'),
    ('campus_members','created_at'),('campus_members','updated_at'),
    ('campus_member_private','user_id'),('campus_member_private','college_id'),
    ('admin_invitations','email'),('admin_invitations','status'),
    ('admin_invitations','expires_at'),
    ('college_email_domains','college_id'),('college_email_domains','domain'),
    ('college_email_domains','is_active'),
    ('colleges','id'),('colleges','name'),('colleges','is_active')
)
select r.table_name, r.column_name,
       case when c.column_name is null then 'MISSING' else 'present' end as status,
       c.data_type, c.is_nullable
from required r
left join information_schema.columns c
  on c.table_schema='public'
 and c.table_name=r.table_name
 and c.column_name=r.column_name
order by r.table_name,r.column_name;

-- 2) Phase 4 tables/columns that should be absent before the core migration
-- (or present only if a documented prior deployment proves their provenance).
select x.object_name,
       case when to_regclass('public.'||x.object_name) is null then 'absent' else 'present' end as status
from (values
  ('college_verification_tokens'),
  ('college_verification_requests')
) as x(object_name)
order by x.object_name;

select x.table_name,x.column_name,
       case when c.column_name is null then 'absent' else 'present' end as status
from (values
  ('profiles','phone'),('profiles','roll_number'),('profiles','college_email'),
  ('profiles','college_email_verified'),('profiles','verified_campus_badge'),
  ('profiles','campus_verified_at'),('profiles','verification_method'),
  ('profiles','department'),('profiles','graduation_year'),('profiles','bio'),
  ('profiles','avatar_path'),('profiles','account_settings')
) as x(table_name,column_name)
left join information_schema.columns c
  on c.table_schema='public' and c.table_name=x.table_name and c.column_name=x.column_name
order by x.table_name,x.column_name;

-- 3) Exact live Auth trigger and function definition for comparison with source.
select n.nspname as trigger_schema,c.relname as table_name,t.tgname,
       pg_get_triggerdef(t.oid,true) as trigger_definition,
       p.oid::regprocedure as trigger_function,
       pg_get_functiondef(p.oid) as function_definition
from pg_trigger t
join pg_class c on c.oid=t.tgrelid
join pg_namespace n on n.oid=c.relnamespace
join pg_proc p on p.oid=t.tgfoid
where not t.tgisinternal
  and n.nspname='auth' and c.relname='users'
order by t.tgname;

-- 4) Backfill preview only. Existing admins are counted separately and never
-- included in the student insertion candidate set.
select
  count(*) filter (where coalesce(u.is_anonymous,false)=false and u.email is not null) as non_anonymous_email_accounts,
  count(*) filter (where coalesce(u.is_anonymous,false)=false and u.email is not null and p.user_id is null
    and not exists (select 1 from public.admin_invitations i
      where lower(i.email)=lower(u.email) and i.status='pending' and i.expires_at>now())) as profile_backfill_candidates,
  count(*) filter (where p.user_id is not null and p.role in ('super_admin','college_admin')) as existing_admin_profiles,
  count(*) filter (where p.user_id is not null and p.role='student') as existing_student_profiles
from auth.users u
left join public.profiles p on p.user_id=u.id;

-- 5) Existing Campus Board members eligible for verified-profile preservation.
select count(*) as campus_member_rows,
       count(*) filter (where p.user_id is null) as members_without_profile,
       count(*) filter (where p.user_id is not null and p.role in ('super_admin','college_admin')) as members_linked_to_admin_profile,
       count(*) filter (where u.id is null) as members_without_auth_user
from public.campus_members m
left join public.profiles p on p.user_id=m.user_id
left join auth.users u on u.id=m.user_id;

-- 6) Migration ledger presence; a row is evidence of a version label only,
-- not proof that its SQL body matches the checked-in source.
select version,name
from supabase_migrations.schema_migrations
where version in (
  '20261130190000','20261130200000','20261130210000',
  '20261130220000','20261201180000'
)
order by version;

-- 7) Required helper function presence (signatures, not behavior).
select x.signature,
       case when to_regprocedure(x.signature) is null then 'MISSING' else 'present' end as status
from (values
  ('public.is_super_admin()'),
  ('public.is_real_campus_user()'),
  ('public.is_college_admin()'),
  ('public.current_college_id()'),
  ('public.handle_campus_member_signup()'),
  ('public.ensure_campus_member()')
) as x(signature)
order by x.signature;
