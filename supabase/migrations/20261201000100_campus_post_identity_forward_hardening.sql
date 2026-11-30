-- Restore the Campus Board author/college immutability guard as a forward-only repair.
-- Production inspection found the update trigger missing even though the original
-- hardening migration exists in the repository. No rows are rewritten.
begin;

create or replace function public.prevent_campus_post_identity_change()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.user_id is distinct from old.user_id then
    raise exception 'Campus post author cannot be changed' using errcode = '42501';
  end if;
  if new.college_id is distinct from old.college_id then
    raise exception 'Campus post college cannot be changed' using errcode = '42501';
  end if;
  return new;
end;
$function$;

drop trigger if exists campus_posts_identity_immutable on public.campus_posts;
create trigger campus_posts_identity_immutable
before update of user_id, college_id on public.campus_posts
for each row execute function public.prevent_campus_post_identity_change();

commit;
