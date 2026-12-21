-- Continuation of tests/phase7-college-staff-clubs-postgres-runtime.sql.
-- Runs against the disposable Phase 7 fixture after staff and legacy club checks.
\echo 'Running separate club-account authorization runtime checks'

alter table public.profiles add column if not exists full_name text;
alter table public.profiles add column if not exists department text;

create table if not exists public.events (
  id uuid primary key default gen_random_uuid(),
  title text,
  poster_url text,
  "date" date,
  "time" time,
  venue text,
  organizer text,
  category text,
  short_description text,
  description text,
  registration_deadline date,
  registration_link text,
  is_published boolean not null default true,
  is_featured boolean not null default false,
  is_pinned boolean not null default false,
  visibility_scope text not null default 'college',
  college_id uuid not null references public.colleges(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.events
  add column if not exists club_id uuid references public.clubs(id) on delete set null,
  add column if not exists club_review_status text not null default 'approved',
  add column if not exists club_review_note text,
  add column if not exists visibility_scope text not null default 'college',
  add column if not exists is_published boolean not null default true,
  add column if not exists is_featured boolean not null default false,
  add column if not exists is_pinned boolean not null default false;
alter table public.events enable row level security;
grant select,insert,update on public.events to authenticated;

create table if not exists public.event_registrations (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete cascade,
  registered_at timestamptz not null default now(),
  status text not null default 'registered',
  cancelled_at timestamptz
);

create schema if not exists storage;
create table if not exists storage.objects (
  id bigint generated always as identity primary key,
  bucket_id text not null,
  name text not null
);
alter table storage.objects enable row level security;
grant usage on schema storage to authenticated;
grant insert,update,delete on storage.objects to authenticated;
create or replace function storage.foldername(name text)
returns text[]
language sql immutable set search_path=''
as $folder$
  select case
    when pg_catalog.strpos(name,'/')=0 then array[]::text[]
    else pg_catalog.string_to_array(pg_catalog.regexp_replace(name,'/[^/]*$',''),'/')
  end;
$folder$;

\i supabase/migrations/20261205070000_club_event_publishing_permissions.sql
\i supabase/migrations/20261205080000_club_event_poster_access.sql
\i supabase/migrations/20261205090000_harden_club_event_authorization.sql
\i supabase/migrations/20261205100000_club_event_live_session_helpers.sql
\i supabase/migrations/20261205110000_club_lead_event_delete_scope.sql
\i supabase/migrations/20261205120000_club_event_integrity_and_audit.sql
\i supabase/migrations/20261205140000_require_active_student_for_club_event_access.sql
\i supabase/migrations/20261206110000_secure_and_audit_club_membership_updates.sql
\i supabase/migrations/20261206120000_enforce_college_admin_mfa_for_club_management.sql
\i supabase/migrations/20261209130000_club_account_event_authorization.sql

-- Club accounts are independent from student profiles and accept personal email domains.
-- Generate a per-run token so fixtures cannot collide with tokens created by prior migration tests.
create temporary table club_runtime_token(token_hash text not null);
insert into club_runtime_token values (md5(random()::text || clock_timestamp()::text) || md5(random()::text || clock_timestamp()::text));
-- The test switches to the authenticated role to exercise the invitation RPC;
-- allow that role to read only this per-session fixture token.
grant select on club_runtime_token to authenticated;
reset role;
delete from public.profiles where user_id='44444444-4444-4444-8444-444444444444';
update auth.users
  set email='club.manager@personal.test',email_confirmed_at='2026-12-09T08:00:00Z'
  where id='44444444-4444-4444-8444-444444444444';
insert into public.club_account_invitations(
  club_id,email,token_hash,status,invited_by,expires_at
)
select c.id,'club.manager@personal.test',(select token_hash from club_runtime_token),'pending',
  '22222222-2222-4222-8222-222222222222',now()+interval '7 days'
from public.clubs c where c.slug='college-b-club';

select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}',false);
set role authenticated;

select public.accept_club_account_invitation((select token_hash from club_runtime_token));
reset role;
do $club_profile_absence$ begin
  if exists(select 1 from public.profiles where user_id='44444444-4444-4444-8444-444444444444') then
    raise exception 'FAIL: club account fixture unexpectedly has a student/admin profile';
  end if;
end $club_profile_absence$;
set role authenticated;
do $club_invite_accept$ begin
  if (select count(*) from public.my_club_accounts()) <> 1 then
    raise exception 'FAIL: accepted club account did not receive exactly one scoped club';
  end if;
  if exists(select 1 from public.my_club_accounts() where club_name <> 'College B Club') then
    raise exception 'FAIL: club account received an unexpected club assignment';
  end if;
  if public.is_my_club_event_admin() is not false then
    raise exception 'FAIL: legacy student lead membership still grants admin routing';
  end if;
  if has_function_privilege('authenticated','public.my_managed_clubs()','EXECUTE') then
    raise exception 'FAIL: legacy managed-club helper remains executable';
  end if;
  if has_table_privilege('authenticated','public.club_memberships','SELECT') then
    raise exception 'FAIL: browser role still has club membership table access';
  end if;
  if has_function_privilege('authenticated','public.set_club_event_publish_policy(uuid,boolean)','EXECUTE') then
    raise exception 'FAIL: legacy direct-publish RPC remains executable';
  end if;
end $club_invite_accept$;

-- A club account may submit only to the club explicitly assigned to this Auth user.
insert into public.events(title,college_id,club_id,is_published,club_review_status)
select 'Club B account event',c.college_id,c.id,false,'pending'
from public.clubs c where c.slug='college-b-club';

do $club_event_scope$ declare v_college_a uuid; v_club_a uuid; begin
  select c.college_id,c.id into v_college_a,v_club_a
  from public.clubs c where c.slug='approved-public';
  begin
    insert into public.events(title,college_id,club_id,is_published,club_review_status)
    values('Cross-college event',v_college_a,v_club_a,false,'pending');
    raise exception 'FAIL: club account created an event for another college';
  exception when insufficient_privilege then null;
  end;
  if (select count(*) from public.events where club_id=v_club_a) <> 0 then
    raise exception 'FAIL: club account read another club event';
  end if;
end $club_event_scope$;

-- Poster object paths are scoped to both college and club, not only college.
do $club_poster_scope$ declare v_college_a uuid; v_club_a uuid; v_college_b uuid; v_club_b uuid; begin
  select c.college_id,c.id into v_college_a,v_club_a from public.clubs c where c.slug='approved-public';
  select c.college_id,c.id into v_college_b,v_club_b from public.clubs c where c.slug='college-b-club';
  begin
    insert into storage.objects(bucket_id,name)
    values('event-posters',v_college_a::text||'/'||v_club_a::text||'/foreign.png');
    raise exception 'FAIL: club account uploaded a poster to another club';
  exception when insufficient_privilege then null;
  end;
  insert into storage.objects(bucket_id,name)
  values('event-posters',v_college_b::text||'/'||v_club_b::text||'/own.png');
end $club_poster_scope$;

-- Only the College Admin can approve. Resolve the fixture event ID as the
-- database owner first; the pending row is intentionally not public to clients.
reset role;
select id as club_b_event_id from public.events where title='Club B account event' \gset
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}',false);
set role authenticated;
select public.review_club_event(:'club_b_event_id'::uuid,true,null);
reset role;
do $club_review_state$ begin
  if not exists(select 1 from public.events where title='Club B account event' and is_published=true and club_review_status='approved') then
    raise exception 'FAIL: College Admin approval did not publish the event';
  end if;
