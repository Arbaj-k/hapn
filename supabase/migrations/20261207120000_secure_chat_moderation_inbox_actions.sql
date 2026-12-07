-- Forward-safe chat moderation actions through the central Hapn Inbox.
-- Keeps raw chat/report tables participant/reporter scoped. A Super Admin may
-- hide only the message referenced by a routed chat report, never browse history.
begin;

do $preflight$
begin
  if to_regclass('public.profiles') is null
     or to_regclass('public.hapn_inbox') is null
     or to_regclass('public.chat_messages') is null
     or to_regclass('public.chat_reports') is null
     or to_regclass('public.chat_private_messages') is null
     or to_regclass('public.chat_private_reports') is null
     or to_regprocedure('public.is_real_campus_user()') is null
     or to_regclass('auth.sessions') is null then
    raise exception 'Required Hapn moderation objects are missing; aborting';
  end if;
end
$preflight$;

create or replace function public.is_chat_moderator()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select public.is_real_campus_user()
    and coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
    and exists (
      select 1 from public.profiles p
      where p.user_id = (select auth.uid())
        and p.role = 'super_admin'
        and p.is_active is true
    )
    and exists (
      select 1 from auth.sessions s
      where s.user_id = (select auth.uid())
        and s.id = nullif((select auth.jwt() ->> 'session_id'), '')::uuid
        and s.aal::text = 'aal2'
        and (s.not_after is null or s.not_after > pg_catalog.now())
    );
$function$;

revoke all on function public.is_chat_moderator() from public, anon;
grant execute on function public.is_chat_moderator() to authenticated;

-- Replace the previous broad Super Admin branch with the live-session/AAL2
-- moderator predicate. College Admins retain only their non-chat college scope.
drop policy if exists "Hapn admins read routed inbox" on public.hapn_inbox;
create policy "Hapn admins read routed inbox"
  on public.hapn_inbox for select to authenticated
  using (
    public.is_chat_moderator()
    or (
      coalesce(source_type, '') <> all (array['chat_report','private_chat_report'])
      and public.is_college_admin()
      and college_id = public.current_college_id()
    )
  );

drop policy if exists "Hapn admins update routed inbox" on public.hapn_inbox;
create policy "Hapn admins update routed inbox"
  on public.hapn_inbox for update to authenticated
  using (
    public.is_chat_moderator()
    or (
      coalesce(source_type, '') <> all (array['chat_report','private_chat_report'])
      and public.is_college_admin()
      and college_id = public.current_college_id()
    )
  )
  with check (
    public.is_chat_moderator()
    or (
      coalesce(source_type, '') <> all (array['chat_report','private_chat_report'])
      and public.is_college_admin()
      and college_id = public.current_college_id()
    )
  );

create table if not exists public.chat_moderation_audit (
  id bigint generated always as identity primary key,
  actor_id uuid,
  actor_role text not null default 'unknown',
  event_type text not null check (event_type in (
    'public_report_status_changed',
    'private_report_status_changed',
    'public_message_hidden',
    'private_message_hidden'
  )),
  report_id uuid,
  message_id uuid,
  conversation_id uuid,
  old_status text,
  new_status text,
  old_deleted_at timestamptz,
  new_deleted_at timestamptz,
  occurred_at timestamptz not null default now()
);

create index if not exists chat_moderation_audit_occurred_at_idx
  on public.chat_moderation_audit (occurred_at desc);
create index if not exists chat_moderation_audit_actor_idx
  on public.chat_moderation_audit (actor_id, occurred_at desc);
create index if not exists chat_moderation_audit_report_idx
  on public.chat_moderation_audit (report_id, occurred_at desc);

alter table public.chat_moderation_audit enable row level security;
revoke all on table public.chat_moderation_audit from public, anon, authenticated;
grant select on table public.chat_moderation_audit to authenticated;
drop policy if exists "Chat moderators read moderation audit" on public.chat_moderation_audit;
create policy "Chat moderators read moderation audit"
  on public.chat_moderation_audit for select to authenticated
  using (public.is_chat_moderator());

create or replace function public.hapn_audit_chat_report_moderation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor_role text;
begin
  if old.status is distinct from new.status then
    v_actor_role := case
      when auth.uid() is null then coalesce(nullif(pg_catalog.current_setting('request.jwt.claim.role', true), ''), 'system')
      when exists (
        select 1 from public.profiles p
        where p.user_id = auth.uid() and p.role = 'super_admin' and p.is_active is true
      ) then 'super_admin'
      else 'authenticated_user'
    end;
    insert into public.chat_moderation_audit
      (actor_id,actor_role,event_type,report_id,message_id,old_status,new_status)
    values
      (auth.uid(),v_actor_role,
       case when tg_table_name = 'chat_reports'
         then 'public_report_status_changed'
         else 'private_report_status_changed' end,
       new.id,new.message_id,old.status,new.status);
  end if;
  return new;
