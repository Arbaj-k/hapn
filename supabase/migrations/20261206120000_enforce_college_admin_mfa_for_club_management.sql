DROP POLICY IF EXISTS "College admins manage their clubs" ON public.clubs;

CREATE POLICY "College admins manage their clubs"
ON public.clubs
FOR ALL
TO authenticated
USING (college_id = public.require_live_college_admin_aal2())
WITH CHECK (college_id = public.require_live_college_admin_aal2());
