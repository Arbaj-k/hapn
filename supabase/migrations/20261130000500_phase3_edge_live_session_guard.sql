-- Allow trusted Edge Functions to validate a caller's Auth session even when
-- using the service-role client (which does not carry the caller's JWT).
create or replace function public.is_live_auth_session(p_user_id uuid, p_session_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user_id is not null
     and p_session_id is not null
     and exists (
       select 1 from auth.sessions s
       where s.user_id = p_user_id and s.id = p_session_id
     );
$$;

revoke all on function public.is_live_auth_session(uuid, uuid) from public, anon, authenticated;
grant execute on function public.is_live_auth_session(uuid, uuid) to service_role;