end
$function$;

create or replace function public.hapn_audit_chat_message_moderation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor_role text;
  v_conversation_id uuid;
begin
  if old.deleted_at is distinct from new.deleted_at and new.deleted_at is not null then
    v_actor_role := case
      when auth.uid() is null then coalesce(nullif(pg_catalog.current_setting('request.jwt.claim.role', true), ''), 'system')
      when exists (
        select 1 from public.profiles p
        where p.user_id = auth.uid() and p.role = 'super_admin' and p.is_active is true
      ) then 'super_admin'
      else 'authenticated_user'
    end;
    if tg_table_name = 'chat_private_messages' then
      v_conversation_id := new.conversation_id;
    end if;
    insert into public.chat_moderation_audit
      (actor_id,actor_role,event_type,message_id,conversation_id,old_deleted_at,new_deleted_at)
    values
      (auth.uid(),v_actor_role,
       case when tg_table_name = 'chat_messages'
         then 'public_message_hidden'
         else 'private_message_hidden' end,
       new.id,v_conversation_id,old.deleted_at,new.deleted_at);
  end if;
  return new;
end
$function$;

revoke all on function public.hapn_audit_chat_report_moderation() from public, anon, authenticated;
revoke all on function public.hapn_audit_chat_message_moderation() from public, anon, authenticated;

drop trigger if exists hapn_audit_public_chat_report_status on public.chat_reports;
create trigger hapn_audit_public_chat_report_status
after update of status on public.chat_reports
for each row execute function public.hapn_audit_chat_report_moderation();
drop trigger if exists hapn_audit_private_chat_report_status on public.chat_private_reports;
create trigger hapn_audit_private_chat_report_status
after update of status on public.chat_private_reports
for each row execute function public.hapn_audit_chat_report_moderation();
drop trigger if exists hapn_audit_public_chat_message_hidden on public.chat_messages;
create trigger hapn_audit_public_chat_message_hidden
after update of deleted_at on public.chat_messages
for each row execute function public.hapn_audit_chat_message_moderation();
drop trigger if exists hapn_audit_private_chat_message_hidden on public.chat_private_messages;
create trigger hapn_audit_private_chat_message_hidden
after update of deleted_at on public.chat_private_messages
for each row execute function public.hapn_audit_chat_message_moderation();

create or replace function public.hide_reported_chat_message(p_inbox_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_source_type text;
  v_source_id uuid;
  v_message_id uuid;
  v_updated integer;
begin
  if not public.is_chat_moderator() then
    raise exception 'Active Super Admin with a valid AAL2 session required';
  end if;

  select i.source_type, i.source_id
    into v_source_type, v_source_id
  from public.hapn_inbox i
  where i.id = p_inbox_id;

  if not found or v_source_id is null then
    raise exception 'Routed chat report not found';
  end if;

  if v_source_type = 'chat_report' then
    select r.message_id into v_message_id
    from public.chat_reports r where r.id = v_source_id;
    if v_message_id is null then raise exception 'Reported public message not found'; end if;
    update public.chat_messages
      set deleted_at = coalesce(deleted_at, pg_catalog.now())
      where id = v_message_id;
  elsif v_source_type = 'private_chat_report' then
    select r.message_id into v_message_id
    from public.chat_private_reports r where r.id = v_source_id;
    if v_message_id is null then raise exception 'Reported private message not found'; end if;
    update public.chat_private_messages
      set deleted_at = coalesce(deleted_at, pg_catalog.now())
      where id = v_message_id;
  else
    raise exception 'Inbox item is not a chat report';
  end if;

  get diagnostics v_updated = row_count;
  if v_updated <> 1 then raise exception 'Reported message could not be hidden'; end if;
  return true;
end
$function$;

revoke all on function public.hide_reported_chat_message(uuid) from public, anon;
grant execute on function public.hide_reported_chat_message(uuid) to authenticated;

create or replace function public.hapn_prevent_chat_moderation_audit_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  raise exception 'chat_moderation_audit is append-only';
end
$function$;
revoke all on function public.hapn_prevent_chat_moderation_audit_mutation() from public, anon, authenticated;
drop trigger if exists hapn_chat_moderation_audit_no_update on public.chat_moderation_audit;
create trigger hapn_chat_moderation_audit_no_update
before update or delete on public.chat_moderation_audit
for each row execute function public.hapn_prevent_chat_moderation_audit_mutation();
drop trigger if exists hapn_chat_moderation_audit_no_truncate on public.chat_moderation_audit;
create trigger hapn_chat_moderation_audit_no_truncate
before truncate on public.chat_moderation_audit
for each statement execute function public.hapn_prevent_chat_moderation_audit_mutation();

commit;
