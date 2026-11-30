-- Hapn production abuse controls and least-privilege public table grants.
-- Applied to the live Supabase project on 2026-11-30; retain this migration for reproducible environments.

begin;

-- Atomic inbox rate limits. Per-email limits apply to guest and signed-in submissions;
-- per-user limits add a second independent cap for authenticated accounts.
create index if not exists hapn_inbox_email_created_idx
  on public.hapn_inbox (lower(email), created_at desc);
create index if not exists hapn_inbox_user_created_idx
  on public.hapn_inbox (user_id, created_at desc)
  where user_id is not null;

create or replace function public.submit_hapn_inbox(
  p_college_id uuid,
  p_first_name text,
  p_last_name text,
  p_email text,
  p_phone text,
  p_message text,
  p_source_type text default 'message',
  p_source_id uuid default null,
  p_source_label text default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
  v_uid uuid := auth.uid();
  v_college uuid := p_college_id;
  v_email text := lower(trim(coalesce(p_email,'')));
  v_recent integer;
  v_daily integer;
  v_event_college uuid;
  v_event_title text;
begin
  if length(trim(coalesce(p_first_name,''))) not between 1 and 60 then
    raise exception 'Enter your first name.';
  end if;
  if length(trim(coalesce(p_last_name,''))) not between 1 and 60 then
    raise exception 'Enter your last name.';
  end if;
  if length(v_email) not between 5 and 254
     or v_email !~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$' then
    raise exception 'Enter a valid email address.';
  end if;
  if coalesce(p_phone,'') <> '' and p_phone !~ '^[+]?[0-9][0-9 -]{6,20}$' then
    raise exception 'Enter a valid phone number.';
  end if;
  if length(trim(coalesce(p_message,''))) not between 5 and 5000 then
    raise exception 'Message must contain 5 to 5000 characters.';
  end if;
  if p_source_type not in ('message','event_report') then
    raise exception 'Invalid message type.';
  end if;

  if p_source_type = 'event_report' then
    if p_source_id is null then
      raise exception 'The event could not be identified.';
    end if;
    select e.college_id,e.title into v_event_college,v_event_title
    from public.events e where e.id = p_source_id;
    if not found then
      raise exception 'The event could not be found.';
    end if;
    if p_college_id is not null and p_college_id is distinct from v_event_college then
      raise exception 'Event college does not match.';
    end if;
    v_college := v_event_college;
  end if;

  if v_college is not null and not exists (
    select 1 from public.colleges c where c.id = v_college and c.is_active
  ) then
    raise exception 'Choose an active college.';
  end if;
  if v_uid is not null and v_college is null then
    select cm.college_id into v_college
    from public.campus_members cm where cm.user_id = v_uid limit 1;
  end if;

  -- Serialize requests by normalized email to prevent concurrent limit bypass.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('hapn-inbox-email:' || v_email, 0)
  );
  select count(*) into v_recent from public.hapn_inbox i
  where lower(i.email) = v_email
    and i.created_at > pg_catalog.now() - interval '1 hour';
  select count(*) into v_daily from public.hapn_inbox i
  where lower(i.email) = v_email
    and i.created_at > pg_catalog.now() - interval '24 hours';
  if v_recent >= 3 or v_daily >= 8 then
    raise exception 'Too many messages from this email. Please try again later.' using errcode = 'P0001';
  end if;

  if v_uid is not null then
    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended('hapn-inbox-user:' || v_uid::text, 0)
    );
    select count(*) into v_recent from public.hapn_inbox i
    where i.user_id = v_uid
      and i.created_at > pg_catalog.now() - interval '1 hour';
    select count(*) into v_daily from public.hapn_inbox i
    where i.user_id = v_uid
      and i.created_at > pg_catalog.now() - interval '24 hours';
    if v_recent >= 5 or v_daily >= 12 then
      raise exception 'You have sent too many messages. Please try again later.' using errcode = 'P0001';
    end if;
  end if;

  insert into public.hapn_inbox(
    college_id,user_id,first_name,last_name,email,phone,message,source_type,source_id,source_label
  )
  values (
    v_college,v_uid,trim(p_first_name),trim(p_last_name),v_email,
    nullif(trim(p_phone),''),trim(p_message),p_source_type,p_source_id,
    coalesce(nullif(trim(p_source_label),''),v_event_title)
  )
  returning id into v_id;
  return v_id;
