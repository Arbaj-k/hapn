begin;

-- Apply the same per-sender message throttle to private one-to-one chat.
-- Serialize concurrent sends by account so parallel requests cannot bypass it.
create or replace function public.enforce_private_chat_message_rate_limit()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_recent_count integer;
begin
  if new.sender_id is null or new.sender_id is distinct from (select auth.uid()) then
    raise exception 'Private-chat sender does not match the signed-in account'
      using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(new.sender_id::text, 784222)
  );

  if exists (
    select 1
    from public.chat_private_messages m
    where m.sender_id = new.sender_id
      and m.created_at > pg_catalog.now() - interval '2 seconds'
  ) then
    raise exception 'Please wait a moment before sending another private message.'
      using errcode = 'P0001';
  end if;

  select count(*)::integer into v_recent_count
  from public.chat_private_messages m
  where m.sender_id = new.sender_id
    and m.created_at > pg_catalog.now() - interval '1 minute';

  if v_recent_count >= 20 then
    raise exception 'Private message limit reached. Please try again in a minute.'
      using errcode = 'P0001';
  end if;

  return new;
end;
$function$;

revoke all on function public.enforce_private_chat_message_rate_limit()
  from public, anon, authenticated;

drop trigger if exists chat_private_message_rate_limit
  on public.chat_private_messages;
create trigger chat_private_message_rate_limit
before insert on public.chat_private_messages
for each row execute function public.enforce_private_chat_message_rate_limit();

commit;
