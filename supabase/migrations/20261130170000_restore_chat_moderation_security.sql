-- Restore production chat moderation authorization and its append-only audit trail.
-- Global chat moderation is restricted to active platform Super Admins.
-- College Admins and legacy public.admins rows do not grant global moderation.
-- Version is intentionally newer than the production migration history inspected
-- on 2026-11-30 (latest recorded version: 20261130071303).
begin;

do $preflight$
begin
  if to_regclass('public.profiles') is null
     or to_regclass('public.chat_messages') is null
     or to_regclass('public.chat_reports') is null
     or to_regclass('public.chat_private_conversations') is null
     or to_regclass('public.chat_private_messages') is null
     or to_regclass('public.chat_private_reports') is null then
    raise exception 'Required Hapn chat moderation tables are missing; aborting migration';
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
      select 1
      from public.profiles p
      where p.user_id = (select auth.uid())
        and p.role = 'super_admin'
        and p.is_active = true
    )
    and exists (
      select 1
      from auth.sessions s
      where s.user_id = (select auth.uid())
        and s.id = nullif((select auth.jwt() ->> 'session_id'), '')::uuid
    );
$function$;

revoke all on function public.is_chat_moderator() from public, anon;
grant execute on function public.is_chat_moderator() to authenticated;

-- Chat history and raw report tables stay private. The central Hapn Inbox
-- carries only the reported-message snapshot to the appropriate college admin.
-- Do not restore global moderator access to chat_messages, chat_reports,
-- private conversations, private messages, or private report rows.
drop policy if exists "Admins moderate chat messages" on public.chat_messages;
drop policy if exists "chat_admin_read_messages" on public.chat_messages;
drop policy if exists "Chat moderators update messages" on public.chat_messages;
drop policy if exists "Chat moderators read messages" on public.chat_messages;

drop policy if exists "Admins review chat reports" on public.chat_reports;
drop policy if exists "Admins update chat reports" on public.chat_reports;
drop policy if exists "Chat moderators review reports" on public.chat_reports;
drop policy if exists "Chat moderators update reports" on public.chat_reports;

drop policy if exists "chat_private_participant_read" on public.chat_private_conversations;
drop policy if exists "Private participants and chat moderators read conversations" on public.chat_private_conversations;
create policy chat_private_participant_read
on public.chat_private_conversations for select to authenticated
using ((select auth.uid()) = user_a or (select auth.uid()) = user_b);

drop policy if exists "chat_private_messages_admin_update" on public.chat_private_messages;
drop policy if exists "Chat moderators update private messages" on public.chat_private_messages;
drop policy if exists "chat_private_messages_participant_read" on public.chat_private_messages;
drop policy if exists "Private participants and chat moderators read messages" on public.chat_private_messages;
create policy chat_private_messages_participant_read
on public.chat_private_messages for select to authenticated
using (
  deleted_at is null
  and exists (
    select 1
    from public.chat_private_conversations c
    where c.id = chat_private_messages.conversation_id
      and ((select auth.uid()) = c.user_a or (select auth.uid()) = c.user_b)
  )
);

drop policy if exists "chat_private_reports_own_or_admin_read" on public.chat_private_reports;
drop policy if exists "Reporters and chat moderators read private reports" on public.chat_private_reports;
drop policy if exists "Chat moderators update private reports" on public.chat_private_reports;
drop policy if exists "chat_private_reports_own_read" on public.chat_private_reports;
create policy chat_private_reports_own_read
on public.chat_private_reports for select to authenticated
using (reporter_id = (select auth.uid()));

-- Append-only audit trail; message contents and reporter contact details are not copied.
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
  on public.chat_moderation_audit
  for select to authenticated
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
    else
      v_conversation_id := null;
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

commit;
