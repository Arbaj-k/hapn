-- Internal maintenance and trigger helpers are not public RPC endpoints.
-- New postgres-owned public functions must receive explicit grants in their
-- migration instead of inheriting browser EXECUTE by default.
begin;

alter function public.hapn_cleanup_expired_chat()
  set search_path = '';

revoke execute on function public.hapn_cleanup_expired_chat()
  from public, anon, authenticated;

revoke execute on function public.set_updated_at()
  from public, anon, authenticated;

alter default privileges for role postgres
  revoke execute on functions from public;

alter default privileges for role postgres in schema public
  revoke execute on functions from anon, authenticated;

commit;