end $club_review_state$;

select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}',false);
set role authenticated;
update public.events
  set title='Club B event edited',is_published=false,club_review_status='pending',club_review_note=null,visibility_scope='college',is_featured=false,is_pinned=false
  where title='Club B account event';
reset role;
do $club_edit_resubmission$ begin
  if not exists(select 1 from public.events where title='Club B event edited' and is_published=false and club_review_status='pending') then
    raise exception 'FAIL: editing an approved event did not return it to pending review';
  end if;
end $club_edit_resubmission$;

-- A club account cannot inspect student registration PII or use College Admin invitation context.
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}',false);
set role authenticated;
do $club_privilege_boundary$ begin
  begin
    perform * from public.college_event_registration_roster((select id from public.events where title='Club B event edited' order by created_at desc limit 1));
    raise exception 'FAIL: club account read the student registration roster';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.club_invitation_college_id();
    raise exception 'FAIL: club account received College Admin invitation context';
  exception when insufficient_privilege then null;
  end;
end $club_privilege_boundary$;
reset role;

-- Expired invitations are rejected even when the invited email matches.
reset role;
insert into public.club_account_invitations(
  club_id,email,token_hash,status,invited_by,expires_at
)
select c.id,'club.manager@personal.test',repeat('b',64),'pending',
  '22222222-2222-4222-8222-222222222222',now()-interval '1 minute'