end
$function$;

revoke all on function public.submit_hapn_inbox(uuid,text,text,text,text,text,text,uuid,text) from public;
grant execute on function public.submit_hapn_inbox(uuid,text,text,text,text,text,text,uuid,text) to anon,authenticated;

-- Private rate-limit state is never exposed through the browser Data API.
create table if not exists public.chat_match_rate_limits (
  user_id uuid primary key references auth.users(id) on delete cascade,
  window_started_at timestamptz not null default pg_catalog.now(),
  attempts integer not null default 0 check (attempts >= 0),
  last_join_at timestamptz,
  allow_immediate_next boolean not null default false
);
alter table public.chat_match_rate_limits
  add column if not exists allow_immediate_next boolean not null default false;
alter table public.chat_match_rate_limits enable row level security;
revoke all on public.chat_match_rate_limits from public,anon,authenticated;
grant all on public.chat_match_rate_limits to service_role;

-- Anonymous Supabase Auth sessions use the authenticated DB role, not anon.
-- Keep private chat access behind authenticated RLS policies only.
revoke all on public.chat_match_queue,public.chat_private_conversations,public.chat_private_messages from anon;
grant select on public.chat_match_queue to authenticated;
grant select on public.chat_private_conversations to authenticated;
grant select,insert,update on public.chat_private_messages to authenticated;

create or replace function public.chat_match_start(p_nickname text)
returns table (matched boolean, out_conversation_id uuid, out_partner_nickname text)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_self public.chat_match_queue%rowtype;
  v_partner public.chat_match_queue%rowtype;
  v_conversation uuid;
  v_rate public.chat_match_rate_limits%rowtype;
