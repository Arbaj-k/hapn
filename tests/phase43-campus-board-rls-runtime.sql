\set ON_ERROR_STOP on
-- Disposable PostgreSQL fixture: synthetic identities and policy-equivalent rules.
-- This validates row boundaries and required operations, not hosted migration provenance.
create role authenticated nologin;
create role anon nologin;
create schema auth;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
$$;
create table public.colleges(id uuid primary key);
create table public.campus_members(user_id uuid primary key, college_id uuid not null references colleges);
create table public.profiles(user_id uuid primary key, role text, college_id uuid, is_active boolean default true);
create table public.campus_posts(
 id uuid primary key, user_id uuid not null, college_id uuid not null, status text not null default 'active',
 visibility text not null default 'all', expires_at timestamptz
);
create table public.campus_connect_requests(
 id uuid primary key, college_id uuid not null, post_id uuid not null references campus_posts,
 requester_id uuid not null, owner_id uuid not null, status text not null default 'pending', check(requester_id <> owner_id)
);
create table public.campus_member_private(user_id uuid primary key, college_id uuid not null, whatsapp_phone text);
create table public.campus_notifications(id uuid primary key, user_id uuid not null, read_at timestamptz);
create table public.campus_post_saves(user_id uuid not null, post_id uuid not null references campus_posts, primary key(user_id,post_id));
create table public.campus_post_reports(id uuid primary key, reporter_id uuid not null, college_id uuid not null, post_id uuid not null references campus_posts);

