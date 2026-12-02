-- Phase 4 follow-up: successful verification closes competing verification paths.
-- A student must not retain stale email links or a pending manual request after
-- either email-domain verification or College Admin approval succeeds.
begin;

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
      set status = 'rejected',
          admin_note = 'This request was closed because the student completed college verification.',
          reviewed_at = pg_catalog.now()
    where user_id = new.user_id
      and status = 'pending';
  end if;
  return new;
end
$function$;

revoke all on function public.finalize_student_college_verification() from public, anon, authenticated;
drop trigger if exists profiles_finalize_student_college_verification on public.profiles;
create trigger profiles_finalize_student_college_verification
  after update of college_email_verified on public.profiles
  for each row execute function public.finalize_student_college_verification();

commit;
