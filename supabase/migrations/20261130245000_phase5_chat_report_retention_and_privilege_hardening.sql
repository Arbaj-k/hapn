-- Forward-only Phase 5 chat report retention and privilege hardening.
-- Preserve report evidence through account/message deletion, protect the append-only
-- moderation audit, and keep matchmaking queue references consistent.
begin;

do $preflight$
begin
  if to_regclass('public.chat_reports') is null
     or to_regclass('public.chat_messages') is null
     or to_regclass('public.chat_private_reports') is null
     or to_regclass('public.chat_private_messages') is null
     or to_regclass('public.chat_private_conversations') is null
     or to_regclass('public.chat_match_queue') is null
     or to_regclass('public.chat_moderation_audit') is null then
    raise exception 'Required chat tables are missing; apply the preceding chat and moderation migrations first';
  end if;

  if exists (
    select 1
    from public.chat_match_queue q
    where q.conversation_id is not null
      and not exists (
        select 1 from public.chat_private_conversations c
        where c.id = q.conversation_id
      )
  ) then
    raise exception 'Stale chat_match_queue conversation references exist; inspect them before adding the cascade constraint';
  end if;
end
$preflight$;

-- Keep report records after the reporting account is deleted. The UUID is retained
-- as historical evidence, without a live auth.users dependency.
alter table public.chat_reports alter column reporter_id drop not null;
alter table public.chat_reports drop constraint if exists chat_reports_reporter_id_fkey;
alter table public.chat_reports
  add constraint chat_reports_reporter_id_fkey
  foreign key (reporter_id) references auth.users(id) on delete set null;

alter table public.chat_private_reports alter column reporter_id drop not null;
alter table public.chat_private_reports drop constraint if exists chat_private_reports_reporter_id_fkey;
alter table public.chat_private_reports
  add constraint chat_private_reports_reporter_id_fkey
  foreign key (reporter_id) references auth.users(id) on delete set null;

-- Keep report evidence if a message or its conversation is removed.
alter table public.chat_reports
  add column if not exists message_snapshot text,
  add column if not exists message_created_at timestamptz;
alter table public.chat_reports alter column message_id drop not null;
alter table public.chat_reports drop constraint if exists chat_reports_message_id_fkey;
alter table public.chat_reports
  add constraint chat_reports_message_id_fkey
  foreign key (message_id) references public.chat_messages(id) on delete set null;

alter table public.chat_private_reports
  add column if not exists message_snapshot text,
  add column if not exists message_created_at timestamptz;
alter table public.chat_private_reports alter column message_id drop not null;
alter table public.chat_private_reports drop constraint if exists chat_private_reports_message_id_fkey;
alter table public.chat_private_reports
  add constraint chat_private_reports_message_id_fkey
  foreign key (message_id) references public.chat_private_messages(id) on delete set null;

create or replace function public.hapn_snapshot_public_chat_report_before_message_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  update public.chat_reports r
     set message_snapshot = pg_catalog.left(old.body, 3000),
         message_created_at = old.created_at
   where r.message_id = old.id
     and r.message_snapshot is null;
  return old;
end
$function$;

revoke all on function public.hapn_snapshot_public_chat_report_before_message_delete() from public, anon, authenticated;
drop trigger if exists hapn_snapshot_public_chat_report_before_message_delete_trigger on public.chat_messages;
create trigger hapn_snapshot_public_chat_report_before_message_delete_trigger
before delete on public.chat_messages
for each row execute function public.hapn_snapshot_public_chat_report_before_message_delete();

create or replace function public.hapn_snapshot_private_chat_report_before_message_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  update public.chat_private_reports r
     set message_snapshot = pg_catalog.left(old.body, 3000),
         message_created_at = old.created_at
   where r.message_id = old.id
     and r.message_snapshot is null;
  return old;
end
$function$;

revoke all on function public.hapn_snapshot_private_chat_report_before_message_delete() from public, anon, authenticated;
drop trigger if exists hapn_snapshot_private_chat_report_before_message_delete_trigger on public.chat_private_messages;
create trigger hapn_snapshot_private_chat_report_before_message_delete_trigger
before delete on public.chat_private_messages
for each row execute function public.hapn_snapshot_private_chat_report_before_message_delete();

-- The append-only audit cannot have ON DELETE SET NULL on actor_id: deleting an
-- account would UPDATE the audit row and be rejected by its immutability trigger.
alter table public.chat_moderation_audit
  add column if not exists actor_role text not null default 'unknown',
  add column if not exists conversation_id uuid;
alter table public.chat_moderation_audit
  drop constraint if exists chat_moderation_audit_actor_id_fkey;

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
      (actor_id, actor_role, event_type, report_id, message_id, old_status, new_status)
    values
      (auth.uid(), v_actor_role,
       case when tg_table_name = 'chat_reports'
         then 'public_report_status_changed'
         else 'private_report_status_changed' end,
       new.id, new.message_id, old.status, new.status);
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
      (actor_id, actor_role, event_type, message_id, conversation_id, old_deleted_at, new_deleted_at)
    values
      (auth.uid(), v_actor_role,
       case when tg_table_name = 'chat_messages'
         then 'public_message_hidden'
         else 'private_message_hidden' end,
       new.id, v_conversation_id, old.deleted_at, new.deleted_at);
  end if;
  return new;
end
$function$;

revoke all on function public.hapn_audit_chat_report_moderation() from public, anon, authenticated;
revoke all on function public.hapn_audit_chat_message_moderation() from public, anon, authenticated;

-- The Inbox remains the only moderation interface. Browser roles can create
-- reports/messages and read their allowed rows, but cannot rewrite/delete them.
revoke update, delete, truncate
  on table public.chat_messages, public.chat_reports,
           public.chat_private_messages, public.chat_private_reports,
           public.chat_private_conversations
  from public, anon, authenticated;

-- Conversation and queue lifecycle changes are performed by trusted SECURITY
-- DEFINER RPCs (chat_match_start/chat_match_leave/block trigger), not direct REST writes.
revoke insert, update, delete, truncate
  on table public.chat_match_queue
  from public, anon, authenticated;

-- TRUNCATE bypasses row-level triggers and report-evidence snapshots.
revoke truncate
  on table public.chat_messages, public.chat_reports,
       public.chat_private_messages, public.chat_private_reports,
       public.chat_private_conversations, public.chat_match_queue
  from service_role;

-- Only the trigger owner may append audit rows. API/service roles cannot mutate
-- or truncate the audit log; authenticated Super Admin reads remain RLS-scoped.
revoke insert, update, delete, truncate, references, trigger
  on table public.chat_moderation_audit
  from public, anon, authenticated, service_role;
grant select on table public.chat_moderation_audit to authenticated;

-- Do not silently delete stale queue rows. The preflight above aborts if any exist.
do $queue_fk$
declare
  v_delete_action "char";
begin
  select c.confdeltype into v_delete_action
  from pg_catalog.pg_constraint c
  where c.conrelid = 'public.chat_match_queue'::regclass
    and c.conname = 'chat_match_queue_conversation_id_fkey';

  if not found then
    alter table public.chat_match_queue
      add constraint chat_match_queue_conversation_id_fkey
      foreign key (conversation_id)
      references public.chat_private_conversations(id)
      on delete cascade
      not valid;
  elsif v_delete_action <> 'c' then
    raise exception 'chat_match_queue_conversation_id_fkey exists with an unexpected delete action';
  end if;
end
$queue_fk$;

alter table public.chat_match_queue
  validate constraint chat_match_queue_conversation_id_fkey;

commit;
