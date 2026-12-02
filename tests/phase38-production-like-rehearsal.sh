#!/usr/bin/env bash
set -euo pipefail
: "${DB_URL:?DB_URL required}"
: "${API_URL:?API_URL required}"
: "${ANON_KEY:?ANON_KEY required}"
psql "$DB_URL" -v ON_ERROR_STOP=1 -f "$GITHUB_WORKSPACE/tests/phase31-supabase-phase4-setup.sql"
psql "$DB_URL" -v ON_ERROR_STOP=1 -f "$GITHUB_WORKSPACE/tests/phase38-production-like-overlay.sql"
# Confirm the old production-style trigger is present before migration.
psql "$DB_URL" -X -v ON_ERROR_STOP=1 -Atc "select case when exists(select 1 from pg_trigger where tgname='on_auth_user_created_campus_member' and not tgisinternal) then 'legacy-trigger-present' else 'missing' end" | grep -qx legacy-trigger-present
for migration in "$GITHUB_WORKSPACE"/supabase/migrations/20261202170000_phase4_college_verification_student_profiles.sql "$GITHUB_WORKSPACE"/supabase/migrations/20261202170100_phase4_finalize_student_verification.sql "$GITHUB_WORKSPACE"/supabase/migrations/20261202170200_phase4_verification_request_cancellation_status.sql "$GITHUB_WORKSPACE"/supabase/migrations/20261202170300_phase4_atomic_email_verification_rate_limit.sql "$GITHUB_WORKSPACE"/supabase/migrations/20261202170400_phase4_public_student_profile_ids.sql; do
 psql "$DB_URL" -v ON_ERROR_STOP=1 -f "$migration"
done
# Verify legacy admin preservation, ten verified legacy-member backfills, generic backfill,
# invitation exclusion, audit side effects, and trigger replacement.
psql "$DB_URL" -X -v ON_ERROR_STOP=1 <<'SQL'
do $$
begin
 if (select count(*) from public.profiles where role in ('super_admin','college_admin')) <> 4 then raise exception 'admin profile count changed'; end if;
 if (select count(*) from public.profiles where role='student' and college_email_verified and verification_method='email_domain') <> 10 then raise exception 'legacy member backfill count/verified state incorrect'; end if;
 if not exists(select 1 from public.profiles where user_id='30000000-0000-4000-8000-000000000001' and role='student' and college_email_verified=false) then raise exception 'generic Auth backfill missing'; end if;
 if exists(select 1 from public.profiles where user_id='30000000-0000-4000-8000-000000000002') then raise exception 'pending invited identity was provisioned'; end if;
 if (select count(*) from public.campus_members) <> 10 then raise exception 'legacy memberships changed during migration'; end if;
 if (select count(*) from public.admin_audit_log where action='profiles.insert' and target_table='profiles') <> 11 then raise exception 'expected 11 profile backfill audit events'; end if;
 if not exists(select 1 from pg_trigger where tgname='on_auth_user_created_campus_member' and not tgisinternal) then raise exception 'replacement Auth trigger missing'; end if;
end $$;
SQL
# Re-run the migration's two INSERT...ON CONFLICT backfill statements exactly: they must be no-ops.
psql "$DB_URL" -X -v ON_ERROR_STOP=1 <<'SQL'
insert into public.profiles(user_id,email,full_name,role,college_id,is_active,college_email,college_email_verified,verified_campus_badge,campus_verified_at,verification_method)
select m.user_id,lower(coalesce(u.email,m.email)),m.full_name,'student',m.college_id,true,lower(m.email),true,true,coalesce(m.updated_at,m.created_at),'email_domain'
from public.campus_members m join auth.users u on u.id=m.user_id
on conflict(user_id) do nothing;
insert into public.profiles(user_id,email,full_name,role,is_active)
select u.id,lower(u.email),nullif(trim(coalesce(u.raw_user_meta_data->>'full_name',u.raw_user_meta_data->>'name','')),''),'student',true
from auth.users u where u.email is not null and coalesce(u.is_anonymous,false)=false
and not exists(select 1 from public.profiles p where p.user_id=u.id)
and not exists(select 1 from public.admin_invitations i where lower(i.email)=lower(u.email) and i.status='pending' and i.expires_at>now())
on conflict(user_id) do nothing;
do $$ begin
 if (select count(*) from public.profiles) <> 15 then raise exception 'backfill rerun changed profile count'; end if;
 if (select count(*) from public.admin_audit_log where action='profiles.insert' and target_table='profiles') <> 11 then raise exception 'backfill rerun emitted duplicate audit events'; end if;
end $$;
SQL
# Test new personal-email signup: student profile is provisioned, but no college membership.
signup="$(curl -sS -w '\n%{http_code}' -X POST "$API_URL/auth/v1/signup" -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' -d '{"email":"phase38-personal-signup@personalmail.test","password":"Phase38-Test-Password-Aa9!","data":{"full_name":"Phase 38 Signup"}}')"
code="$(tail -n1 <<<"$signup")"; body="$(sed '$d' <<<"$signup")"
[[ "$code" == "200" || "$code" == "201" ]] || { echo "personal-email signup failed: HTTP $code $body" >&2; exit 1; }
uid="$(jq -r '.user.id // .id // empty' <<<"$body")"
[[ -n "$uid" ]] || { echo "signup did not return Auth user id" >&2; exit 1; }
# Keep the assertion outside a dollar-quoted DO block: psql variable interpolation
# and dollar-quote parsing differ across the bundled client versions.
signup_check="$(psql "$DB_URL" -X -v ON_ERROR_STOP=1 -Atc "select case
 when exists(select 1 from public.profiles where user_id='$uid'::uuid and role='student' and college_email_verified=false)
  and not exists(select 1 from public.campus_members where user_id='$uid'::uuid)
 then 'pass' else 'fail' end")"
[[ "$signup_check" == "pass" ]] || { echo "new personal-email signup was not provisioned as an unverified student outside Campus Board" >&2; exit 1; }
echo "Phase 38 PASS: production-like legacy trigger replaced; 4 admin profiles preserved; 10 verified Campus Member rows backfilled; generic Auth backfill and pending-invite exclusion verified; 11 audit events; idempotent backfill rerun; new personal-email signup remains unverified and outside Campus Board."
