\set ON_ERROR_STOP on

-- DB-04 synthetic PostgreSQL regression test; no production records or credentials.
do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
end
$roles$;

create table public.event_submissions (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  submitter_name text not null,
  submitter_email text not null,
  status text not null default 'pending',
  created_at timestamptz not null default now()
);

-- Preserve representative existing permissions and RLS; migration must not alter them.
alter table public.event_submissions enable row level security;
grant insert on public.event_submissions to anon, authenticated;
create policy event_submissions_public_insert on public.event_submissions
  for insert to anon, authenticated with check (true);

\ir ../supabase/migrations/20261207130000_phase_event_submission_rate_limit.sql

do $normalization_and_limit$
declare
  v_count integer;
begin
  insert into public.event_submissions(title,submitter_name,submitter_email)
    values ('one','Synthetic','  TEST.User@Example.COM  ');
  insert into public.event_submissions(title,submitter_name,submitter_email)
    values ('two','Synthetic','test.user@example.com');
  insert into public.event_submissions(title,submitter_name,submitter_email)
    values ('three','Synthetic','TEST.USER@example.com');

  select count(*) into v_count from public.event_submissions
    where lower(btrim(submitter_email))='test.user@example.com';
  if v_count <> 3 then raise exception 'Expected three normalized submissions'; end if;

  begin
    insert into public.event_submissions(title,submitter_name,submitter_email)
      values ('four','Synthetic',' test.user@EXAMPLE.com ');
    raise exception 'Fourth submission unexpectedly passed';
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'Too many submissions from this email. Please try again later.' then raise; end if;
  end;

  -- Different normalized email has an independent quota.
  insert into public.event_submissions(title,submitter_name,submitter_email)
    values ('other','Synthetic','another@example.com');
end
$normalization_and_limit$;

do $invalid_email$
begin
  begin
    insert into public.event_submissions(title,submitter_name,submitter_email)
      values ('blank','Synthetic','   ');
    raise exception 'Blank email unexpectedly passed';
  exception when sqlstate '22023' then
    if sqlerrm <> 'Please enter a valid email address.' then raise; end if;
  end;

  begin
    insert into public.event_submissions(title,submitter_name,submitter_email)
      values ('too long','Synthetic',repeat('a',245)||'@example.com');
    raise exception 'Overlong email unexpectedly passed';
  exception when sqlstate '22023' then
    if sqlerrm <> 'Please enter a valid email address.' then raise; end if;
  end;
end
$invalid_email$;

do $preserved_controls$
begin
  if not (select relrowsecurity from pg_class where oid='public.event_submissions'::regclass) then
    raise exception 'Existing RLS enablement was changed';
  end if;
  if not has_table_privilege('anon','public.event_submissions','INSERT') then
    raise exception 'Existing anon INSERT grant was changed';
  end if;
  if not has_table_privilege('authenticated','public.event_submissions','INSERT') then
    raise exception 'Existing authenticated INSERT grant was changed';
  end if;
  if not exists(select 1 from pg_policies where schemaname='public'
      and tablename='event_submissions' and policyname='event_submissions_public_insert') then
    raise exception 'Existing submission policy was changed';
  end if;
  if not exists(select 1 from pg_trigger where tgrelid='public.event_submissions'::regclass
      and tgname='event_submission_rate_limit' and not tgisinternal) then
    raise exception 'Rate-limit trigger was not installed';
  end if;
  if not exists(select 1 from pg_indexes where schemaname='public'
      and tablename='event_submissions' and indexname='event_submissions_email_created_idx') then
    raise exception 'Normalized email index was not installed';
  end if;
end
$preserved_controls$;

select 'DB-04 synthetic event submission rate-limit tests passed' as result;