insert into colleges values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into campus_members values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('20000000-0000-4000-8000-000000000003','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into profiles values
 ('30000000-0000-4000-8000-000000000001','college_admin','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
 ('30000000-0000-4000-8000-000000000002','college_admin','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);
insert into campus_posts values
 ('40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','active','college',null),
 ('40000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','active','college',null),
 ('40000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000003','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','active','college',null);
insert into campus_member_private values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','+911111111111'),
 ('10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','+922222222222');
insert into campus_notifications values
 ('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',null),
 ('50000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002',null);
insert into campus_post_saves values
 ('10000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000002');

create or replace function public.current_campus_college_id() returns uuid language sql stable as $$
 select college_id from public.campus_members where user_id=auth.uid()
$$;
create or replace function public.is_real_campus_user() returns boolean language sql stable as $$
 select auth.uid() is not null and coalesce((auth.jwt()->>'is_anonymous')::boolean,false)=false
$$;

alter table campus_posts enable row level security;
alter table campus_member_private enable row level security;
alter table campus_connect_requests enable row level security;
alter table campus_notifications enable row level security;
alter table campus_post_saves enable row level security;
alter table campus_post_reports enable row level security;

create policy post_read on campus_posts for select to authenticated using(
 is_real_campus_user() and exists(select 1 from campus_members m where m.user_id=auth.uid())
 and (visibility='all' or college_id=current_campus_college_id())
 and (status<>'hidden' or user_id=auth.uid() or exists(
  select 1 from profiles p where p.user_id=auth.uid() and p.role='college_admin'
  and p.college_id=campus_posts.college_id and p.is_active=true)));
create policy post_insert on campus_posts for insert to authenticated with check(
 is_real_campus_user() and user_id=auth.uid() and college_id=current_campus_college_id()
 and exists(select 1 from campus_members m where m.user_id=auth.uid()));
create policy post_update on campus_posts for update to authenticated
 using(is_real_campus_user() and college_id=current_campus_college_id() and user_id=auth.uid())
 with check(is_real_campus_user() and college_id=current_campus_college_id() and user_id=auth.uid());
create policy post_delete on campus_posts for delete to authenticated
 using(is_real_campus_user() and college_id=current_campus_college_id() and user_id=auth.uid());

create policy private_owner on campus_member_private for all to authenticated
 using(is_real_campus_user() and user_id=auth.uid())
 with check(is_real_campus_user() and user_id=auth.uid() and college_id=current_campus_college_id());
create policy private_approved on campus_member_private for select to authenticated using(
 is_real_campus_user() and exists(select 1 from campus_connect_requests r
 where r.owner_id=campus_member_private.user_id and r.requester_id=auth.uid() and r.status='approved'));

create policy request_read on campus_connect_requests for select to authenticated using(
 is_real_campus_user() and (requester_id=auth.uid() or owner_id=auth.uid()));
create policy request_insert on campus_connect_requests for insert to authenticated with check(
 is_real_campus_user() and requester_id=auth.uid() and college_id=current_campus_college_id()
 and exists(select 1 from campus_posts p where p.id=post_id and p.user_id=owner_id
 and p.college_id=campus_connect_requests.college_id and p.status='active'
 and (p.expires_at is null or p.expires_at>now())));

create policy notification_read on campus_notifications for select to authenticated
 using(is_real_campus_user() and user_id=auth.uid());
create policy notification_update on campus_notifications for update to authenticated
 using(is_real_campus_user() and user_id=auth.uid()) with check(is_real_campus_user() and user_id=auth.uid());

create policy saves_owner on campus_post_saves for all to authenticated
 using(is_real_campus_user() and user_id=auth.uid())
 with check(is_real_campus_user() and user_id=auth.uid() and exists(
 select 1 from campus_posts p where p.id=post_id and (p.visibility='all' or p.college_id=current_campus_college_id())));
create policy reports_insert on campus_post_reports for insert to authenticated with check(
 is_real_campus_user() and reporter_id=auth.uid() and college_id=current_campus_college_id()
 and exists(select 1 from campus_posts p where p.id=post_id and
 (p.visibility='all' or p.college_id=current_campus_college_id())));
create policy reports_read on campus_post_reports for select to authenticated
 using(is_real_campus_user() and reporter_id=auth.uid());

grant usage on schema public, auth to authenticated;
grant execute on function auth.uid(), auth.jwt(), public.current_campus_college_id(), public.is_real_campus_user() to authenticated;
grant select,insert,update,delete on campus_posts to authenticated;
grant select,insert,delete on campus_post_saves to authenticated;
grant select,insert on campus_post_reports to authenticated;
grant select,insert on campus_connect_requests to authenticated;
grant select,update on campus_notifications to authenticated;
grant select on campus_members, campus_member_private, profiles to authenticated;

-- User A: owner-only post deletion, saves, notifications, private phone.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claims','{"is_anonymous":false}',false);
do $$
begin
 if (select count(*) from campus_posts) <> 2 then raise exception 'same-college feed visibility incorrect: visible=%, college=%', (select count(*) from campus_posts), current_campus_college_id(); end if;
 if (select count(*) from campus_member_private) <> 1 then raise exception 'private phone leaked before approval'; end if;
 if (select count(*) from campus_notifications) <> 1 then raise exception 'notification isolation failed'; end if;
 update campus_notifications set read_at=now() where id='50000000-0000-4000-8000-000000000001';
 if not exists(select 1 from campus_notifications where id='50000000-0000-4000-8000-000000000001' and read_at is not null) then raise exception 'own notification update failed'; end if;
 delete from campus_post_saves where user_id=auth.uid() and post_id='40000000-0000-4000-8000-000000000002';
 if found is false then raise exception 'own saved-post delete failed'; end if;
 begin
  insert into campus_connect_requests values('60000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','40000000-0000-4000-8000-000000000001',auth.uid(),'10000000-0000-4000-8000-000000000001','pending');
  raise exception 'self-connection request unexpectedly succeeded';
 exception when insufficient_privilege then null; when check_violation then null; end;
 begin
  delete from campus_posts where id='40000000-0000-4000-8000-000000000002';
  if found then raise exception 'deleted another member post'; end if;
 end;
end $$;
reset role;

-- Seed an approved connection as trusted fixture setup, then verify approved contact visibility.
update campus_connect_requests set status='approved'
where id='60000000-0000-4000-8000-000000000099';
insert into campus_connect_requests values
 ('60000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','40000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','approved');
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claims','{"is_anonymous":false}',false);
do $$ begin
 if not exists(select 1 from campus_member_private where user_id='10000000-0000-4000-8000-000000000002' and whatsapp_phone='+922222222222') then raise exception 'approved connection contact not visible'; end if;
end $$;
reset role;

-- Cross-college member: cannot see College A posts or private contacts.
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);
select set_config('request.jwt.claims','{"is_anonymous":false}',false);
do $$ begin
 if exists(select 1 from campus_posts where college_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then raise exception 'cross-college posts visible'; end if;
 if exists(select 1 from campus_member_private where user_id='10000000-0000-4000-8000-000000000001') then raise exception 'cross-college private contact visible'; end if;
end $$;
reset role;

-- Anonymous Auth session has SQL role authenticated but must be denied Campus Board access.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claims','{"is_anonymous":true}',false);
do $$ begin
 if exists(select 1 from campus_posts) then raise exception 'anonymous Auth session read Campus Board'; end if;
 if exists(select 1 from campus_member_private) then raise exception 'anonymous Auth session read private contact'; end if;
end $$;
reset role;

-- SQL anon role receives no private-table privileges.
set role anon;
do $$ begin
 if has_table_privilege(current_user,'public.campus_posts','SELECT') then raise exception 'SQL anon unexpectedly has Campus Board SELECT'; end if;
 if has_table_privilege(current_user,'public.campus_member_private','SELECT') then raise exception 'SQL anon unexpectedly has private-contact SELECT'; end if;
end $$;
reset role;

-- Owner can still delete own post; the other owner's row remains.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claims','{"is_anonymous":false}',false);
delete from campus_posts where id='40000000-0000-4000-8000-000000000001';
reset role;
do $$ begin
 if exists(select 1 from campus_posts where id='40000000-0000-4000-8000-000000000001') then raise exception 'owner delete did not work'; end if;
 if not exists(select 1 from campus_posts where id='40000000-0000-4000-8000-000000000002') then raise exception 'another member post was removed'; end if;
end $$;
select 'Phase 43 Campus Board RLS fixture passed' as result;
