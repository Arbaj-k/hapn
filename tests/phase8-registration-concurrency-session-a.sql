\set ON_ERROR_STOP on
begin;
-- Hold the event row lock so session B is guaranteed to queue behind this registration.
select id from public.events where id='aaaaaaaa-0000-4000-8000-000000000009' for update;
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","aal":"aal1"}',true);
select pg_sleep(3);
do $$
declare v record;
begin
  select * into v from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000009');
  if v.registration_status<>'registered' or v.seats_remaining<>0 then
    raise exception 'first concurrent registration did not reserve the final seat';
  end if;
end $$;
commit;
