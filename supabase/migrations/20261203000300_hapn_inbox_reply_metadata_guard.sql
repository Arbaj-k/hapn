-- Keep Hapn inbox reply attribution server-owned.
-- Moderators may edit the reply text, but cannot forge replied_by/replied_at
-- or manipulate updated_at through direct PostgREST updates.

create or replace function public.enforce_hapn_inbox_reply_metadata()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.admin_reply is distinct from old.admin_reply then
    if nullif(btrim(new.admin_reply), '') is null then
      new.replied_by := null;
      new.replied_at := null;
    else
      new.replied_by := coalesce(auth.uid(), old.replied_by);
      new.replied_at := now();
    end if;
  else
    new.replied_by := old.replied_by;
    new.replied_at := old.replied_at;
  end if;

  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists hapn_inbox_reply_metadata_guard on public.hapn_inbox;
create trigger hapn_inbox_reply_metadata_guard
before update on public.hapn_inbox
for each row execute function public.enforce_hapn_inbox_reply_metadata();

revoke all on function public.enforce_hapn_inbox_reply_metadata() from public, anon, authenticated;
