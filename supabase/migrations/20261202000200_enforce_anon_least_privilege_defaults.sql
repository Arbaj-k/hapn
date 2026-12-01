-- Enforce least-privilege grants for anonymous browser access.
-- RLS is still mandatory; table ACLs are an independent defense-in-depth boundary.
-- This migration runs as postgres. It intentionally does not alter supabase_admin
-- default ACLs: postgres is not a member of that role in the hosted project.
begin;

-- Remove broad anonymous DML/DDL-style table privileges from exposed tables.
revoke all privileges on table
  public.chat_rooms,
  public.college_email_domains,
  public.colleges,
  public.event_archive,
  public.event_submissions,
  public.events,
  public.fests
from anon;

-- Preserve only guest operations backed by explicit anon RLS policies.
grant select on table
  public.chat_rooms,
  public.college_email_domains,
  public.colleges,
  public.events,
  public.fests
to anon;

grant insert on table public.event_submissions to anon;

-- Future objects created by postgres must not inherit broad browser access.
-- Intended public access must be granted explicitly by the owning migration.
alter default privileges for role postgres in schema public
  revoke all on tables from anon;
alter default privileges for role postgres in schema public
  revoke all on sequences from anon;

-- PostgreSQL grants EXECUTE on new functions to PUBLIC by default.
-- Revoke that default as well as role-specific browser access; browser-facing
-- RPCs must opt in with explicit grants in their owning migration.
alter default privileges for role postgres in schema public
  revoke execute on functions from public, anon, authenticated;

commit;
