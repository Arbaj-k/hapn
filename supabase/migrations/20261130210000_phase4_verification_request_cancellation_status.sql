-- Distinguish an automatically closed verification request from an admin rejection.
-- College switching and successful email verification cancel stale requests; they do
-- not mean a College Admin rejected the student.
begin;

alter table public.college_verification_requests
  drop constraint if exists college_verification_requests_status_check;
alter table public.college_verification_requests
  add constraint college_verification_requests_status_check
  check (status in ('pending','approved','rejected','cancelled'));

create or replace function public.close_stale_college_verification_requests()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.college_id is distinct from old.college_id then
    update public.college_verification_requests
      set status='cancelled',
          admin_note='This request was closed because the student changed their selected college.',
          reviewed_at=pg_catalog.now()
    where user_id=old.user_id and status='pending';
  end if;
  return new;
end
$function$;

revoke all on function public.close_stale_college_verification_requests() from public, anon, authenticated;
drop trigger if exists profiles_close_stale_college_verification_requests on public.profiles;
create trigger profiles_close_stale_college_verification_requests
  after update of college_id on public.profiles
  for each row execute function public.close_stale_college_verification_requests();

create or replace function public.finalize_student_college_verification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.college_email_verified is true
     and old.college_email_verified is distinct from true then
    update public.college_verification_tokens
      set consumed_at = coalesce(consumed_at, pg_catalog.now())
    where user_id = new.user_id
      and consumed_at is null;

    update public.college_verification_requests
      set status = 'cancelled',
          admin_note = 'This request was closed because the student completed college verification.',
          reviewed_at = pg_catalog.now()
    where user_id = new.user_id
      and status = 'pending';
  end if;
  return new;
end
$function$;

commit;