from public.clubs c where c.slug='college-b-club';
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}',false);
set role authenticated;
do $club_invite_expired$ begin
  begin
    perform public.accept_club_account_invitation(repeat('b',64));
    raise exception 'FAIL: expired club invitation was accepted';
  exception when sqlstate '22023' then null;
  end;
end $club_invite_expired$;
reset role;

-- The same verified user cannot replay the invitation or accept a mismatched email.
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}',false);
set role authenticated;
do $club_invite_replay$ begin
  begin
    perform public.accept_club_account_invitation((select token_hash from club_runtime_token));
    raise exception 'FAIL: club invitation replay was accepted';
  exception when sqlstate '22023' then null;
  end;
end $club_invite_replay$;
reset role;
insert into public.club_account_invitations(
  club_id,email,token_hash,status,invited_by,expires_at
)
select c.id,'different@personal.test',repeat('f',64),'pending',
  '22222222-2222-4222-8222-222222222222',now()+interval '7 days'
from public.clubs c where c.slug='college-b-club';
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
select set_config('request.jwt.claims','{"sub":"44444444-4444-4444-8444-444444444444","aal":"aal1","session_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd"}',false);
set role authenticated;
do $club_invite_email_binding$ begin
  begin
    perform public.accept_club_account_invitation(repeat('f',64));
    raise exception 'FAIL: mismatched email accepted a club invitation';
  exception when insufficient_privilege then null;
  end;
end $club_invite_email_binding$;
reset role;

-- A replacement invitation activates one new login and revokes the old login.
reset role;
update auth.users set email='replacement.manager@personal.test',email_confirmed_at=now()
  where id='55555555-5555-4555-8555-555555555555';
insert into auth.sessions values('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','55555555-5555-4555-8555-555555555555');
insert into public.club_account_invitations(
  club_id,email,token_hash,status,invited_by,expires_at
)
select c.id,'replacement.manager@personal.test',repeat('a',64),'pending',
  '22222222-2222-4222-8222-222222222222',now()+interval '7 days'
from public.clubs c where c.slug='college-b-club';
select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',false);
select set_config('request.jwt.claims','{"sub":"55555555-5555-4555-8555-555555555555","aal":"aal1","session_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}',false);
set role authenticated;
select public.accept_club_account_invitation(repeat('a',64));
-- Inspect revoked historical assignments as the database owner; authenticated
-- RLS intentionally exposes only the current active assignment to the new user.
reset role;
do $club_single_active_login$ begin
  if (select count(*) from public.club_accounts where club_id=(select id from public.clubs where slug='college-b-club') and status='active') <> 1 then
    raise exception 'FAIL: club has more than one active login';
  end if;
  if not exists(select 1 from public.club_accounts where user_id='44444444-4444-4444-8444-444444444444' and status='revoked') then
    raise exception 'FAIL: previous club login was not revoked after replacement acceptance';
  end if;
  if (select count(*) from public.my_club_accounts()) <> 1 then
    raise exception 'FAIL: replacement club login did not receive its single club assignment';
  end if;
end $club_single_active_login$;
reset role;

select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","aal":"aal2","session_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}',false);
set role authenticated;
do $college_admin_scope$ begin
  if public.club_invitation_college_id() <> 'bbbbbbbb-2222-4222-8222-222222222222'::uuid then
    raise exception 'FAIL: College Admin invitation context returned the wrong college';
  end if;
end $college_admin_scope$;
reset role;

\echo 'PASS: isolated club accounts, personal-email invitation, event tenant isolation, poster scope, approval-only edits, and privilege boundaries'
