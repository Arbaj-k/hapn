\set ON_ERROR_STOP on

-- Continue the chat moderation fixture after tests/chat-moderation-postgres-runtime.sql.
-- Add the production FK behavior that the original fixture intentionally omitted.
insert into public.profiles(user_id,role,is_active)
values ('11111111-1111-4111-8111-111111111111','super_admin',true)
on conflict (user_id) do update set role='super_admin',is_active=true;

insert into auth.sessions(id,user_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111')
on conflict (id) do nothing;

alter table public.chat_messages add column user_id uuid;
alter table public.chat_messages add column created_at timestamptz not null default now();
update public.chat_messages set user_id='44444444-4444-4444-8444-444444444444'
where id='aaaaaaaa-0000-4000-8000-000000000001';
alter table public.chat_messages
  add constraint chat_messages_user_id_fkey
  foreign key (user_id) references auth.users(id) on delete cascade;

alter table public.chat_private_conversations
  add constraint chat_private_conversations_user_a_fkey
  foreign key (user_a) references auth.users(id) on delete cascade;
alter table public.chat_private_conversations
  add constraint chat_private_conversations_user_b_fkey
  foreign key (user_b) references auth.users(id) on delete cascade;

alter table public.chat_private_messages add column created_at timestamptz not null default now();
alter table public.chat_private_messages
  add constraint chat_private_messages_conversation_id_fkey
  foreign key (conversation_id) references public.chat_private_conversations(id) on delete cascade;
alter table public.chat_private_messages
  add constraint chat_private_messages_sender_id_fkey
  foreign key (sender_id) references auth.users(id) on delete cascade;

alter table public.chat_reports
  add constraint chat_reports_reporter_id_fkey
  foreign key (reporter_id) references auth.users(id) on delete cascade;
alter table public.chat_reports
  add constraint chat_reports_message_id_fkey
  foreign key (message_id) references public.chat_messages(id) on delete cascade;
alter table public.chat_private_reports
  add constraint chat_private_reports_reporter_id_fkey
  foreign key (reporter_id) references auth.users(id) on delete cascade;
alter table public.chat_private_reports
  add constraint chat_private_reports_message_id_fkey
  foreign key (message_id) references public.chat_private_messages(id) on delete cascade;

create table public.chat_match_queue (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null,
  status text not null,
  conversation_id uuid,
  queued_at timestamptz not null default now(),
  matched_user_id uuid references auth.users(id) on delete set null
);
grant select, insert, update, delete on public.chat_match_queue to authenticated;
insert into public.chat_match_queue(user_id,nickname,status,conversation_id,matched_user_id)
values ('22222222-2222-4222-8222-222222222222','BravoUser','matched',
        'bbbbbbbb-0000-4000-8000-000000000001',
        '44444444-4444-4444-8444-444444444444');

-- Reproduce the legacy audit schema from the earlier migration: deleting an actor
-- would attempt ON DELETE SET NULL, which the append-only trigger rejects.
do $legacy_audit_fk$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.chat_moderation_audit'::regclass
      and conname = 'chat_moderation_audit_actor_id_fkey'
  ) then
    alter table public.chat_moderation_audit
      add constraint chat_moderation_audit_actor_id_fkey
      foreign key (actor_id) references auth.users(id) on delete set null;
  end if;
end
$legacy_audit_fk$;

\i supabase/migrations/20261130245000_phase5_chat_report_retention_and_privilege_hardening.sql

-- Browser roles can still send/read according to RLS, but cannot rewrite or
-- delete source evidence or truncate tables to bypass RLS and retention triggers.
do $privilege_assert$
declare
  t text;
