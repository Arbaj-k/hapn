-- Forward-only chat abuse controls that preserve existing message/report history.
-- Community rate limits were missing in production; existing body-length checks are retained.
begin;

create or replace function public.enforce_chat_message_rate_limit()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.user_id is null then
    raise exception 'A chat identity is required.' using errcode = '42501';
  end if;

  -- Ignore client-supplied timestamps and serialize concurrent sends per user.
  new.created_at := pg_catalog.clock_timestamp();
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('chat-message:' || new.user_id::text, 0)
  );

  if exists (
    select 1 from public.chat_messages m
    where m.user_id = new.user_id
      and m.created_at > pg_catalog.now() - interval '2 seconds'
  ) then
    raise exception 'Please wait a moment before sending another message.'
      using errcode = 'P0001';
  end if;

  if (
    select count(*) from public.chat_messages m
    where m.user_id = new.user_id
      and m.created_at > pg_catalog.now() - interval '1 minute'
  ) >= 20 then
    raise exception 'Message limit reached. Please try again in a minute.'
      using errcode = 'P0001';
  end if;

  return new;
end;
$function$;

create index if not exists chat_messages_user_created_idx
  on public.chat_messages (user_id, created_at desc);

drop trigger if exists chat_message_rate_limit on public.chat_messages;
create trigger chat_message_rate_limit
before insert on public.chat_messages
for each row execute function public.enforce_chat_message_rate_limit();

create or replace function public.enforce_chat_community_rate_limit()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_recent_count integer;
begin
  new.created_at := pg_catalog.clock_timestamp();

  if new.author_id is null then
    raise exception 'A chat identity is required.' using errcode = '42501';
  end if;

  if tg_table_name = 'chat_community_posts' then
    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended('community-post:' || new.author_id::text, 0)
    );

    if exists (
      select 1 from public.chat_community_posts p
      where p.author_id = new.author_id
        and p.created_at > pg_catalog.now() - interval '30 seconds'
    ) then
      raise exception 'Please wait before publishing another community post.'
        using errcode = 'P0001';
    end if;

    select count(*) into v_recent_count
    from public.chat_community_posts p
    where p.author_id = new.author_id
      and p.created_at > pg_catalog.now() - interval '1 hour';

    if v_recent_count >= 5 then
      raise exception 'Community post limit reached. Please try again later.'
        using errcode = 'P0001';
    end if;
  elsif tg_table_name = 'chat_community_comments' then
    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended('community-comment:' || new.author_id::text, 0)
    );

    if exists (
      select 1 from public.chat_community_comments c
      where c.author_id = new.author_id
        and c.created_at > pg_catalog.now() - interval '2 seconds'
    ) then
      raise exception 'Please wait before adding another comment.'
        using errcode = 'P0001';
    end if;

    select count(*) into v_recent_count
    from public.chat_community_comments c
    where c.author_id = new.author_id
      and c.created_at > pg_catalog.now() - interval '1 hour';

    if v_recent_count >= 40 then
      raise exception 'Community comment limit reached. Please try again later.'
        using errcode = 'P0001';
    end if;
  else
    raise exception 'Unsupported community table for rate limiting.';
  end if;

  return new;
end;
$function$;

create index if not exists chat_community_posts_author_created_idx
  on public.chat_community_posts (author_id, created_at desc);
create index if not exists chat_community_comments_author_created_idx
  on public.chat_community_comments (author_id, created_at desc);

drop trigger if exists chat_community_posts_rate_limit on public.chat_community_posts;
create trigger chat_community_posts_rate_limit
before insert on public.chat_community_posts
for each row execute function public.enforce_chat_community_rate_limit();

drop trigger if exists chat_community_comments_rate_limit on public.chat_community_comments;
create trigger chat_community_comments_rate_limit
before insert on public.chat_community_comments
for each row execute function public.enforce_chat_community_rate_limit();

-- Only an active participant in a still-open conversation may create a report.
-- The conversation row lock serializes reporting against the end-of-chat snapshot.
create or replace function public.hapn_guard_private_chat_report_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_conversation_id uuid;
begin
  if new.reporter_id is distinct from (select auth.uid())
     or coalesce(((select auth.jwt()) ->> 'is_anonymous') = 'true', false) is not true then
    raise exception 'Only the reporting participant may submit a private-chat report'
      using errcode = '42501';
  end if;

  select c.id
    into v_conversation_id
  from public.chat_private_messages m
  join public.chat_private_conversations c
    on c.id = m.conversation_id
  where m.id = new.message_id
    and c.ended_at is null
    and (select auth.uid()) in (c.user_a, c.user_b)
  for update of c;

  if v_conversation_id is null then
    raise exception 'The private conversation has ended or the message is unavailable'
      using errcode = '23514';
  end if;

  return new;
end;
$function$;

drop trigger if exists hapn_guard_private_chat_report_insert_trigger
  on public.chat_private_reports;
create trigger hapn_guard_private_chat_report_insert_trigger
before insert on public.chat_private_reports
for each row execute function public.hapn_guard_private_chat_report_insert();

revoke all on function public.hapn_guard_private_chat_report_insert()
  from public, anon, authenticated;

commit;
