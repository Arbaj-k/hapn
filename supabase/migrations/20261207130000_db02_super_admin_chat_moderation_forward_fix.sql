-- DB-02 forward fix: restore narrowly scoped Super Admin chat moderation.
-- New version is intentionally later than the production ledger inspected on 2026-12-07.
-- This migration does not grant access to unreported chat history or participant conversations.
begin;

do $preflight$
begin
  if to_regclass('public.profiles') is null
     or to_regclass('public.chat_messages') is null
     or to_regclass('public.chat_reports') is null
     or to_regclass('public.chat_private_conversations') is null
     or to_regclass('public.chat_private_messages') is null
     or to_regclass('public.chat_private_reports') is null
     or to_regprocedure('public.is_real_campus_user()') is null then
    raise exception 'DB-02 prerequisite missing; aborting moderation forward migration';
  end if;
  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='chat_moderation_audit'
  ) then
    raise exception 'chat_moderation_audit already exists; reconcile its definition before applying';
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
  select coalesce(public.is_real_campus_user(), false)
    and coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
    and nullif((select auth.jwt() ->> 'session_id'), '') is not null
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
    );
$function$;

revoke all on function public.is_chat_moderator() from public, anon;
grant execute on function public.is_chat_moderator() to authenticated;

-- Moderator may inspect only messages attached to a report; no general chat-history access.
drop policy if exists db02_moderator_read_reported_public_messages on public.chat_messages;
create policy db02_moderator_read_reported_public_messages
on public.chat_messages for select to authenticated
using (
  public.is_chat_moderator()
  and exists (select 1 from public.chat_reports r where r.message_id = chat_messages.id)
);

drop policy if exists db02_moderator_hide_reported_public_messages on public.chat_messages;
create policy db02_moderator_hide_reported_public_messages
on public.chat_messages for update to authenticated
using (
  public.is_chat_moderator()
  and exists (select 1 from public.chat_reports r where r.message_id = chat_messages.id)
)
with check (
  public.is_chat_moderator()
  and exists (select 1 from public.chat_reports r where r.message_id = chat_messages.id)
);

drop policy if exists db02_moderator_read_public_reports on public.chat_reports;
create policy db02_moderator_read_public_reports
on public.chat_reports for select to authenticated
using (public.is_chat_moderator());

drop policy if exists db02_moderator_update_public_reports on public.chat_reports;
create policy db02_moderator_update_public_reports
on public.chat_reports for update to authenticated
using (public.is_chat_moderator())
with check (public.is_chat_moderator());

-- Private evidence is visible only when a participant has reported that exact message.
drop policy if exists db02_moderator_read_reported_private_messages on public.chat_private_messages;
create policy db02_moderator_read_reported_private_messages
on public.chat_private_messages for select to authenticated
using (
  public.is_chat_moderator()
  and exists (select 1 from public.chat_private_reports r where r.message_id = chat_private_messages.id)
);

drop policy if exists db02_moderator_hide_reported_private_messages on public.chat_private_messages;
create policy db02_moderator_hide_reported_private_messages
on public.chat_private_messages for update to authenticated
using (
  public.is_chat_moderator()
  and exists (select 1 from public.chat_private_reports r where r.message_id = chat_private_messages.id)
)
with check (
  public.is_chat_moderator()
  and exists (select 1 from public.chat_private_reports r where r.message_id = chat_private_messages.id)
);

drop policy if exists db02_moderator_read_private_reports on public.chat_private_reports;
create policy db02_moderator_read_private_reports
on public.chat_private_reports for select to authenticated
using (public.is_chat_moderator());

drop policy if exists db02_moderator_update_private_reports on public.chat_private_reports;
create policy db02_moderator_update_private_reports
on public.chat_private_reports for update to authenticated
using (public.is_chat_moderator())
with check (public.is_chat_moderator());

create table public.chat_moderation_audit (
  id bigint generated always as identity primary key,
  actor_id uuid,
  actor_role text not null,
  event_type text not null check (event_type in (
    'public_report_status_changed','private_report_status_changed',
    'public_message_hidden','private_message_hidden'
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
create index chat_moderation_audit_occurred_at_idx
  on public.chat_moderation_audit (occurred_at desc);
create index chat_moderation_audit_actor_idx
  on public.chat_moderation_audit (actor_id, occurred_at desc);

alter table public.chat_moderation_audit enable row level security;
revoke all on table public.chat_moderation_audit from public, anon, authenticated;
grant select on table public.chat_moderation_audit to authenticated;
create policy db02_moderator_read_audit on public.chat_moderation_audit
for select to authenticated using (public.is_chat_moderator());

create or replace function public.db02_audit_chat_moderation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_role text;
  v_conversation_id uuid;
begin
  select case
    when exists (select 1 from public.profiles p
      where p.user_id = auth.uid() and p.role='super_admin' and p.is_active is true)
    then 'super_admin'
    when auth.uid() is null then 'system'
    else 'authenticated_user'
  end into v_role;

  if tg_table_name in ('chat_reports','chat_private_reports') then
    if old.status is distinct from new.status then
      insert into public.chat_moderation_audit
        (actor_id,actor_role,event_type,report_id,message_id,old_status,new_status)
      values (auth.uid(),v_role,
        case when tg_table_name='chat_reports'
          then 'public_report_status_changed' else 'private_report_status_changed' end,
        new.id,new.message_id,old.status,new.status);
    end if;
  elsif old.deleted_at is distinct from new.deleted_at and new.deleted_at is not null then
    if tg_table_name='chat_private_messages' then
      v_conversation_id := new.conversation_id;
    end if;
    insert into public.chat_moderation_audit
      (actor_id,actor_role,event_type,message_id,conversation_id,old_deleted_at,new_deleted_at)
    values (auth.uid(),v_role,
      case when tg_table_name='chat_messages'
        then 'public_message_hidden' else 'private_message_hidden' end,
      new.id,v_conversation_id,old.deleted_at,new.deleted_at);
  end if;
  return new;
end
$function$;
revoke all on function public.db02_audit_chat_moderation() from public, anon, authenticated;

create trigger db02_audit_public_report_status
after update of status on public.chat_reports
for each row execute function public.db02_audit_chat_moderation();
create trigger db02_audit_private_report_status
after update of status on public.chat_private_reports
for each row execute function public.db02_audit_chat_moderation();
create trigger db02_audit_public_message_hidden
after update of deleted_at on public.chat_messages
for each row execute function public.db02_audit_chat_moderation();
create trigger db02_audit_private_message_hidden
after update of deleted_at on public.chat_private_messages
for each row execute function public.db02_audit_chat_moderation();

create or replace function public.db02_prevent_audit_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  raise exception 'chat_moderation_audit is append-only';
end
$function$;
revoke all on function public.db02_prevent_audit_mutation() from public, anon, authenticated;
create trigger db02_audit_no_update_delete
before update or delete on public.chat_moderation_audit
for each row execute function public.db02_prevent_audit_mutation();

commit;
