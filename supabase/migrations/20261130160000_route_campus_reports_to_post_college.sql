-- Route Campus Board reports to the college that owns the reported post.
-- A member may report a globally visible post from another college, but its
-- moderation evidence must only be routed to that post's owning college.
begin;

-- Correct existing report records and their inbox copies so old cross-college
-- reports are visible only to the college responsible for the reported post.
update public.campus_post_reports r
set college_id = p.college_id
from public.campus_posts p
where p.id = r.post_id
  and r.college_id is distinct from p.college_id;

update public.hapn_inbox i
set college_id = p.college_id
from public.campus_posts p
where i.source_type = 'campus_post_report'
  and i.source_id = p.id
  and i.college_id is distinct from p.college_id;

drop policy if exists "Members submit reports for campus posts" on public.campus_post_reports;
create policy "Members submit reports for campus posts"
  on public.campus_post_reports
  for insert
  to authenticated
  with check (
    reporter_id = (select auth.uid())
    and public.current_campus_college_id() is not null
    and exists (
      select 1
      from public.campus_posts p
      where p.id = campus_post_reports.post_id
        and p.college_id = campus_post_reports.college_id
        and (p.visibility = 'all' or p.college_id = public.current_campus_college_id())
    )
  );

create or replace function public.route_campus_post_report_to_hapn_inbox()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_first text;
  v_last text;
  v_name text;
  v_email text;
  v_body text;
  v_post_college uuid;
begin
  select cm.full_name, cm.email
    into v_name, v_email
  from public.campus_members cm
  where cm.user_id = new.reporter_id
  limit 1;

  select p.college_id, p.body
    into v_post_college, v_body
  from public.campus_posts p
  where p.id = new.post_id;

  if v_post_college is null then
    raise exception 'Reported campus post could not be found';
  end if;

  v_first := split_part(coalesce(nullif(trim(v_name), ''), 'Campus Member'), ' ', 1);
  v_last := nullif(trim(substr(coalesce(v_name, 'Campus Member'), length(v_first) + 1)), '');

  insert into public.hapn_inbox (
    college_id, user_id, first_name, last_name, email, message,
    source_type, source_id, source_label
  )
  values (
    v_post_college, new.reporter_id, v_first, coalesce(v_last, 'Member'),
    coalesce(v_email, 'no-reply@hapn.info'),
    'Campus Board post report: ' || new.reason ||
      case when coalesce(v_body, '') <> ''
        then E'\\n\\nReported post: ' || left(v_body, 2500)
        else ''
      end,
    'campus_post_report', new.post_id, 'Share N Care post'
  );

  return new;
end;
$$;

commit;
