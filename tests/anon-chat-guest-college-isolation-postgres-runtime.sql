\set ON_ERROR_STOP on

do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end
$roles$;

create schema auth;
create table auth.users(id uuid primary key, is_anonymous boolean not null default false);
create function auth.jwt() returns jsonb language sql stable as
$$ select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb $$;
create function auth.uid() returns uuid language sql stable as
$$ select nullif(auth.jwt()->>'sub','')::uuid $$;
grant usage on schema auth to authenticated, anon;
grant execute on function auth.jwt(),auth.uid() to authenticated,anon;

create table public.colleges(id uuid primary key,name text not null,is_active boolean not null default true);
create table public.profiles(user_id uuid primary key,college_id uuid,is_active boolean default true);
create table public.campus_members(user_id uuid primary key,college_id uuid);
create table public.college_feature_flags(feature_key text not null,college_id uuid,enabled boolean not null);
create function public.is_college_feature_enabled(p_feature_key text,p_college_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$ select coalesce((select f.enabled from public.college_feature_flags f where f.feature_key=p_feature_key and f.college_id=p_college_id),true) $$;
grant execute on function public.is_college_feature_enabled(text,uuid) to anon,authenticated;
create function public.is_my_college_feature_enabled(p_feature_key text)
returns boolean language plpgsql stable security definer set search_path=''
as $fn$ begin return public.is_college_feature_enabled(p_feature_key,public.current_feature_college_id()); end $fn$;
grant execute on function public.is_my_college_feature_enabled(text) to authenticated;
create function public.get_or_create_chat_nickname() returns text
language sql stable security definer set search_path='' as $$ select 'BrightFox21'::text $$;
grant execute on function public.get_or_create_chat_nickname() to authenticated;
create function public.is_chat_moderator() returns boolean
language sql stable security definer set search_path='' as $$ select coalesce(current_setting('request.jwt.moderator',true),'false')='true' $$;
grant execute on function public.is_chat_moderator() to authenticated;

create table public.chat_rooms(id text primary key,is_open boolean not null default true);
insert into public.chat_rooms values('group',true),('help',true),('campus',true);
create table public.chat_messages(
 id uuid primary key default gen_random_uuid(),room_id text not null,user_id uuid not null references auth.users(id),
 nickname text not null,body text not null,created_at timestamptz not null default now(),deleted_at timestamptz
);
create table public.chat_private_conversations(
 id uuid primary key default gen_random_uuid(),user_a uuid not null references auth.users(id),
 user_b uuid not null references auth.users(id),created_at timestamptz not null default now(),ended_at timestamptz
);
create table public.chat_private_messages(
 id uuid primary key default gen_random_uuid(),conversation_id uuid not null references public.chat_private_conversations(id),
 sender_id uuid not null references auth.users(id),nickname text not null,body text not null,
 created_at timestamptz not null default now(),deleted_at timestamptz
);
create table public.chat_match_queue(
 user_id uuid primary key references auth.users(id),nickname text not null,status text not null,
 conversation_id uuid,queued_at timestamptz not null default now(),matched_user_id uuid references auth.users(id)
);
create table public.chat_match_rate_limits(
 user_id uuid primary key references auth.users(id),window_started_at timestamptz not null default now(),
 attempts integer not null default 0,last_join_at timestamptz,allow_immediate_next boolean not null default false
);
create table public.chat_user_blocks(
 blocker_id uuid not null references auth.users(id),blocked_id uuid not null references auth.users(id),
 primary key(blocker_id,blocked_id)
);
create table public.chat_community_posts(
 id uuid primary key default gen_random_uuid(),author_id uuid not null references auth.users(id),
 title text not null,body text not null,created_at timestamptz not null default now(),deleted_at timestamptz
);
create table public.chat_community_comments(
 id uuid primary key default gen_random_uuid(),post_id uuid not null references public.chat_community_posts(id),
 author_id uuid not null references auth.users(id),body text not null,created_at timestamptz not null default now()
);
create table public.chat_reports(
 id uuid primary key default gen_random_uuid(),reporter_id uuid not null references auth.users(id),
 message_id uuid not null references public.chat_messages(id),reason text not null,status text not null default 'pending'
);
create table public.chat_private_reports(
 id uuid primary key default gen_random_uuid(),reporter_id uuid not null references auth.users(id),
 message_id uuid not null references public.chat_private_messages(id),reason text not null,status text not null default 'pending'
);

insert into public.colleges(id,name,is_active) values
 ('10000000-0000-4000-8000-000000000001','VGU College',true),
 ('10000000-0000-4000-8000-000000000002','Other College',true),
 ('10000000-0000-4000-8000-000000000003','Disabled College',true);
insert into public.college_feature_flags values('anonchat','10000000-0000-4000-8000-000000000003',false);
insert into auth.users(id,is_anonymous) values
 ('20000000-0000-4000-8000-000000000001',true),
 ('20000000-0000-4000-8000-000000000002',true),
 ('20000000-0000-4000-8000-000000000003',true),
 ('20000000-0000-4000-8000-000000000004',false);

alter table public.chat_messages enable row level security;
alter table public.chat_private_conversations enable row level security;
alter table public.chat_private_messages enable row level security;
alter table public.chat_match_queue enable row level security;
alter table public.chat_community_posts enable row level security;
alter table public.chat_community_comments enable row level security;
alter table public.chat_reports enable row level security;
alter table public.chat_private_reports enable row level security;
create policy fixture_chat_messages on public.chat_messages for all to authenticated using(true) with check(true);
create policy fixture_chat_private_conversations on public.chat_private_conversations for all to authenticated using(true) with check(true);
create policy fixture_chat_private_messages on public.chat_private_messages for all to authenticated using(true) with check(true);
create policy fixture_chat_match_queue on public.chat_match_queue for all to authenticated using(true) with check(true);
create policy fixture_chat_community_posts on public.chat_community_posts for all to authenticated using(true) with check(true);
create policy fixture_chat_community_comments on public.chat_community_comments for all to authenticated using(true) with check(true);
create policy fixture_chat_reports on public.chat_reports for all to authenticated using(true) with check(true);
create policy fixture_chat_private_reports on public.chat_private_reports for all to authenticated using(true) with check(true);
grant select,insert on public.chat_messages,public.chat_private_conversations,public.chat_private_messages,
 public.chat_match_queue,public.chat_community_posts,public.chat_community_comments,
 public.chat_reports,public.chat_private_reports to authenticated;
grant insert,select,update,delete on public.chat_user_blocks to authenticated;
grant select,insert,update,delete on public.chat_match_rate_limits to authenticated;

\i supabase/migrations/20261207160000_anon_chat_guest_college_isolation.sql

-- VGU is the default-first option; disabled colleges are not offered.
do $college_list$
declare n integer; first_name text;
begin
 select count(*) into n from public.get_active_anon_chat_colleges();
 select college_name into first_name from public.get_active_anon_chat_colleges() limit 1;
 if n<>2 or first_name<>'VGU College' then
   raise exception 'Active college list or disabled feature filtering failed: %, %',n,first_name;
 end if;
end
$college_list$;

-- First guest is bound to VGU, gets a server nickname and a 12-hour expiry.
select set_config('request.jwt.claims','{"sub":"20000000-0000-4000-8000-000000000001","is_anonymous":true}',false);
select * from public.initialize_anon_chat_guest('10000000-0000-4000-8000-000000000001');
do $bind$
begin
 if public.current_feature_college_id()<>'10000000-0000-4000-8000-000000000001' then
   raise exception 'Guest college was not bound';
 end if;
 if not exists(select 1 from public.anon_chat_guest_sessions where user_id=auth.uid() and expires_at>now()+interval '11 hours') then
   raise exception 'Guest expiry is not 12 hours';
 end if;
 begin
   perform * from public.initialize_anon_chat_guest('10000000-0000-4000-8000-000000000002');
   raise exception 'Active guest session changed colleges';
 exception when insufficient_privilege then
   raise notice 'PASS: active guest college binding is immutable';
 end;
 begin
   perform * from public.initialize_anon_chat_guest('10000000-0000-4000-8000-000000000003');
   raise exception 'Feature-disabled college accepted';
 exception when insufficient_privilege then
   raise notice 'PASS: per-college feature toggle enforced';
 end;
end
$bind$;

-- Public messages and community content receive the server-resolved college.
insert into public.chat_messages(room_id,user_id,nickname,body)
values('group',auth.uid(),'spoofed','VGU guest message');
insert into public.chat_community_posts(author_id,title,body)
values(auth.uid(),'VGU post','hello');
insert into public.chat_community_comments(post_id,author_id,body)
select id,auth.uid(),'comment' from public.chat_community_posts limit 1;
do $scope_rows$
begin
 if not exists(select 1 from public.chat_messages where college_id='10000000-0000-4000-8000-000000000001') then raise exception 'Message college scope missing'; end if;
 if not exists(select 1 from public.chat_community_posts where college_id='10000000-0000-4000-8000-000000000001') then raise exception 'Post college scope missing'; end if;
 if not exists(select 1 from public.chat_community_comments where college_id='10000000-0000-4000-8000-000000000001') then raise exception 'Comment college scope missing'; end if;
end
$scope_rows$;

-- Same-college guests match; different-college guests remain isolated.
select * from public.chat_match_start('ignored');
select set_config('request.jwt.claims','{"sub":"20000000-0000-4000-8000-000000000002","is_anonymous":true}',false);
select * from public.initialize_anon_chat_guest('10000000-0000-4000-8000-000000000001');
select * from public.chat_match_start('ignored');
do $same_match$
begin
 if not exists(select 1 from public.chat_private_conversations where college_id='10000000-0000-4000-8000-000000000001') then
   raise exception 'Same-college guests did not match';
 end if;
end
$same_match$;
select set_config('request.jwt.claims','{"sub":"20000000-0000-4000-8000-000000000003","is_anonymous":true}',false);
select * from public.initialize_anon_chat_guest('10000000-0000-4000-8000-000000000002');
select * from public.chat_match_start('ignored');
do $cross_match$
begin
 if exists(select 1 from public.chat_private_conversations c
   where c.ended_at is null and
    ((c.user_a='20000000-0000-4000-8000-000000000003' and c.user_b in ('20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002'))
    or (c.user_b='20000000-0000-4000-8000-000000000003' and c.user_a in ('20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002')))) then
   raise exception 'Cross-college match was created';
 end if;
end
$cross_match$;

-- RLS denies a guest from another college from reading VGU content.
set role authenticated;
select set_config('request.jwt.claims','{"sub":"20000000-0000-4000-8000-000000000003","is_anonymous":true}',false);
do $rls$
declare n integer;
begin
 select count(*) into n from public.chat_messages;
 if n<>0 then raise exception 'Cross-college message read leaked % rows',n; end if;
 select count(*) into n from public.chat_community_posts;
 if n<>0 then raise exception 'Cross-college community read leaked % rows',n; end if;
end
$rls$;
reset role;

-- Expired guest sessions cannot continue a private conversation.
reset role;
update public.anon_chat_guest_sessions set created_at=now()-interval '13 hours',expires_at=now()-interval '1 second'
where user_id='20000000-0000-4000-8000-000000000002';
select set_config('request.jwt.claims','{"sub":"20000000-0000-4000-8000-000000000001","is_anonymous":true}',false);
do $expired_peer$
declare cid uuid;
begin
 select id into cid from public.chat_private_conversations
 where college_id='10000000-0000-4000-8000-000000000001' and ended_at is null limit 1;
 if cid is not null then
   begin
     insert into public.chat_private_messages(conversation_id,sender_id,nickname,body)
     values(cid,auth.uid(),'fake','should fail');
     raise exception 'Expired peer was still able to receive private messages';
   exception when insufficient_privilege then
     raise notice 'PASS: expired peer cannot continue private chat';
   end;
 end if;
end
$expired_peer$;

\echo 'Anonymous Chat guest college isolation PostgreSQL runtime passed.'
