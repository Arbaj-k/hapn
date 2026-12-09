-- Allow signed-in users to evaluate the College Admin Clubs RLS policy.
-- The function itself validates auth.uid(), the live auth.sessions row,
-- the active College Admin profile and the college's configured MFA policy.
-- It returns only the caller's own college id; no anonymous or PUBLIC grant is added.
grant execute on function public.require_live_college_admin_aal2() to authenticated;
