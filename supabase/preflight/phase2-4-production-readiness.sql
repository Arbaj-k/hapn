-- Hapn Phase 2–4 production activation preflight.
-- READ ONLY: this file contains SELECT statements only.
-- Run against the intended Supabase project immediately before a separately approved activation.
-- It does not apply migrations, change data, or alter migration history.

-- 1. Current account/profile inventory and admin MFA readiness.
select
  'profile_inventory' as check_name,
  count(*) as total_profiles,
  count(*) filter (where role='student') as student_profiles,
  count(*) filter (where role='college_admin' and is_active is true) as active_college_admins,
  count(*) filter (where role='super_admin' and is_active is true) as active_super_admins,
  count(*) filter (where role not in ('student','college_admin','super_admin')) as unexpected_roles
from public.profiles;

select
  'admin_mfa_readiness' as check_name,
  count(*) as active_admin_profiles,
  count(*) filter (where exists (
    select 1 from auth.mfa_factors f
    where f.user_id=p.user_id and f.status='verified'
  )) as admins_with_any_verified_factor,
  count(*) filter (where exists (
    select 1 from auth.mfa_factors f
    where f.user_id=p.user_id and f.factor_type='totp' and f.status='verified'
  )) as admins_with_verified_totp,
  count(*) filter (where exists (
    select 1 from auth.mfa_factors f
    where f.user_id=p.user_id and f.factor_type='webauthn' and f.status='verified'
  )) as admins_with_verified_webauthn,
  count(*) filter (where not exists (
    select 1 from auth.mfa_factors f
    where f.user_id=p.user_id and f.status='verified'
  )) as admins_without_verified_factor
from public.profiles p
where p.role in ('college_admin','super_admin') and p.is_active is true;

-- 2. Phase 4 student-profile backfill: expected inserts and collision checks.
select
  'phase4_profile_backfill' as check_name,
  (select count(*) from public.campus_members) as campus_member_rows,
  (select count(*) from public.campus_members m
    left join public.profiles p on p.user_id=m.user_id
    where p.user_id is null) as campus_members_needing_profile,
  (select count(*) from auth.users u
    left join public.profiles p on p.user_id=u.id
    where u.email is not null and not coalesce(u.is_anonymous,false)
      and p.user_id is null) as nonanonymous_users_needing_profile,
  (select count(*) from auth.users u
    join public.profiles p on lower(p.email)=lower(u.email) and p.user_id<>u.id
    where u.email is not null and not coalesce(u.is_anonymous,false)) as auth_email_collisions,
  (select count(*) from public.campus_members m
    join public.profiles p on lower(p.email)=lower(m.email) and p.user_id<>m.user_id) as campus_email_collisions,
  (select count(*) from public.campus_members m
    left join auth.users u on u.id=m.user_id where u.id is null) as campus_members_without_auth_user,
  (select count(*) from public.campus_members m
    left join public.colleges c on c.id=m.college_id
    where m.college_id is null or c.id is null or c.is_active is not true) as campus_members_with_invalid_college;

-- 3. Current college/domain/storage prerequisites.
select
  'college_prerequisites' as check_name,
  (select count(*) from public.colleges where is_active is true) as active_colleges,
  (select count(*) from public.college_email_domains) as email_domain_rows,
  (select count(*) from public.college_email_domains where is_active is true) as active_email_domains,
  (select count(*) from public.admin_invitations where status='pending' and expires_at>pg_catalog.now()) as pending_admin_invitations,
  (select count(*) from storage.buckets where id='profile-avatars') as profile_avatars_bucket_rows,
  (select count(*) from storage.objects where bucket_id='profile-avatars') as avatar_objects;

-- 4. Phase 2–4 required objects: a false value means the prerequisite is not present.
select 'phase2_phase3_objects' as check_name, object_name, object_exists
from (values
  ('public.admin_audit_log', to_regclass('public.admin_audit_log') is not null),
  ('public.college_feature_flags', to_regclass('public.college_feature_flags') is not null),
  ('public.require_admin_aal2_for_sensitive_writes()', to_regprocedure('public.require_admin_aal2_for_sensitive_writes()') is not null),
  ('public.require_live_admin_session_for_sensitive_writes()', to_regprocedure('public.require_live_admin_session_for_sensitive_writes()') is not null),
  ('public.is_live_auth_session(uuid,uuid)', to_regprocedure('public.is_live_auth_session(uuid,uuid)') is not null)
) as checks(object_name,object_exists)
order by object_name;

select
  'phase4_profile_columns' as check_name,
  column_name,
  exists (
    select 1 from information_schema.columns c
    where c.table_schema='public' and c.table_name='profiles' and c.column_name=required.column_name
  ) as column_exists
from (values
  ('college_email'),
  ('college_email_verified'),
  ('verified_campus_badge'),
  ('campus_verified_at'),
  ('verification_method'),
  ('phone'),
  ('roll_number'),
  ('department'),
  ('graduation_year'),
  ('bio'),
  ('avatar_path'),
  ('account_settings')
) as required(column_name)
order by column_name;

select
  'phase4_tables_and_view' as check_name,
  object_name,
  object_exists
from (values
  ('public.college_verification_requests', to_regclass('public.college_verification_requests') is not null),
  ('public.college_verification_tokens', to_regclass('public.college_verification_tokens') is not null),
  ('public.public_profiles', to_regclass('public.public_profiles') is not null),
  ('storage.buckets.profile-avatars', exists(select 1 from storage.buckets where id='profile-avatars'))
) as objects(object_name,object_exists)
order by object_name;

-- 5. Later phases: keep these false until their approved migrations are activated.
select 'phase7_phase8_phase9_tables' as check_name, object_name, object_exists
from (values
  ('public.college_staff', to_regclass('public.college_staff') is not null),
  ('public.college_staff_invitations', to_regclass('public.college_staff_invitations') is not null),
  ('public.clubs', to_regclass('public.clubs') is not null),
  ('public.club_memberships', to_regclass('public.club_memberships') is not null),
  ('public.club_join_requests', to_regclass('public.club_join_requests') is not null),
  ('public.event_registrations', to_regclass('public.event_registrations') is not null),
  ('public.event_attendance_sessions', to_regclass('public.event_attendance_sessions') is not null),
  ('public.event_attendance_challenges', to_regclass('public.event_attendance_challenges') is not null),
  ('public.event_attendance', to_regclass('public.event_attendance') is not null)
) as objects(object_name,object_exists)
order by object_name;

-- 6. Current migration ledger snapshot.
select
  'hosted_migration_history' as check_name,
  count(*) as hosted_migration_rows,
  count(distinct name) as distinct_migration_names,
  count(*)-count(distinct name) as duplicate_name_rows
from supabase_migrations.schema_migrations;
