\set ON_ERROR_STOP on

-- Isolated PostgreSQL 17 fixture. This test never connects to hosted Supabase.
do $roles$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $roles$;

create table public.colleges (
  id uuid primary key,
  is_active boolean not null
);
create table public.event_submissions (
  id bigint generated always as identity primary key,
  college_id uuid not null references public.colleges(id),
  status text not null default 'pending',
  reviewed_at timestamptz
);

create table public.chat_rooms (id bigint primary key);
create table public.college_email_domains (id bigint primary key);
create table public.event_archive (id bigint primary key);
create table public.events (id bigint primary key);
create table public.fests (id bigint primary key);

insert into public.colleges(id,is_active) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',false);

grant all on table public.chat_rooms, public.college_email_domains, public.colleges,
  public.event_archive, public.event_submissions, public.events, public.fests
  to anon, authenticated, service_role;
grant usage, select on all sequences in schema public to anon, authenticated, service_role;

alter table public.colleges enable row level security;
alter table public.event_submissions enable row level security;

create policy public_colleges_read on public.colleges
  for select to anon using (is_active);
create policy public_event_submission_pending_insert on public.event_submissions
  for insert to anon
  with check (
    status='pending'
    and reviewed_at is null
    and exists (
      select 1 from public.colleges c
      where c.id=college_id and c.is_active
    )
  );

-- Apply only the already-reviewed source ACL migrations in an isolated database.
\i supabase/migrations/20261201120000_revoke_browser_truncate_public.sql
\i supabase/migrations/20261201140000_revoke_unused_anon_dml.sql
\i supabase/migrations/20261202000200_enforce_anon_least_privilege_defaults.sql

do $acl$
begin
  if not has_table_privilege('anon','public.event_submissions','INSERT') then
    raise exception 'FAIL: public pending-submission INSERT was removed';
  end if;
  if has_table_privilege('anon','public.event_submissions','SELECT')
     or has_table_privilege('anon','public.event_submissions','UPDATE')
     or has_table_privilege('anon','public.event_submissions','DELETE')
     or has_table_privilege('anon','public.event_submissions','TRUNCATE')
     or has_table_privilege('anon','public.event_submissions','REFERENCES')
     or has_table_privilege('anon','public.event_submissions','TRIGGER') then
    raise exception 'FAIL: anon retains an unnecessary event_submissions table privilege';
  end if;
  if has_table_privilege('authenticated','public.event_submissions','TRUNCATE') then
    raise exception 'FAIL: authenticated retains browser TRUNCATE';
  end if;
  if not has_table_privilege('service_role','public.event_submissions','INSERT')
     or not has_table_privilege('service_role','public.event_submissions','SELECT')
     or not has_table_privilege('service_role','public.event_submissions','UPDATE')
     or not has_table_privilege('service_role','public.event_submissions','DELETE') then
    raise exception 'FAIL: service_role table access was unexpectedly reduced';
  end if;
end
$acl$;

set role anon;
insert into public.event_submissions(college_id,status,reviewed_at)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','pending',null);

do $rls$
begin
  begin
    insert into public.event_submissions(college_id,status,reviewed_at)
    values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','approved',now());
    raise exception 'FAIL: anon inserted a pre-approved submission';
  exception when insufficient_privilege then
    raise notice 'PASS: anon cannot insert a non-pending or reviewed submission';
  end;
  begin
    insert into public.event_submissions(college_id,status,reviewed_at)
    values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','pending',null);
    raise exception 'FAIL: anon submitted against an inactive college';
  exception when insufficient_privilege then
    raise notice 'PASS: anon cannot submit against an inactive college';
  end;
  begin
    perform * from public.event_submissions;
    raise exception 'FAIL: anon read submissions';
  exception when insufficient_privilege then
    raise notice 'PASS: anon cannot read submissions';
  end;
end
$rls$;
reset role;

do $count$
begin
  if (select count(*) from public.event_submissions) <> 1 then
    raise exception 'FAIL: invalid anonymous attempts changed submission rows';
  end if;
  if not exists (
    select 1 from public.event_submissions
    where status='pending' and reviewed_at is null
      and college_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
  ) then
    raise exception 'FAIL: valid public pending submission was not persisted';
  end if;
  raise notice 'PASS: public event-submission ACL and pending-only RLS runtime checks';
end
$count$;

\echo 'Phase 38 public event-submission ACL runtime checks passed.'
