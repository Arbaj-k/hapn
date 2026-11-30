\set ON_ERROR_STOP on

do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $roles$;

create schema auth;
create function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create function auth.jwt()
returns jsonb language sql stable
as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb) $$;

create table public.chat_messages (
  id uuid primary key,
  user_id uuid not null,
  body text not null,
  created_at timestamptz not null default now()
);
create table public.chat_community_posts (
  id uuid primary key,
  author_id uuid not null,
  title text not null,
  body text not null,
  created_at timestamptz not null default now()
);
create table public.chat_community_comments (
  id uuid primary key,
  post_id uuid not null,
  author_id uuid not null,
  body text not null,
  created_at timestamptz not null default now()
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
  body text not null,
  created_at timestamptz not null default now()
);
create table public.chat_private_reports (
  id uuid primary key,
  reporter_id uuid not null,
  message_id uuid,
  reason text not null
);

\i supabase/migrations/20261201160000_chat_community_abuse_and_private_report_guard.sql

-- Message timestamp spoofing is ignored; immediate repeat is denied.
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","is_anonymous":true}',false);
insert into public.chat_messages(id,user_id,body,created_at)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','first','2000-01-01');
do $message$
begin
  if not exists(select 1 from public.chat_messages where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and created_at > now()-interval '1 minute') then
    raise exception 'FAIL: client timestamp was trusted';
  end if;
  begin
    insert into public.chat_messages(id,user_id,body) values
      ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaab','11111111-1111-4111-8111-111111111111','second');
    raise exception 'FAIL: message cooldown was bypassed';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Please wait a moment%' then raise; end if;
    raise notice 'PASS: message cooldown enforced';
  end;
end
$message$;

-- Community post cooldown and spoofed timestamp.
insert into public.chat_community_posts(id,author_id,title,body,created_at)
values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','11111111-1111-4111-8111-111111111111','First post','hello','2000-01-01');
do $post$
begin
  if not exists(select 1 from public.chat_community_posts where id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' and created_at > now()-interval '1 minute') then
    raise exception 'FAIL: community post timestamp was trusted';
  end if;
  begin
    insert into public.chat_community_posts(id,author_id,title,body) values
      ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbc','11111111-1111-4111-8111-111111111111','Second post','hello');
    raise exception 'FAIL: post cooldown was bypassed';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Please wait before publishing%' then raise; end if;
    raise notice 'PASS: community post cooldown enforced';
  end;
end
$post$;

-- Community comment cooldown.
insert into public.chat_community_comments(id,post_id,author_id,body)
values ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','11111111-1111-4111-8111-111111111111','first');
do $comment$
begin
  begin
    insert into public.chat_community_comments(id,post_id,author_id,body) values
      ('cccccccc-cccc-4ccc-8ccc-cccccccccccd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','11111111-1111-4111-8111-111111111111','second');
    raise exception 'FAIL: comment cooldown was bypassed';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Please wait before adding%' then raise; end if;
    raise notice 'PASS: community comment cooldown enforced';
  end;
end
$comment$;

-- Only an anonymous participant can report while the conversation is active.
insert into public.chat_private_conversations(id,user_a,user_b)
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd','11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222');
insert into public.chat_private_messages(id,conversation_id,body) values
 ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','dddddddd-dddd-4ddd-8ddd-dddddddddddd','reported message'),
 ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeef','dddddddd-dddd-4ddd-8ddd-dddddddddddd','second message');
insert into public.chat_private_reports(id,reporter_id,message_id,reason)
values ('ffffffff-ffff-4fff-8fff-ffffffffffff','11111111-1111-4111-8111-111111111111','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','harassment');

select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","is_anonymous":true}',false);
do $outsider$
begin
  begin
    insert into public.chat_private_reports(id,reporter_id,message_id,reason)
    values ('ffffffff-ffff-4fff-8fff-fffffffffff1','33333333-3333-4333-8333-333333333333','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeef','spam');
    raise exception 'FAIL: nonparticipant report was accepted';
  exception when check_violation then
    raise notice 'PASS: nonparticipant report denied';
  end;
end
$outsider$;

update public.chat_private_conversations set ended_at=now()
where id='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","is_anonymous":true}',false);
do $ended$
begin
  begin
    insert into public.chat_private_reports(id,reporter_id,message_id,reason)
    values ('ffffffff-ffff-4fff-8fff-fffffffffff2','22222222-2222-4222-8222-222222222222','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeef','abuse');
    raise exception 'FAIL: ended conversation report was accepted';
  exception when check_violation then
    raise notice 'PASS: ended conversation report denied';
  end;
end
$ended$;

\echo 'Chat community abuse and private report guard PostgreSQL runtime passed.'
