-- Prevent browser-authenticated users from bypassing row-level policies
-- with table-wide operations or attaching arbitrary triggers to profiles.
-- Existing SELECT/INSERT/UPDATE/DELETE grants remain governed by RLS policies.
revoke truncate, trigger, references on table public.profiles from anon, authenticated;
