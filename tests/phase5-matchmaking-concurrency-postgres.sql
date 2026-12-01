\set ON_ERROR_STOP on
create extension if not exists dblink;

insert into auth.users(id,is_anonymous) values
 ('10000000-0000-4000-8000-000000000005',true),
 ('10000000-0000-4000-8000-000000000006',true);

-- Remove leftovers from the preceding functional suite so only this pair is eligible.
delete from public.chat_match_queue where user_id in (
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '10000000-0000-4000-8000-000000000003',
  '10000000-0000-4000-8000-000000000004'
);

-- Queue two fresh users before the race: user 5 polls for a partner while
-- user 6 concurrently blocks user 5. Both operations must serialize on 784221.
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000005","is_anonymous":true}',false);
select * from public.chat_match_start('RaceUser5');
-- Seed the second waiting participant directly so the race is between a
-- legitimate waiting-row poll and that participant's block request (not a
-- second fresh join subject to the 15-second cooldown).
insert into public.chat_match_queue(user_id,nickname,status,queued_at)
values ('10000000-0000-4000-8000-000000000006','RaceUser6','waiting',now());

select dblink_connect('race_matcher','host=127.0.0.1 port=5432 dbname=hapn_test user=postgres password=postgres');
select dblink_connect('race_blocker','host=127.0.0.1 port=5432 dbname=hapn_test user=postgres password=postgres');
select * from dblink('race_matcher',
  $$select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000005","is_anonymous":true}',false)$$
) as t(config text);
select * from dblink('race_blocker',
  $$select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-8000-000000000006","is_anonymous":true}',false)$$
) as t(config text);

begin;
select pg_advisory_xact_lock(784221);
select dblink_send_query('race_matcher',
  $$select * from public.chat_match_start('RaceUser5')$$
);
select dblink_send_query('race_blocker',
  $$insert into public.chat_user_blocks(blocker_id,blocked_id,blocked_nickname)
    values ('10000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000005','RaceUser5')
    returning blocker_id$$
);
select pg_sleep(0.25);
do $assert_waiting$
begin
  if dblink_is_busy('race_matcher') <> 1 or dblink_is_busy('race_blocker') <> 1 then
    raise exception 'Concurrent requests did not both wait behind the shared matchmaking/block advisory lock';
  end if;
end
$assert_waiting$;
commit;

select * from dblink_get_result('race_matcher', false) as t(matched boolean, conversation_id uuid, partner_nickname text);
select * from dblink_get_result('race_blocker') as t(blocker_id uuid);

do $assert_no_open_blocked_pair$
begin
  if not exists (
    select 1 from public.chat_user_blocks
    where blocker_id='10000000-0000-4000-8000-000000000006'
      and blocked_id='10000000-0000-4000-8000-000000000005'
  ) then
    raise exception 'Concurrent block request was not committed';
  end if;

  if exists (
    select 1 from public.chat_private_conversations
    where ended_at is null
      and ((user_a='10000000-0000-4000-8000-000000000005' and user_b='10000000-0000-4000-8000-000000000006')
        or (user_a='10000000-0000-4000-8000-000000000006' and user_b='10000000-0000-4000-8000-000000000005'))
  ) then
    raise exception 'Race produced an open conversation for a blocked pair';
  end if;
end
$assert_no_open_blocked_pair$;

select dblink_disconnect('race_matcher');
select dblink_disconnect('race_blocker');
\echo 'Phase 5 concurrent matchmaking/block race test passed.'
