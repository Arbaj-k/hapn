-- Phase 38 production-like overlay on the Phase 31 disposable Supabase legacy fixture.
-- Synthetic data only. Never run against a hosted project.
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
select ('10000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
       'legacy'||n||'@personalmail.com',
       jsonb_build_object('full_name','Legacy Student '||n),false,now()
from generate_series(3,10) n;
insert into public.campus_members(user_id,email,college_id,full_name)
select ('10000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
       'legacy'||n||'@college-a.edu','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Legacy Student '||n
from generate_series(3,10) n;

insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values
 ('20000000-0000-4000-8000-000000000002','college-admin-a@hapn.test','{"full_name":"College Admin A"}',false,now()),
 ('20000000-0000-4000-8000-000000000003','college-admin-b@hapn.test','{"full_name":"College Admin B"}',false,now()),
 ('20000000-0000-4000-8000-000000000004','college-admin-c@hapn.test','{"full_name":"College Admin C"}',false,now());
insert into public.profiles(user_id,email,full_name,role,college_id,is_active)
values
 ('20000000-0000-4000-8000-000000000002','college-admin-a@hapn.test','College Admin A','college_admin','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
 ('20000000-0000-4000-8000-000000000003','college-admin-b@hapn.test','College Admin B','college_admin','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true),
 ('20000000-0000-4000-8000-000000000004','college-admin-c@hapn.test','College Admin C','college_admin','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);

-- One ordinary Auth identity exercises the generic backfill branch.
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values ('30000000-0000-4000-8000-000000000001','orphan@personalmail.com','{"full_name":"Generic Backfill"}',false,now());
-- One invited identity must not be auto-provisioned.
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values ('30000000-0000-4000-8000-000000000002','invited@personalmail.com','{"full_name":"Invited Admin"}',false,now());
insert into public.admin_invitations(email,status,expires_at)
values ('invited@personalmail.com','pending',now()+interval '2 days');

create table public.admin_audit_log (
  id bigint generated always as identity primary key,
  actor_user_id uuid null,
  action text not null,
  target_table text not null,
  target_id text,
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz not null default pg_catalog.now(),
  constraint admin_audit_log_action_length check (length(action) between 1 and 80),
  constraint admin_audit_log_target_table_length check (length(target_table) between 1 and 80)
);
alter table public.admin_audit_log enable row level security;
revoke all on public.admin_audit_log from public, anon, authenticated, service_role;
grant select on public.admin_audit_log to authenticated, service_role;
grant insert on public.admin_audit_log to service_role;

create or replace function public.capture_admin_security_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_old jsonb;
  v_new jsonb;
  v_before jsonb;
  v_after jsonb;
  v_id text;
  v_action text;
  v_relevant_change boolean := true;
begin
  if tg_op <> 'INSERT' then v_old := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then v_new := to_jsonb(new); end if;

  if tg_op = 'INSERT' then
    v_action := 'insert';
  elsif tg_op = 'DELETE' then
    v_action := 'delete';
  else
    v_action := 'update';
  end if;

  if tg_table_name = 'profiles' then
    v_id := coalesce(v_new->>'user_id', v_old->>'user_id');
    v_before := case when v_old is null then null else
      jsonb_build_object('role',v_old->>'role','college_id',v_old->>'college_id','is_active',v_old->>'is_active') end;
    v_after := case when v_new is null then null else
      jsonb_build_object('role',v_new->>'role','college_id',v_new->>'college_id','is_active',v_new->>'is_active') end;
    if tg_op = 'UPDATE' then v_relevant_change := v_before is distinct from v_after; end if;
  elsif tg_table_name = 'colleges' then
    v_id := coalesce(v_new->>'id',v_old->>'id');
    v_before := case when v_old is null then null else
      jsonb_build_object('name',v_old->>'name','is_active',v_old->>'is_active') end;
    v_after := case when v_new is null then null else
      jsonb_build_object('name',v_new->>'name','is_active',v_new->>'is_active') end;
    if tg_op = 'UPDATE' then v_relevant_change := v_before is distinct from v_after; end if;
  elsif tg_table_name = 'college_feature_flags' then
    v_id := coalesce(v_new->>'id',v_old->>'id');
    v_before := case when v_old is null then null else
      jsonb_build_object('feature_key',v_old->>'feature_key','college_id',v_old->>'college_id','enabled',v_old->>'enabled') end;
    v_after := case when v_new is null then null else
      jsonb_build_object('feature_key',v_new->>'feature_key','college_id',v_new->>'college_id','enabled',v_new->>'enabled') end;
    if tg_op = 'UPDATE' then v_relevant_change := v_before is distinct from v_after; end if;
  elsif tg_table_name = 'hapn_inbox' then
    if tg_op <> 'UPDATE' then
      if tg_op = 'DELETE' then return old; end if;
      return new;
    end if;
    v_id := v_new->>'id';
    v_before := jsonb_build_object(
      'status',v_old->>'status',
      'replied_by',v_old->>'replied_by',
      'replied_at',v_old->>'replied_at',
      'reply_present',(v_old->>'admin_reply') is not null
    );
    v_after := jsonb_build_object(
      'status',v_new->>'status',
      'replied_by',v_new->>'replied_by',
      'replied_at',v_new->>'replied_at',
      'reply_present',(v_new->>'admin_reply') is not null
    );
    v_relevant_change := v_before is distinct from v_after
      or (v_old->'admin_reply') is distinct from (v_new->'admin_reply');
  else
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  if not v_relevant_change then return new; end if;

  insert into public.admin_audit_log (
    actor_user_id, action, target_table, target_id, before_data, after_data
  ) values (
    auth.uid(),
    tg_table_name || '.' || v_action,
    tg_table_name,
    v_id,
    v_before,
    v_after
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end
$function$;
revoke all on function public.capture_admin_security_audit() from public, anon, authenticated;
create trigger profiles_security_audit
after insert or update or delete on public.profiles
for each row execute function public.capture_admin_security_audit();

-- Recreate the legacy domain-gated Auth trigger found on production before Phase 4.
create or replace function public.handle_campus_member_signup()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 if coalesce(new.is_anonymous,false) or new.email is null then return new; end if;
 if not exists (
   select 1 from public.college_email_domains d
   where d.is_active and lower(new.email) like '%@'||d.domain
 ) then
   raise exception 'This email domain is not approved for Campus Board';
 end if;
 insert into public.campus_members(user_id,email,college_id)
 select new.id,lower(new.email),d.college_id
 from public.college_email_domains d
 where d.is_active and lower(new.email) like '%@'||d.domain
 limit 1
 on conflict(user_id) do nothing;
 return new;
end
$$;
create trigger on_auth_user_created_campus_member
after insert on auth.users
for each row execute function public.handle_campus_member_signup();
