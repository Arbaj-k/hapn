\set ON_ERROR_STOP on
select pg_sleep(1);
set role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal1"}',false);
do $$
declare v_failed boolean:=false;
begin
  begin
    perform * from public.register_for_event('aaaaaaaa-0000-4000-8000-000000000009');
  exception when others then
    if sqlstate='P0001' then v_failed:=true; else raise; end if;
  end;
  if not v_failed then raise exception 'concurrent second student acquired an already-full final seat'; end if;
end $$;
reset role;
