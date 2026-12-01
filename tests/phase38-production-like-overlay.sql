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

create table public.admin_audit_log(
 id bigserial primary key,
 actor_user_id uuid,
 action text not null,
 entity_type text not null,
 entity_id text,
 created_at timestamptz not null default now()
);
create or replace function public.capture_admin_security_audit()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 insert into public.admin_audit_log(actor_user_id,action,entity_type,entity_id)
 values (auth.uid(),lower(tg_op),'profile',new.user_id::text);
 return new;
end
$$;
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