begin
  foreach t in array array[
    'public.chat_messages','public.chat_reports','public.chat_private_messages',
    'public.chat_private_reports','public.chat_private_conversations'
  ] loop
    if has_table_privilege('authenticated',t,'UPDATE')
       or has_table_privilege('authenticated',t,'DELETE')
       or has_table_privilege('authenticated',t,'TRUNCATE') then
      raise exception 'FAIL: authenticated retains a destructive privilege on %',t;
    end if;
  end loop;

  if not has_table_privilege('authenticated','public.chat_messages','INSERT')
     or not has_table_privilege('authenticated','public.chat_reports','INSERT')
     or not has_table_privilege('authenticated','public.chat_private_messages','INSERT')
     or not has_table_privilege('authenticated','public.chat_private_reports','INSERT') then
    raise exception 'FAIL: student message/report submission privileges were removed';
  end if;

  if has_table_privilege('authenticated','public.chat_match_queue','INSERT')
     or has_table_privilege('authenticated','public.chat_match_queue','UPDATE')
     or has_table_privilege('authenticated','public.chat_match_queue','DELETE')
     or has_table_privilege('authenticated','public.chat_match_queue','TRUNCATE') then
    raise exception 'FAIL: browser role can mutate matchmaking queue directly';
  end if;

  if has_table_privilege('service_role','public.chat_moderation_audit','INSERT')
     or has_table_privilege('service_role','public.chat_moderation_audit','UPDATE')
     or has_table_privilege('service_role','public.chat_moderation_audit','DELETE')
     or has_table_privilege('service_role','public.chat_moderation_audit','TRUNCATE') then
    raise exception 'FAIL: service_role can mutate or truncate the audit log';
  end if;

  if exists (
    select 1 from pg_constraint
    where conrelid='public.chat_moderation_audit'::regclass
      and conname='chat_moderation_audit_actor_id_fkey'
  ) then
    raise exception 'FAIL: audit actor FK can block account deletion';
  end if;
end
$privilege_assert$;

-- The audit functions now label privileged actors and retain private conversation context.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims',
  '{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal2","session_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","is_anonymous":false}',false);
update public.chat_private_reports set status='reviewed'
where id='bbbbbbbb-0000-4000-8000-000000000003';
update public.chat_private_messages set deleted_at=now()
where id='bbbbbbbb-0000-4000-8000-000000000002';

do $audit_context_assert$
begin
  if not exists (
    select 1 from public.chat_moderation_audit
    where actor_id='11111111-1111-4111-8111-111111111111'
      and actor_role='super_admin'
      and event_type='private_message_hidden'
      and conversation_id='bbbbbbbb-0000-4000-8000-000000000001'
  ) then
    raise exception 'FAIL: private moderation audit did not preserve actor role/conversation context';
  end if;
end
$audit_context_assert$;

-- Deleting a reporting account cascades its messages/conversation, but leaves both
-- report records, their snapshots and their historical actor references intact.
delete from auth.users where id='44444444-4444-4444-8444-444444444444';

do $retention_assert$
begin
  if not exists (
    select 1 from public.chat_reports
    where id='aaaaaaaa-0000-4000-8000-000000000002'
      and reporter_id is null and message_id is null
      and message_snapshot='public evidence'
      and message_created_at is not null
  ) then
    raise exception 'FAIL: public report evidence was lost during account deletion';
  end if;

  if not exists (
    select 1 from public.chat_private_reports
    where id='bbbbbbbb-0000-4000-8000-000000000003'
      and reporter_id is null and message_id is null
      and message_snapshot='private evidence'
      and message_created_at is not null
  ) then
    raise exception 'FAIL: private report evidence was lost during account deletion';
  end if;

  if exists (select 1 from public.chat_private_conversations
             where id='bbbbbbbb-0000-4000-8000-000000000001') then
    raise exception 'FAIL: account deletion did not remove the private conversation';
  end if;

  if exists (select 1 from public.chat_match_queue
             where user_id='22222222-2222-4222-8222-222222222222') then
    raise exception 'FAIL: conversation deletion left a dangling queue entry';
  end if;
end
$retention_assert$;

-- The append-only audit must not prevent the actor account from being deleted.
delete from auth.users where id='11111111-1111-4111-8111-111111111111';
do $audit_delete_assert$
begin
  if not exists (
    select 1 from public.chat_moderation_audit
    where actor_id='11111111-1111-4111-8111-111111111111'
      and actor_role='super_admin'
  ) then
    raise exception 'FAIL: audit actor history was changed or deleted with the auth account';
  end if;
end
$audit_delete_assert$;

select 'Phase 5 chat report retention and privilege PostgreSQL runtime passed.' as result;
