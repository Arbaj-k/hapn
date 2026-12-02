\set ON_ERROR_STOP on
create table if not exists public.phase8_test_coordination (
  id integer primary key check (id = 1),
  release_session_a boolean not null default false
);
truncate public.phase8_test_coordination;
insert into public.phase8_test_coordination(id, release_session_a) values (1, false);

insert into public.events(id,title,"date","time",is_published,visibility_scope,college_id,registration_mode,registration_capacity)
values ('aaaaaaaa-0000-4000-8000-000000000009','Concurrent Final Seat',date '2099-12-01',time '12:00',true,'college','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','internal',1);
