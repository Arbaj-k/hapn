-- RLS does not apply to TRUNCATE. Browser-facing roles must never
-- receive this table-level privilege on public application tables.
begin;

revoke truncate on all tables in schema public
  from public, anon, authenticated;

-- Supabase public tables in this project are owned by postgres. Keep future
-- tables created by the migration owner from inheriting browser TRUNCATE.
alter default privileges for role postgres in schema public
  revoke truncate on tables from public, anon, authenticated;

commit;
