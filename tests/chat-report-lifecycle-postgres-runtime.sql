\set ON_ERROR_STOP on

-- Isolated PostgreSQL integration fixture for report -> Hapn Inbox -> resolution.
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;

create schema auth;
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

create table public.campus_members (
  user_id uuid primary key,
  college_id uuid
);
create table public.hapn_inbox (
  id uuid primary key default gen_random_uuid(),
  college_id uuid,
  user_id uuid,
  first_name text not null,
  last_name text not null,
  email text not null,
  phone text,
  message text not null,
  source_type text not null,
  source_id uuid,
  source_label text,
  status text not null default 'new',
  admin_reply text,
  replied_by uuid,
  replied_at timestamptz,
  updated_at timestamptz not null default now()
);
create table public.chat_messages (
  id uuid primary key,
  body text not null,
  nickname text not null,
  room_id text not null
);
create table public.chat_reports (
  id uuid primary key,
  reporter_id uuid not null,
  message_id uuid not null,
  reason text not null,
  details text,
  status text not null default 'pending'
);
create table public.chat_private_conversations (
  id uuid primary key,
  user_a uuid not null,
  user_b uuid not null,
  ended_at timestamptz
);
create table public.chat_private_messages (
  id uuid primary key,
  conversation_id uuid not null references public.chat_private_conversations(id),
  sender_id uuid not null,
  nickname text not null,
  body text not null,
  deleted_at timestamptz
);
create table public.chat_private_reports (
  id uuid primary key,
  reporter_id uuid not null,
  message_id uuid not null,
  reason text not null,
  details text,
  status text not null default 'pending'
);
create table public.campus_posts (id uuid primary key, body text not null);
create table public.campus_post_reports (
  id uuid primary key,
  reporter_id uuid not null,
  post_id uuid not null,
  college_id uuid,
  reason text not null
);

insert into public.campus_members(user_id,college_id) values
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('22222222-2222-4222-8222-222222222222','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');

-- Same server-side participant/conversation guard used by the production identity migration.
create or replace function public.hapn_guard_private_chat_report_insert()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_conversation_id uuid;
begin
  if new.reporter_id is distinct from (select auth.uid()) then
    raise exception 'Only the reporting participant may submit a private-chat report'
      using errcode='42501';
  end if;
  select c.id into v_conversation_id
  from public.chat_private_messages m
  join public.chat_private_conversations c on c.id=m.conversation_id
  where m.id=new.message_id and c.ended_at is null
    and (select auth.uid()) in (c.user_a,c.user_b)
  for update of c;
  if v_conversation_id is null then
    raise exception 'The private conversation has ended or the message is unavailable'
      using errcode='23514';
  end if;
  return new;
end;
$$;

\i supabase/migrations/20261126000900_centralize_chat_reports_and_protect_private_chats.sql
\i supabase/migrations/20261203000200_prevent_duplicate_private_chat_reports.sql
\i supabase/migrations/20261203000400_attach_private_chat_report_guard.sql

insert into public.chat_messages(id,body,nickname,room_id) values
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','group reported text','GroupNick','general'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbc','unreported group context','OtherNick','general');
insert into public.chat_reports(id,reporter_id,message_id,reason,details) values
 ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','11111111-1111-4111-8111-111111111111',
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','spam','group reporter note');

insert into public.chat_private_conversations(id,user_a,user_b) values
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd',
  '11111111-1111-4111-8111-111111111111',
  '22222222-2222-4222-8222-222222222222');
insert into public.chat_private_messages(id,conversation_id,sender_id,nickname,body) values
 ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','dddddddd-dddd-4ddd-8ddd-dddddddddddd',
  '22222222-2222-4222-8222-222222222222','PrivateNick','only this private text'),
 ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeef','dddddddd-dddd-4ddd-8ddd-dddddddddddd',
  '22222222-2222-4222-8222-222222222222','PrivateNick','another private message not reported');

select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
insert into public.chat_private_reports(id,reporter_id,message_id,reason,details) values
 ('ffffffff-ffff-4fff-8fff-ffffffffffff','11111111-1111-4111-8111-111111111111',
  'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','harassment','private reporter note');

do $routed$
declare v_group public.hapn_inbox%rowtype; v_private public.hapn_inbox%rowtype;
begin
  select * into v_group from public.hapn_inbox where source_type='chat_report'
    and source_id='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
  if not found or v_group.status<>'new'
     or v_group.college_id<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
     or v_group.source_label not like 'Group chat%'
     or v_group.message not like '%group reported text%' then
    raise exception 'FAIL: group report was not routed with expected context';
  end if;

  select * into v_private from public.hapn_inbox where source_type='private_chat_report'
    and source_id='ffffffff-ffff-4fff-8fff-ffffffffffff';
  if not found or v_private.status<>'new'
     or v_private.source_label<>'Private chat · reported message only'
     or v_private.message not like '%only this private text%'
     or v_private.message like '%another private message not reported%' then
    raise exception 'FAIL: private report did not isolate the reported message';
  end if;
  raise notice 'PASS: group/private reports routed; private inbox contains only the reported message';
end
$routed$;

-- A participant cannot submit a report on behalf of a different account.
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
do $outsider$
begin
  begin
    insert into public.chat_private_reports(id,reporter_id,message_id,reason)
    values ('ffffffff-ffff-4fff-8fff-fffffffffff1',
      '11111111-1111-4111-8111-111111111111',
      'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','spam');
    raise exception 'FAIL: mismatched reporter identity was accepted';
  exception when insufficient_privilege then
    raise notice 'PASS: mismatched reporter identity rejected';
  end;
end
$outsider$;

-- Duplicate reports for the same private message/account are rejected.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
do $duplicate$
begin
  begin
    insert into public.chat_private_reports(id,reporter_id,message_id,reason)
    values ('ffffffff-ffff-4fff-8fff-fffffffffff2',
      '11111111-1111-4111-8111-111111111111',
      'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','spam');
    raise exception 'FAIL: duplicate private report was accepted';
  exception when unique_violation then
    raise notice 'PASS: duplicate private report rejected';
  end;
end
$duplicate$;

-- Ended conversations cannot receive new reports.
update public.chat_private_conversations set ended_at=now()
where id='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
do $ended$
begin
  begin
    insert into public.chat_private_reports(id,reporter_id,message_id,reason)
    values ('ffffffff-ffff-4fff-8fff-fffffffffff3',
      '22222222-2222-4222-8222-222222222222',
      'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeef','spam');
    raise exception 'FAIL: ended conversation report was accepted';
  exception when check_violation then
    raise notice 'PASS: ended conversation report rejected';
  end;
end
$ended$;

-- Trusted inbox moderation status must synchronize to the source report.
update public.hapn_inbox set status='in_review'
where source_type='chat_report' and source_id='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
update public.hapn_inbox set status='resolved'
where source_type='private_chat_report' and source_id='ffffffff-ffff-4fff-8fff-ffffffffffff';

do $status_sync$
begin
  if (select status from public.chat_reports
      where id='cccccccc-cccc-4ccc-8ccc-cccccccccccc')<>'reviewed' then
    raise exception 'FAIL: in_review inbox state did not sync to group report';
  end if;
  if (select status from public.chat_private_reports
      where id='ffffffff-ffff-4fff-8fff-ffffffffffff')<>'dismissed' then
    raise exception 'FAIL: resolved inbox state did not sync to private report';
  end if;
  raise notice 'PASS: inbox status changes synchronized to source reports';
end
$status_sync$;

\echo 'Chat report lifecycle PostgreSQL runtime checks passed.'
