-- Hapn Phase 7–9 production activation preflight.
-- READ ONLY: SELECT statements only. No DDL, DML, migration-history changes or deployment.
-- Run against the intended Supabase project immediately before separately approved activation.

-- 1. Admin MFA gate and verified-student prerequisite.
select
  'admin_mfa_gate' as check_name,
  count(*) as active_admins,
  count(*) filter (where exists (
    select 1 from auth.mfa_factors f
    where f.user_id=p.user_id and f.status='verified'
  )) as admins_with_verified_factor,
  count(*) filter (where not exists (
    select 1 from auth.mfa_factors f
    where f.user_id=p.user_id and f.status='verified'
  )) as admins_without_verified_factor
from public.profiles p
where p.role in ('college_admin','super_admin') and p.is_active is true;

select
  'phase4_student_gate' as check_name,
  count(*) filter (where role='student' and is_active is true and coalesce((pg_catalog.to_jsonb(profiles)->>'college_email_verified')::boolean,false)) as active_verified_students,
  count(*) filter (where role='student' and is_active is true and not coalesce((pg_catalog.to_jsonb(profiles)->>'college_email_verified')::boolean,false)) as active_unverified_students
from public.profiles;

-- 2. Phase 7 schema, RPC and permission allowlist.
select 'phase7_tables' as check_name, object_name, object_exists
from (values
  ('public.college_staff', to_regclass('public.college_staff') is not null),
  ('public.college_staff_invitations', to_regclass('public.college_staff_invitations') is not null),
  ('public.clubs', to_regclass('public.clubs') is not null),
  ('public.club_memberships', to_regclass('public.club_memberships') is not null)
) as objects(object_name,object_exists)
order by object_name;

select
  'phase7_rpc_inventory' as check_name,
  p.proname as function_name,
  pg_catalog.pg_get_function_identity_arguments(p.oid) as identity_arguments,
  pg_catalog.has_function_privilege('anon',p.oid,'EXECUTE') as anon_can_execute,
  pg_catalog.has_function_privilege('authenticated',p.oid,'EXECUTE') as authenticated_can_execute
from pg_catalog.pg_proc p
join pg_catalog.pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and p.proname in (
    'current_college_staff_has_permission',
    'issue_college_staff_invitation',
    'revoke_college_staff_invitation',
    'set_college_staff_status',
    'list_college_staff_management',
    'current_college_staff_clubs_context',
    'is_verified_student_for_college',
    'accept_college_staff_invitation'
  )
order by p.proname, identity_arguments;

select
  'phase7_permission_allowlist' as check_name,
  conname,
  pg_catalog.pg_get_constraintdef(oid) as constraint_definition
from pg_catalog.pg_constraint
where conrelid=to_regclass('public.college_staff')
  and conname='college_staff_permissions_allowlist';

-- 3. Phase 8 registration schema and RPCs.
select 'phase8_tables_and_columns' as check_name, object_name, object_exists
from (values
  ('public.event_registrations', to_regclass('public.event_registrations') is not null),
  ('events.registration_mode', exists(select 1 from information_schema.columns where table_schema='public' and table_name='events' and column_name='registration_mode')),
  ('events.registration_capacity', exists(select 1 from information_schema.columns where table_schema='public' and table_name='events' and column_name='registration_capacity')),
  ('events.internal_registration_deadline', exists(select 1 from information_schema.columns where table_schema='public' and table_name='events' and column_name='internal_registration_deadline'))
) as objects(object_name,object_exists)
order by object_name;

select
  'phase8_rpc_inventory' as check_name,
  p.proname as function_name,
  pg_catalog.pg_get_function_identity_arguments(p.oid) as identity_arguments,
  pg_catalog.has_function_privilege('anon',p.oid,'EXECUTE') as anon_can_execute,
  pg_catalog.has_function_privilege('authenticated',p.oid,'EXECUTE') as authenticated_can_execute
from pg_catalog.pg_proc p
join pg_catalog.pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and p.proname in (
    'register_for_event',
    'cancel_event_registration',
    'my_event_registrations',
    'college_event_registration_roster'
  )
order by p.proname, identity_arguments;

-- 4. Phase 9 attendance schema, RPCs and crypto extension.
select 'phase9_tables' as check_name, object_name, object_exists
from (values
  ('public.event_attendance_sessions', to_regclass('public.event_attendance_sessions') is not null),
  ('public.event_attendance_challenges', to_regclass('public.event_attendance_challenges') is not null),
  ('public.event_attendance', to_regclass('public.event_attendance') is not null)
) as objects(object_name,object_exists)
order by object_name;

select
  'phase9_rpc_inventory' as check_name,
  p.proname as function_name,
  pg_catalog.pg_get_function_identity_arguments(p.oid) as identity_arguments,
  pg_catalog.has_function_privilege('anon',p.oid,'EXECUTE') as anon_can_execute,
  pg_catalog.has_function_privilege('authenticated',p.oid,'EXECUTE') as authenticated_can_execute
from pg_catalog.pg_proc p
join pg_catalog.pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and p.proname in (
    'open_event_attendance',
    'close_event_attendance',
    'college_event_attendance_session_status',
    'issue_event_attendance_qr',
    'check_in_event_with_qr',
    'my_event_attendance',
    'college_event_attendance_roster',
    'college_event_attendance_summary',
    'super_admin_attendance_analytics',
    'super_admin_attendance_by_college'
  )
order by p.proname, identity_arguments;

select
  'phase9_pgcrypto' as check_name,
  e.extname,
  n.nspname as extension_schema
from pg_catalog.pg_extension e
join pg_catalog.pg_namespace n on n.oid=e.extnamespace
where e.extname='pgcrypto';

-- 5. Exact expected migration names. Empty expected rows mean that migration name
-- is not present in the hosted ledger; do not mark it applied from schema inference.
select
  'phase7_9_migration_history' as check_name,
  expected.name,
  exists(
    select 1 from supabase_migrations.schema_migrations m
    where m.name=expected.name
  ) as recorded_in_hosted_history
from (values
  ('phase7_college_staff_and_clubs'),
  ('phase7_staff_invitation_management'),
  ('phase7_verified_student_club_join_requests'),
  ('phase7_club_membership_rejections'),
  ('phase8_event_registration'),
  ('phase9_qr_attendance')
) as expected(name)
order by expected.name;

select
  'hosted_migration_ledger' as check_name,
  count(*) as migration_rows,
  count(distinct name) as distinct_names,
  count(*)-count(distinct name) as duplicate_name_rows
from supabase_migrations.schema_migrations;
