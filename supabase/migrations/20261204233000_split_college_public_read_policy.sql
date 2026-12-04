-- Split anonymous and authenticated college reads so anon queries never invoke
-- authenticated-only helper functions from a shared RLS policy.
drop policy if exists "Read permitted colleges" on public.colleges;

create policy "Public can read active colleges"
on public.colleges
for select
to anon
using (is_active = true);

create policy "Authenticated users can read permitted colleges"
on public.colleges
for select
to authenticated
using (
  is_active = true
  or public.is_super_admin()
  or id = public.current_college_id()
);
