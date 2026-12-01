-- Enforce least-privilege grants for anonymous browser access.
-- RLS is still mandatory; table ACLs are an independent defense-in-depth boundary.
begin;

-- Existing public endpoints need only these narrowly-scoped anonymous grants.
revoke all privileges on table
  public.chat_rooms,
  public.college_email_domains,
  public.colleges,
  public.event_archive,
  public.event_submissions,
  public.fests
from anon;

grant select on table
  public.chat_rooms,
  public.college_email_domains,
  public.colleges,
  public.fests
to anon;

grant insert on table public.event_submissions to anon;

-- Future tables and sequences created by either migration owner must not
-- inherit broad anonymous privileges. Intended public access must be granted
-- explicitly by the migration that creates the endpoint.
alter default privileges for role postgres in schema public
  revoke all on tables from anon;
alter default privileges for role supabase_admin in schema public
  revoke all on tables from anon;

alter default privileges for role postgres in schema public
  revoke all on sequences from anon;
alter default privileges for role supabase_admin in schema public
  revoke all on sequences from anon;

-- Internal functions must opt in to browser execution explicitly.
alter default privileges for role postgres in schema public
  revoke execute on functions from anon, authenticated;
alter default privileges for role supabase_admin in schema public
  revoke execute on functions from anon, authenticated;

commit;
