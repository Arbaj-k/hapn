-- Guest access for Hapn Anonymous Chat only.
-- Forward-only, additive migration. Apply only after CI and explicit production approval.
begin;

create table if not exists public.anon_chat_guest_sessions (
  user_id uuid primary key references auth.users(id) on delete cascade,
  college_id uuid not null references public.colleges(id) on delete restrict,
  created_at timestamptz not null default pg_catalog.now(),
  expires_at timestamptz not null default (pg_catalog.now() + interval '12 hours'),
  constraint anon_chat_guest_session_expiry check (expires_at > created_at)
);
create index if not exists anon_chat_guest_sessions_expiry_idx
  on public.anon_chat_guest_sessions(expires_at);
alter table public.anon_chat_guest_sessions enable row level security;
revoke all on public.anon_chat_guest_sessions from public, anon, authenticated;

create or replace function public.get_active_anon_chat_colleges()
returns table(college_id uuid, college_name text)
language sql stable security definer set search_path = ''
as $function$
  select c.id, c.name
  from public.colleges c
  where c.is_active = true
    and public.is_college_feature_enabled('anonchat', c.id)
  order by (pg_catalog.lower(c.name) like '%vgu%') desc, c.name asc;
$function$;
revoke all on function public.get_active_anon_chat_colleges() from public;
grant execute on function public.get_active_anon_chat_colleges() to anon, authenticated;

create or replace function public.get_my_anon_chat_guest_session()
returns table(college_id uuid, expires_at timestamptz)
language sql stable security definer set search_path = ''
as $function$
  select s.college_id, s.expires_at
  from public.anon_chat_guest_sessions s
  where s.user_id = (select auth.uid())
    and s.expires_at > pg_catalog.now()
    and coalesce(((select auth.jwt())->>'is_anonymous')::boolean, false);
$function$;
revoke all on function public.get_my_anon_chat_guest_session() from public, anon;
grant execute on function public.get_my_anon_chat_guest_session() to authenticated;

