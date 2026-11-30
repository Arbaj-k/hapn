-- Browser clients should not be able to create table triggers or
-- declare foreign-key references against application tables.
-- These DDL-oriented privileges are not part of Hapn's browser data API.
begin;

revoke references, trigger on all tables in schema public
  from public, anon, authenticated;

alter default privileges for role postgres in schema public
  revoke references, trigger on tables from public, anon, authenticated;

commit;