begin
  if v_uid is null or coalesce((select auth.jwt())->>'is_anonymous','false') <> 'true' then
    raise exception 'Anonymous sign-in required' using errcode = '42501';
  end if;
  if p_nickname !~ '^[A-Za-z][A-Za-z0-9_-]{2,19}$' then
    raise exception 'Invalid nickname';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(784221);

  -- Remove abandoned waiting rows after 15 minutes; matched chats are not expired here.
  delete from public.chat_match_queue q
  where q.status = 'waiting'
    and q.queued_at < pg_catalog.now() - interval '15 minutes';

  select q.* into v_self
  from public.chat_match_queue q where q.user_id = v_uid limit 1;

  if found and v_self.status = 'matched' and v_self.conversation_id is not null then
    return query select true,v_self.conversation_id,coalesce(
      (select q2.nickname from public.chat_match_queue q2 where q2.user_id = v_self.matched_user_id),
      'CampusMate'
    );
    return;
  end if;

  -- Existing waiting users can poll normally without consuming join attempts.
  if not found then
    insert into public.chat_match_rate_limits(user_id,window_started_at,attempts,last_join_at)
    values(v_uid,pg_catalog.now(),0,null)
    on conflict(user_id) do nothing;
    select * into v_rate
    from public.chat_match_rate_limits where user_id = v_uid for update;

    if not v_rate.allow_immediate_next
       and v_rate.last_join_at is not null
       and v_rate.last_join_at > pg_catalog.now() - interval '15 seconds' then
      raise exception 'Please wait a few seconds before joining the queue again.' using errcode = 'P0001';
    end if;
    if v_rate.window_started_at > pg_catalog.now() - interval '10 minutes'
       and v_rate.attempts >= 8 then
      raise exception 'Too many matching attempts. Please try again later.' using errcode = 'P0001';
    end if;

    update public.chat_match_rate_limits
    set attempts = case
          when window_started_at <= pg_catalog.now() - interval '10 minutes' then 1
          else attempts + 1
        end,
        window_started_at = case
          when window_started_at <= pg_catalog.now() - interval '10 minutes' then pg_catalog.now()
          else window_started_at
        end,
        last_join_at = pg_catalog.now(),
        allow_immediate_next = false
    where user_id = v_uid;
  end if;

  select q.* into v_partner
  from public.chat_match_queue q
  where q.status = 'waiting' and q.user_id <> v_uid
  order by q.queued_at
  limit 1
  for update skip locked;

  if not found then
    insert into public.chat_match_queue(user_id,nickname,status,queued_at)
    values(v_uid,p_nickname,'waiting',pg_catalog.now())
    on conflict(user_id) do update set nickname = excluded.nickname
      where public.chat_match_queue.status = 'waiting';
    return query select false,null::uuid,null::text;
    return;
  end if;

  delete from public.chat_match_queue where user_id = v_uid;
  v_conversation := pg_catalog.gen_random_uuid();
  insert into public.chat_private_conversations(id,user_a,user_b)
  values(v_conversation,v_partner.user_id,v_uid);

  update public.chat_match_queue
  set status = 'matched',conversation_id = v_conversation,matched_user_id = v_uid
  where user_id = v_partner.user_id and status = 'waiting';

  if not found then
    delete from public.chat_private_conversations where id = v_conversation;
    insert into public.chat_match_queue(user_id,nickname,status,queued_at)
    values(v_uid,p_nickname,'waiting',pg_catalog.now())
    on conflict(user_id) do update set nickname = excluded.nickname,status = 'waiting',
      conversation_id = null,matched_user_id = null,queued_at = excluded.queued_at;
    return query select false,null::uuid,null::text;
    return;
  end if;

  insert into public.chat_match_queue(user_id,nickname,status,conversation_id,matched_user_id,queued_at)
  values(v_uid,p_nickname,'matched',v_conversation,v_partner.user_id,pg_catalog.now())
  on conflict(user_id) do update set nickname = excluded.nickname,status = 'matched',
    conversation_id = excluded.conversation_id,matched_user_id = excluded.matched_user_id;
  return query select true,v_conversation,v_partner.nickname;
end
$function$;

create or replace function public.chat_match_leave()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_is_anonymous boolean := coalesce((select auth.jwt())->>'is_anonymous','false') = 'true';
  v_conversation uuid;
begin
  if v_uid is null or not v_is_anonymous then
    raise exception 'Anonymous sign-in required' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(784221);
  select conversation_id into v_conversation
  from public.chat_match_queue where user_id = v_uid;

  if v_conversation is not null then
    -- The "Next" button may rejoin immediately once after leaving a matched conversation.
    insert into public.chat_match_rate_limits(user_id,window_started_at,attempts,last_join_at,allow_immediate_next)
    values(v_uid,pg_catalog.now(),0,null,true)
    on conflict(user_id) do update set allow_immediate_next = true;

    update public.chat_private_conversations
    set ended_at = pg_catalog.now()
    where id = v_conversation and ended_at is null;
    delete from public.chat_match_queue where conversation_id = v_conversation;
  else
    delete from public.chat_match_queue where user_id = v_uid;
  end if;
end
$function$;

revoke all on function public.chat_match_start(text) from public,anon;
revoke all on function public.chat_match_leave() from public,anon;
grant execute on function public.chat_match_start(text) to authenticated;
grant execute on function public.chat_match_leave() to authenticated;

-- Remove redundant anon table grants where no anon policy exists.
-- Public event/college lookup and guest event submission grants remain unchanged.
revoke all on public.admin_invitations,
  public.campus_connect_requests,
  public.campus_member_private,
  public.campus_members,
  public.campus_notifications,
  public.campus_post_reports,
  public.campus_post_saves,
  public.campus_posts,
  public.chat_community_comments,
  public.chat_community_posts,
  public.chat_private_reports,
  public.profiles
from anon;

commit;