create or replace function public.initialize_anon_chat_guest(p_college_id uuid)
returns table(college_id uuid, college_name text, nickname text, expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_name text;
  v_existing public.anon_chat_guest_sessions%rowtype;
  v_nickname text;
  v_expiry timestamptz;
begin
  if v_uid is null or not coalesce(((select auth.jwt())->>'is_anonymous')::boolean, false) then
    raise exception 'Anonymous guest Auth session required' using errcode = '42501';
  end if;
  select c.name into v_name
  from public.colleges c
  where c.id = p_college_id and c.is_active = true;
  if v_name is null then
    raise exception 'Choose an active college' using errcode = '22023';
  end if;
  if not public.is_college_feature_enabled('anonchat', p_college_id) then
    raise exception 'Anonymous Chat is currently disabled for this college' using errcode = '42501';
  end if;

  select s.* into v_existing
  from public.anon_chat_guest_sessions s
  where s.user_id = v_uid
  for update;

  if found and v_existing.expires_at > pg_catalog.now()
     and v_existing.college_id <> p_college_id then
    raise exception 'This guest session is already bound to another college. Restart the guest session to change colleges.'
      using errcode = '42501';
  end if;

  insert into public.anon_chat_guest_sessions(user_id, college_id, created_at, expires_at)
  values (v_uid, p_college_id, pg_catalog.now(), pg_catalog.now() + interval '12 hours')
  on conflict (user_id) do update
    set college_id = excluded.college_id,
        created_at = excluded.created_at,
        expires_at = excluded.expires_at;

  v_nickname := public.get_or_create_chat_nickname();
  select s.expires_at into v_expiry
  from public.anon_chat_guest_sessions s where s.user_id = v_uid;

  return query select p_college_id, v_name, v_nickname, v_expiry;
end;
$function$;
revoke all on function public.initialize_anon_chat_guest(uuid) from public, anon;
grant execute on function public.initialize_anon_chat_guest(uuid) to authenticated;

create or replace function public.current_feature_college_id()
returns uuid language sql stable security definer set search_path = ''
as $function$
  select case
    when coalesce(((select auth.jwt())->>'is_anonymous')::boolean, false)
      then (select s.college_id from public.anon_chat_guest_sessions s
            where s.user_id = (select auth.uid())
              and s.expires_at > pg_catalog.now())
    else coalesce(
      (select p.college_id from public.profiles p
       where p.user_id = (select auth.uid()) and p.is_active = true limit 1),
      (select m.college_id from public.campus_members m
       where m.user_id = (select auth.uid()) limit 1)
    )
  end;
$function$;
revoke all on function public.current_feature_college_id() from public, anon;
grant execute on function public.current_feature_college_id() to authenticated;

-- Keep the AAL2, active-Super-Admin moderation path usable across colleges.
-- The existing feature-gate policies are restrictive, so the moderator bypass
-- must be present there as well as in the row-scope policies below.
drop policy if exists feature_gate_chat_messages on public.chat_messages;
create policy feature_gate_chat_messages on public.chat_messages as restrictive for all to authenticated
using (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator())
with check (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator());
drop policy if exists feature_gate_chat_private_conversations on public.chat_private_conversations;
create policy feature_gate_chat_private_conversations on public.chat_private_conversations as restrictive for all to authenticated
using (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator())
with check (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator());
drop policy if exists feature_gate_chat_private_messages on public.chat_private_messages;
create policy feature_gate_chat_private_messages on public.chat_private_messages as restrictive for all to authenticated
using (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator())
with check (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator());
drop policy if exists feature_gate_chat_reports on public.chat_reports;
create policy feature_gate_chat_reports on public.chat_reports as restrictive for all to authenticated
using (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator())
with check (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator());
drop policy if exists feature_gate_chat_private_reports on public.chat_private_reports;
create policy feature_gate_chat_private_reports on public.chat_private_reports as restrictive for all to authenticated
using (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator())
with check (public.is_my_college_feature_enabled('anonchat') or public.is_chat_moderator());

create or replace function public.chat_identity_college_id(p_user_id uuid)
returns uuid language sql stable security definer set search_path = ''
as $function$
  select case
    when coalesce((select u.is_anonymous from auth.users u where u.id = p_user_id), false)
      then (select s.college_id from public.anon_chat_guest_sessions s
            where s.user_id = p_user_id and s.expires_at > pg_catalog.now())
    else coalesce(
      (select p.college_id from public.profiles p where p.user_id = p_user_id and p.is_active = true limit 1),
      (select m.college_id from public.campus_members m where m.user_id = p_user_id limit 1)
    )
  end;
$function$;
revoke all on function public.chat_identity_college_id(uuid) from public, anon, authenticated;

-- College ownership is server-derived. Legacy rows stay NULL unless a unique
-- authoritative account-to-college mapping exists; no cross-college guessing.
alter table public.chat_messages add column if not exists college_id uuid references public.colleges(id);
alter table public.chat_private_conversations add column if not exists college_id uuid references public.colleges(id);
alter table public.chat_private_messages add column if not exists college_id uuid references public.colleges(id);
alter table public.chat_match_queue add column if not exists college_id uuid references public.colleges(id);
alter table public.chat_community_posts add column if not exists college_id uuid references public.colleges(id);
alter table public.chat_community_comments add column if not exists college_id uuid references public.colleges(id);

update public.chat_messages m set college_id = public.chat_identity_college_id(m.user_id)
where m.college_id is null and public.chat_identity_college_id(m.user_id) is not null;
update public.chat_community_posts p set college_id = public.chat_identity_college_id(p.author_id)
where p.college_id is null and public.chat_identity_college_id(p.author_id) is not null;
update public.chat_community_comments c set college_id = p.college_id
from public.chat_community_posts p
where c.post_id = p.id and c.college_id is null and p.college_id is not null;
update public.chat_private_conversations c
set college_id = public.chat_identity_college_id(c.user_a)
where c.college_id is null
  and public.chat_identity_college_id(c.user_a) is not null
  and public.chat_identity_college_id(c.user_a) = public.chat_identity_college_id(c.user_b);
update public.chat_private_messages m set college_id = c.college_id
from public.chat_private_conversations c
where m.conversation_id = c.id and m.college_id is null and c.college_id is not null;
-- Queue entries are ephemeral; stale unscoped rows are discarded, never matched.
delete from public.chat_match_queue where college_id is null;

create or replace function public.hapn_assign_chat_college_scope()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare
  v_college uuid;
begin
  if tg_table_name = 'chat_messages' then
    v_college := public.current_feature_college_id();
    if v_college is null or (new.college_id is not null and new.college_id <> v_college) then
      raise exception 'A valid college-bound Anonymous Chat session is required' using errcode = '42501';
    end if;
    new.college_id := v_college;
  elsif tg_table_name = 'chat_community_posts' then
    v_college := public.current_feature_college_id();
    if v_college is null or (new.college_id is not null and new.college_id <> v_college) then
      raise exception 'A valid college-bound Anonymous Chat session is required' using errcode = '42501';
    end if;
    new.college_id := v_college;
  elsif tg_table_name = 'chat_community_comments' then
    select p.college_id into v_college
    from public.chat_community_posts p
    where p.id = new.post_id and p.deleted_at is null;
    if v_college is null or v_college is distinct from public.current_feature_college_id()
       or (new.college_id is not null and new.college_id <> v_college) then
      raise exception 'Community post belongs to another college or is unavailable' using errcode = '42501';
    end if;
    new.college_id := v_college;
  elsif tg_table_name = 'chat_match_queue' then
    v_college := public.current_feature_college_id();
    if v_college is null or (new.college_id is not null and new.college_id <> v_college) then
      raise exception 'A valid college-bound Anonymous Chat session is required' using errcode = '42501';
    end if;
    new.college_id := v_college;
  elsif tg_table_name = 'chat_private_conversations' then
    if new.college_id is null
       or public.chat_identity_college_id(new.user_a) is distinct from new.college_id
       or public.chat_identity_college_id(new.user_b) is distinct from new.college_id then
      raise exception 'Private chat participants must belong to the same active college' using errcode = '42501';
    end if;
  elsif tg_table_name = 'chat_private_messages' then
    select c.college_id into v_college
    from public.chat_private_conversations c
    where c.id = new.conversation_id and c.ended_at is null
      and (select auth.uid()) in (c.user_a, c.user_b)
      and public.chat_identity_college_id(c.user_a) = c.college_id
      and public.chat_identity_college_id(c.user_b) = c.college_id;
    if v_college is null or v_college is distinct from public.current_feature_college_id()
       or (new.college_id is not null and new.college_id <> v_college) then
      raise exception 'Private conversation belongs to another college or is unavailable' using errcode = '42501';
    end if;
    new.college_id := v_college;
  end if;
  return new;
end;
$function$;
revoke all on function public.hapn_assign_chat_college_scope() from public, anon, authenticated;

drop trigger if exists hapn_chat_messages_college_scope on public.chat_messages;
create trigger hapn_chat_messages_college_scope before insert or update of college_id, user_id
on public.chat_messages for each row execute function public.hapn_assign_chat_college_scope();
drop trigger if exists hapn_chat_community_posts_college_scope on public.chat_community_posts;
create trigger hapn_chat_community_posts_college_scope before insert or update of college_id, author_id
on public.chat_community_posts for each row execute function public.hapn_assign_chat_college_scope();
drop trigger if exists hapn_chat_community_comments_college_scope on public.chat_community_comments;
create trigger hapn_chat_community_comments_college_scope before insert or update of college_id, post_id
on public.chat_community_comments for each row execute function public.hapn_assign_chat_college_scope();
drop trigger if exists hapn_chat_match_queue_college_scope on public.chat_match_queue;
create trigger hapn_chat_match_queue_college_scope before insert or update of college_id, user_id
on public.chat_match_queue for each row execute function public.hapn_assign_chat_college_scope();
drop trigger if exists hapn_chat_private_conversations_college_scope on public.chat_private_conversations;
create trigger hapn_chat_private_conversations_college_scope before insert or update of college_id, user_a, user_b
on public.chat_private_conversations for each row execute function public.hapn_assign_chat_college_scope();
drop trigger if exists hapn_chat_private_messages_college_scope on public.chat_private_messages;
create trigger hapn_chat_private_messages_college_scope before insert or update of college_id, conversation_id
on public.chat_private_messages for each row execute function public.hapn_assign_chat_college_scope();

-- All chat data reads/writes are restricted to the server-resolved college.
do $policies$
declare t text;
begin
  foreach t in array array['chat_messages','chat_private_conversations','chat_private_messages',
    'chat_match_queue','chat_community_posts','chat_community_comments'] loop
    execute format('drop policy if exists hapn_chat_college_scope on public.%I', t);
    execute format(
      'create policy hapn_chat_college_scope on public.%I as restrictive for all to authenticated using (college_id = public.current_feature_college_id() or public.is_chat_moderator()) with check (college_id = public.current_feature_college_id() or public.is_chat_moderator())',
      t
    );
  end loop;
end
$policies$;

-- Reports are scoped through their parent message/conversation, not client-supplied college IDs.
drop policy if exists hapn_chat_report_college_scope on public.chat_reports;
create policy hapn_chat_report_college_scope on public.chat_reports as restrictive for all to authenticated
using (exists (select 1 from public.chat_messages m where m.id = chat_reports.message_id and (m.college_id = public.current_feature_college_id() or public.is_chat_moderator())))
with check (exists (select 1 from public.chat_messages m where m.id = chat_reports.message_id and (m.college_id = public.current_feature_college_id() or public.is_chat_moderator())));
drop policy if exists hapn_chat_private_report_college_scope on public.chat_private_reports;
create policy hapn_chat_private_report_college_scope on public.chat_private_reports as restrictive for all to authenticated
using (exists (select 1 from public.chat_private_messages m where m.id = chat_private_reports.message_id and (m.college_id = public.current_feature_college_id() or public.is_chat_moderator())))
with check (exists (select 1 from public.chat_private_messages m where m.id = chat_private_reports.message_id and (m.college_id = public.current_feature_college_id() or public.is_chat_moderator())));

-- Matchmaking is now explicitly college-local. Existing rate limits and block checks remain.
create or replace function public.chat_match_start(p_nickname text)
returns table(matched boolean, out_conversation_id uuid, out_partner_nickname text)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_college uuid := public.current_feature_college_id();
  v_nickname text;
  v_self public.chat_match_queue%rowtype;
  v_partner public.chat_match_queue%rowtype;
  v_conversation uuid;
  v_rate public.chat_match_rate_limits%rowtype;
  v_has_queue boolean := false;
begin
  if v_uid is null then
    raise exception 'Authenticated chat session required' using errcode = '42501';
  end if;
  if v_college is null or not public.is_college_feature_enabled('anonchat',v_college) then
    raise exception 'Anonymous Chat is currently disabled for your selected college' using errcode = '42501';
  end if;
  v_nickname := public.get_or_create_chat_nickname();
  perform pg_catalog.pg_advisory_xact_lock(784221);
  delete from public.chat_match_queue q
  where q.status = 'waiting'
    and (q.queued_at < pg_catalog.now() - interval '15 minutes'
      or public.chat_identity_college_id(q.user_id) is distinct from q.college_id);

  select q.* into v_self from public.chat_match_queue q
  where q.user_id = v_uid and q.college_id = v_college limit 1;
  v_has_queue := found;
  if v_has_queue and v_self.status = 'matched' and v_self.conversation_id is not null
     and exists (select 1 from public.chat_private_conversations c
                 where c.id = v_self.conversation_id and c.ended_at is null
                   and c.college_id = v_college) then
    return query select true, v_self.conversation_id,
      coalesce((select q2.nickname from public.chat_match_queue q2
                where q2.user_id = v_self.matched_user_id and q2.college_id = v_college),'CampusMate');
    return;
  end if;
  if v_has_queue and v_self.status = 'matched' then
    delete from public.chat_match_queue q where q.user_id = v_uid;
    v_has_queue := false;
  end if;

  if not v_has_queue then
    insert into public.chat_match_rate_limits(user_id,window_started_at,attempts,last_join_at)
    values(v_uid,pg_catalog.now(),0,null) on conflict(user_id) do nothing;
    select * into v_rate from public.chat_match_rate_limits where user_id=v_uid for update;
    if not v_rate.allow_immediate_next and v_rate.last_join_at is not null
       and v_rate.last_join_at > pg_catalog.now()-interval '15 seconds' then
      raise exception 'Please wait a few seconds before joining the queue again.' using errcode='P0001';
    end if;
    if v_rate.window_started_at > pg_catalog.now()-interval '10 minutes' and v_rate.attempts >= 8 then
      raise exception 'Too many matching attempts. Please try again later.' using errcode='P0001';
    end if;
    update public.chat_match_rate_limits
    set attempts=case when window_started_at <= pg_catalog.now()-interval '10 minutes' then 1 else attempts+1 end,
        window_started_at=case when window_started_at <= pg_catalog.now()-interval '10 minutes' then pg_catalog.now() else window_started_at end,
        last_join_at=pg_catalog.now(),allow_immediate_next=false
    where user_id=v_uid;
  end if;

  select q.* into v_partner from public.chat_match_queue q
  where q.status='waiting' and q.user_id<>v_uid and q.college_id=v_college
    and not exists(select 1 from public.chat_user_blocks b
      where (b.blocker_id=v_uid and b.blocked_id=q.user_id)
         or (b.blocker_id=q.user_id and b.blocked_id=v_uid))
  order by q.queued_at limit 1 for update skip locked;

  if not found then
    insert into public.chat_match_queue(user_id,nickname,status,queued_at,college_id)
    values(v_uid,v_nickname,'waiting',pg_catalog.now(),v_college)
    on conflict(user_id) do update set nickname=excluded.nickname,college_id=excluded.college_id
      where public.chat_match_queue.status='waiting';
    return query select false,null::uuid,null::text; return;
  end if;

  delete from public.chat_match_queue where user_id=v_uid;
  v_conversation:=pg_catalog.gen_random_uuid();
  insert into public.chat_private_conversations(id,user_a,user_b,college_id)
  values(v_conversation,v_partner.user_id,v_uid,v_college);
  update public.chat_match_queue set status='matched',conversation_id=v_conversation,matched_user_id=v_uid
  where user_id=v_partner.user_id and status='waiting' and college_id=v_college;
  if not found then
    delete from public.chat_private_conversations where id=v_conversation;
    insert into public.chat_match_queue(user_id,nickname,status,queued_at,college_id)
    values(v_uid,v_nickname,'waiting',pg_catalog.now(),v_college)
    on conflict(user_id) do update set nickname=excluded.nickname,status='waiting',
      conversation_id=null,matched_user_id=null,queued_at=excluded.queued_at,college_id=excluded.college_id;
    return query select false,null::uuid,null::text; return;
  end if;
  insert into public.chat_match_queue(user_id,nickname,status,conversation_id,matched_user_id,queued_at,college_id)
  values(v_uid,v_nickname,'matched',v_conversation,v_partner.user_id,pg_catalog.now(),v_college)
  on conflict(user_id) do update set nickname=excluded.nickname,status='matched',
    conversation_id=excluded.conversation_id,matched_user_id=excluded.matched_user_id,college_id=excluded.college_id;
  return query select true,v_conversation,v_partner.nickname;
end;
$function$;

revoke all on function public.chat_match_start(text) from public, anon;
grant execute on function public.chat_match_start(text) to authenticated;

-- The client can request expiry of its own queue; session expiry is enforced by the
-- current-college resolver. Do not cascade-delete chat evidence or Auth identities.
create or replace function public.expire_my_anon_chat_guest_session()
returns void language plpgsql security definer set search_path = ''
as $function$
begin
  if auth.uid() is null or not coalesce(((select auth.jwt())->>'is_anonymous')::boolean,false) then
    raise exception 'Anonymous guest Auth session required' using errcode='42501';
  end if;
  delete from public.chat_match_queue where user_id=(select auth.uid());
  update public.chat_private_conversations
    set ended_at=pg_catalog.now()
    where ended_at is null and (select auth.uid()) in (user_a,user_b);
  update public.anon_chat_guest_sessions
    set expires_at=pg_catalog.now()
    where user_id=(select auth.uid());
end;
$function$;
revoke all on function public.expire_my_anon_chat_guest_session() from public, anon;
grant execute on function public.expire_my_anon_chat_guest_session() to authenticated;

commit;
