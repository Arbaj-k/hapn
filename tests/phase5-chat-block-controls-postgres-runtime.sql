\set ON_ERROR_STOP on

create schema auth;
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
end
$roles$;

create table auth.users (
  id uuid primary key,
  is_anonymous boolean not null default true
);
create or replace function auth.jwt()
returns jsonb language sql stable
as $function$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$function$;
create or replace function auth.uid()
returns uuid language sql stable
as $function$
  select nullif(auth.jwt() ->> 'sub', '')::uuid
$function$;
grant usage on schema auth to authenticated;
grant execute on function auth.jwt(), auth.uid() to authenticated;

create table public.chat_private_conversations (
  id uuid primary key,
  user_a uuid not null references auth.users(id),
  user_b uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  ended_at timestamptz
);
create table public.chat_match_queue (
  user_id uuid primary key references auth.users(id),
  nickname text not null,
  status text not null check (status in ('waiting','matched')),
  conversation_id uuid,
  queued_at timestamptz not null default now(),
  matched_user_id uuid references auth.users(id)
);
grant usage on schema public to authenticated;

insert into auth.users(id,is_anonymous) values
 ('10000000-0000-4000-8000-000000000001',true),
 ('10000000-0000-4000-8000-000000000002',true),
 ('10000000-0000-4000-8000-000000000003',true),
 ('10000000-0000-4000-8000-000000000004',false);

\ir ../supabase/migrations/20261130230000_phase5_anonymous_chat_block_controls.sql

set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":true}',false);
insert into public.chat_user_blocks(blocker_id,blocked_id,blocked_nickname)
values ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','BlockedTwo');
select * from public.chat_match_start('Alpha123');

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":true}',false);
\set ON_ERROR_STOP on

create schema auth;
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
end
$roles$;

create table auth.users (
  id uuid primary key,
  is_anonymous boolean not null default true
);
create or replace function auth.jwt()
returns jsonb language sql stable
as $function$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$function$;
create or replace function auth.uid()
returns uuid language sql stable
as $function$
  select nullif(auth.jwt() ->> 'sub', '')::uuid
$function$;
grant usage on schema auth to authenticated;
grant execute on function auth.jwt(), auth.uid() to authenticated;

create table public.chat_private_conversations (
  id uuid primary key,
  user_a uuid not null references auth.users(id),
  user_b uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  ended_at timestamptz
);
create table public.chat_match_queue (
  user_id uuid primary key references auth.users(id),
  nickname text not null,
  status text not null check (status in ('waiting','matched')),
  conversation_id uuid,
  queued_at timestamptz not null default now(),
  matched_user_id uuid references auth.users(id)
);
grant usage on schema public to authenticated;

insert into auth.users(id,is_anonymous) values
 ('10000000-0000-4000-8000-000000000001',true),
 ('10000000-0000-4000-8000-000000000002',true),
 ('10000000-0000-4000-8000-000000000003',true),
 ('10000000-0000-4000-8000-000000000004',false);

\ir ../supabase/migrations/20261130230000_phase5_anonymous_chat_block_controls.sql

set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":true}',false);
insert into public.chat_user_blocks(blocker_id,blocked_id,blocked_nickname)
values ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','BlockedTwo');
select * from public.chat_match_start('Alpha123');

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":true}',false);
select * from public.chat_match_start('Bravo123');
do $assert_private_visibility$
begin
  if (select count(*) from public.chat_user_blocks) <> 0 then
    raise exception 'Another anonymous user could read a private block record';
  end if;
end
$assert_private_visibility$;

reset role;
do $assert_blocked_pair$
begin
  if exists (
    select 1 from public.chat_match_queue a
    join public.chat_match_queue b on b.user_id='10000000-0000-4000-8000-000000000002'
    where a.user_id='10000000-0000-4000-8000-000000000001'
      and a.conversation_id is not null and a.conversation_id=b.conversation_id
  ) then raise exception 'Blocked anonymous users were matched'; end if;
end
$assert_blocked_pair$;

set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":true}',false);
delete from public.chat_user_blocks
where blocker_id='10000000-0000-4000-8000-000000000001'
  and blocked_id='10000000-0000-4000-8000-000000000002';

select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000002","is_anonymous":true}',false);
select * from public.chat_match_start('Bravo123');

reset role;
do $assert_match$
begin
  if not exists (
    select 1 from public.chat_private_conversations
    where (user_a='10000000-0000-4000-8000-000000000001' and user_b='10000000-0000-4000-8000-000000000002')
       or (user_a='10000000-0000-4000-8000-000000000002' and user_b='10000000-0000-4000-8000-000000000001')
  ) then raise exception 'Unblocking did not allow a subsequent match'; end if;
end
$assert_match$;

set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000001","is_anonymous":true}',false);
insert into public.chat_user_blocks(blocker_id,blocked_id,blocked_nickname)
values ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','BlockedTwo');

reset role;
do $assert_end$
begin
  if exists (
    select 1 from public.chat_private_conversations
    where ended_at is null
      and ((user_a='10000000-0000-4000-8000-000000000001' and user_b='10000000-0000-4000-8000-000000000002')
        or (user_a='10000000-0000-4000-8000-000000000002' and user_b='10000000-0000-4000-8000-000000000001'))
  ) then raise exception 'Blocking did not end the active private conversation'; end if;
  if exists (select 1 from public.chat_match_queue where user_id in (
    '10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002'
  )) then raise exception 'Blocking did not clear the active match queue'; end if;
end
$assert_end$;

set role authenticated;
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000004","is_anonymous":false}',false);
do $assert_non_anonymous$
declare block_denied boolean := false; match_denied boolean := false;
begin
  begin
    insert into public.chat_user_blocks(blocker_id,blocked_id,blocked_nickname)
    values ('10000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000001','StudentOne');
  exception when others then block_denied := true;
  end;
  begin
    perform * from public.chat_match_start('StudentOne');
  exception when others then match_denied := true;
  end;
  if not block_denied then raise exception 'A non-anonymous student account was allowed to create a block'; end if;
  if not match_denied then raise exception 'A non-anonymous student account was allowed to use anonymous matchmaking'; end if;
end
$assert_non_anonymous$;
reset role;

do $assert_private_block_list$
begin
  if not exists (
    select 1 from public.chat_user_blocks
    where blocker_id='10000000-0000-4000-8000-000000000001'
      and blocked_id='10000000-0000-4000-8000-000000000002'
  ) then raise exception 'Block record was not retained'; end if;
end
$assert_private_block_list$;

select 'Phase 5 anonymous chat blocking PostgreSQL runtime passed.' as result;
