-- PHASE 12: READ-ONLY PRODUCTION SCHEMA FINGERPRINT
-- Safe for Supabase SQL Editor: catalog SELECTs only; no DDL, DML, grants, or settings changes.
-- Output intentionally excludes table row contents, emails, tokens, secrets, and function source text.
-- Save the JSON result as a timestamped, access-controlled audit artifact.

select jsonb_pretty(jsonb_build_object(
  'captured_at_utc', now() at time zone 'utc',
  'server_version', current_setting('server_version'),
  'migration_ledger', (
    select coalesce(jsonb_agg(jsonb_build_object('version', version, 'name', name) order by version), '[]'::jsonb)
    from supabase_migrations.schema_migrations
  ),
  'relations', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'schema', n.nspname, 'name', c.relname, 'kind', c.relkind,
      'rls_enabled', c.relrowsecurity, 'force_rls', c.relforcerowsecurity,
      'owner', pg_get_userbyid(c.relowner),
      'columns', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'position', a.attnum, 'name', a.attname,
          'type', format_type(a.atttypid, a.atttypmod),
          'not_null', a.attnotnull,
          'default', pg_get_expr(ad.adbin, ad.adrelid),
          'generated', a.attgenerated, 'identity', a.attidentity
        ) order by a.attnum), '[]'::jsonb)
        from pg_attribute a
        left join pg_attrdef ad on ad.adrelid = a.attrelid and ad.adnum = a.attnum
        where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
      )
    ) order by n.nspname, c.relname), '[]'::jsonb)
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname in ('public')
      and c.relkind in ('r','p','v','m','f')
  ),
  'constraints', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'table', c.relname, 'name', con.conname, 'type', con.contype,
      'definition', pg_get_constraintdef(con.oid, true), 'validated', con.convalidated
    ) order by c.relname, con.conname), '[]'::jsonb)
    from pg_constraint con
    join pg_class c on c.oid = con.conrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
  ),
  'indexes', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'table', t.relname, 'index', i.relname, 'definition', pg_get_indexdef(i.oid)
    ) order by t.relname, i.relname), '[]'::jsonb)
    from pg_index x
    join pg_class t on t.oid = x.indrelid
    join pg_class i on i.oid = x.indexrelid
    join pg_namespace n on n.oid = t.relnamespace
    where n.nspname = 'public'
  ),
  'triggers', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'table', c.relname, 'name', t.tgname,
      'definition', pg_get_triggerdef(t.oid, true), 'enabled', t.tgenabled
    ) order by c.relname, t.tgname), '[]'::jsonb)
    from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and not t.tgisinternal
  ),
  'policies', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'table', tablename, 'name', policyname, 'permissive', permissive,
      'roles', roles, 'command', cmd, 'using', qual, 'with_check', with_check
    ) order by tablename, policyname), '[]'::jsonb)
    from pg_policies where schemaname = 'public'
  ),
  'routines', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'name', p.proname,
      'identity_arguments', pg_get_function_identity_arguments(p.oid),
      'return_type', pg_get_function_result(p.oid),
      'language', l.lanname, 'security_definer', p.prosecdef,
      'volatility', p.provolatile, 'parallel', p.proparallel,
      'definition_md5', md5(pg_get_functiondef(p.oid)),
      'configuration', p.proconfig
    ) order by p.proname, pg_get_function_identity_arguments(p.oid)), '[]'::jsonb)
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    join pg_language l on l.oid = p.prolang
    where n.nspname = 'public' and p.prokind in ('f','p')
  ),
  'browser_table_grants', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'table', table_name, 'grantee', grantee, 'privilege', privilege_type,
      'grantable', is_grantable
    ) order by grantee, table_name, privilege_type), '[]'::jsonb)
    from information_schema.role_table_grants
    where table_schema = 'public' and grantee in ('anon','authenticated')
  ),
  'default_acl', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'owner', r.rolname, 'object_type', d.defaclobjtype, 'acl', d.defaclacl
    ) order by r.rolname, d.defaclobjtype), '[]'::jsonb)
    from pg_default_acl d
    join pg_namespace n on n.oid = d.defaclnamespace
    join pg_roles r on r.oid = d.defaclrole
    where n.nspname = 'public'
  )
)) as phase12_schema_fingerprint;
