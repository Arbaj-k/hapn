-- PHASE 11 READ-ONLY PREFLIGHT
-- This script performs catalog inspection only. It contains no DDL or DML.
-- Run in Supabase SQL Editor before preparing any production privilege migration.

select jsonb_pretty(jsonb_build_object(
  'migration_ledger', (
    select jsonb_agg(jsonb_build_object('version', version, 'name', name) order by version)
    from supabase_migrations.schema_migrations
  ),
  'browser_table_grants', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'table', table_name, 'grantee', grantee,
      'privilege', privilege_type, 'grantable', is_grantable
    ) order by grantee, table_name, privilege_type), '[]'::jsonb)
    from information_schema.role_table_grants
    where table_schema = 'public'
      and grantee in ('anon', 'authenticated')
  ),
  'rls_tables_without_policies', (
    select coalesce(jsonb_agg(c.relname order by c.relname), '[]'::jsonb)
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'r'
      and c.relrowsecurity
      and not exists (
        select 1 from pg_policies p
        where p.schemaname = 'public' and p.tablename = c.relname
      )
  ),
  'default_privileges', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'owner', r.rolname, 'object_type', d.defaclobjtype, 'acl', d.defaclacl
    ) order by r.rolname, d.defaclobjtype), '[]'::jsonb)
    from pg_default_acl d
    join pg_namespace n on n.oid = d.defaclnamespace
    join pg_roles r on r.oid = d.defaclrole
    where n.nspname = 'public'
  ),
  'default_acl_role_memberships', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'role', parent.rolname, 'member', child.rolname
    ) order by parent.rolname, child.rolname), '[]'::jsonb)
    from pg_auth_members m
    join pg_roles parent on parent.oid = m.roleid
    join pg_roles child on child.oid = m.member
    where parent.rolname in ('postgres', 'supabase_admin')
  ),
  'anon_truncate_tables', (
    select coalesce(jsonb_agg(table_name order by table_name), '[]'::jsonb)
    from information_schema.role_table_grants
    where table_schema = 'public' and grantee = 'anon'
      and privilege_type = 'TRUNCATE'
  ),
  'authenticated_truncate_tables', (
    select coalesce(jsonb_agg(table_name order by table_name), '[]'::jsonb)
    from information_schema.role_table_grants
    where table_schema = 'public' and grantee = 'authenticated'
      and privilege_type = 'TRUNCATE'
  )
)) as phase11_read_only_preflight;
