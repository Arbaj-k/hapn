\set ON_ERROR_STOP on
begin;
-- Hold the event row lock until the shell harness confirms session B is blocked on it.
select id from public.events where id='aaaaaaaa-0000-4000-8000-000000000009' for update;
do $$
declare v_release boolean;
begin
  loop
    select release_session_a into v_release
    from public.phase8_test_coordination where id=1;
    exit when v_release;
    perform pg_sleep(0.1);
  end loop;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',true);
do $$
declare v record;
begin
  select * into v from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000009');
  if v.registration_status<>'registered' or v.seats_remaining<>0 then
    raise exception 'first concurrent registration did not reserve the final seat';
  end if;
end $$;
commit;
