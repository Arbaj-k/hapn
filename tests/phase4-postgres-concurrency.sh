#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:?PGHOST must point to the disposable CI PostgreSQL service}"
: "${PGDATABASE:?PGDATABASE must name the disposable CI database}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Two fresh synthetic students: one for the hourly issuance boundary, one for
# the single-use completion race. This database was created by the runtime job.
psql -X -v ON_ERROR_STOP=1 <<'SQL'
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values
 ('30000000-0000-4000-8000-000000000004','concurrent-rate@personalmail.com','{"full_name":"Concurrent Rate"}',false,now()),
 ('30000000-0000-4000-8000-000000000005','concurrent-complete@personalmail.com','{"full_name":"Concurrent Complete"}',false,now());

update public.profiles
set college_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
where user_id in (
 '30000000-0000-4000-8000-000000000004',
 '30000000-0000-4000-8000-000000000005'
);

-- Two recent sends leave exactly one slot under the hourly limit of three.
insert into public.college_verification_tokens
 (token_hash,user_id,college_id,college_email,return_path,expires_at,consumed_at)
values
 (repeat('1',64),'30000000-0000-4000-8000-000000000004','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','old1@college-b.edu','/profile/',now()+interval '30 minutes',now()),
 (repeat('2',64),'30000000-0000-4000-8000-000000000004','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','old2@college-b.edu','/profile/',now()+interval '30 minutes',now());

-- One live token will be completed by two independent PostgreSQL sessions.
insert into public.college_verification_tokens
 (token_hash,user_id,college_id,college_email,return_path,expires_at)
values
 (repeat('e',64),'30000000-0000-4000-8000-000000000005','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','once@college-b.edu','/profile/',now()+interval '30 minutes');
SQL

cat > "$tmp/issue-a.sql" <<'SQL'
set role service_role;
select public.issue_college_verification_token(
 repeat('a',64),'30000000-0000-4000-8000-000000000004',
 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','race-a@college-b.edu','/profile/',now()+interval '30 minutes'
);
SQL
cat > "$tmp/issue-b.sql" <<'SQL'
set role service_role;
select public.issue_college_verification_token(
 repeat('b',64),'30000000-0000-4000-8000-000000000004',
 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','race-b@college-b.edu','/profile/',now()+interval '30 minutes'
);
SQL

# Advisory locking must serialize the two requests: one consumes slot three,
# the other observes the limit and returns false.
psql -X -qAt -v ON_ERROR_STOP=1 -f "$tmp/issue-a.sql" >"$tmp/issue-a.out" 2>&1 &
issue_a=$!
psql -X -qAt -v ON_ERROR_STOP=1 -f "$tmp/issue-b.sql" >"$tmp/issue-b.out" 2>&1 &
issue_b=$!
wait "$issue_a"
wait "$issue_b"
issue_values="$(cat "$tmp/issue-a.out" "$tmp/issue-b.out" | tr -d '[:space:]' | fold -w1 | sort | tr -d '\n')"
if [[ "$issue_values" != "ft" && "$issue_values" != "tf" ]]; then
  echo "Concurrent rate-limit assertion failed; expected exactly one true and one false, got: $issue_values" >&2
  cat "$tmp/issue-a.out" "$tmp/issue-b.out" >&2
  exit 1
fi

cat > "$tmp/complete-a.sql" <<'SQL'
set role service_role;
do $body$
begin
  perform public.complete_college_email_verification(
    repeat('e',64),'30000000-0000-4000-8000-000000000005'
  );
  raise notice 'RESULT=SUCCESS';
exception when others then
  raise notice 'RESULT=REJECTED';
end
$body$;
SQL
cp "$tmp/complete-a.sql" "$tmp/complete-b.sql"

# Two sessions race to consume the same token. Exactly one must verify the
# student; the other must observe the consumed token after acquiring the lock.
psql -X -q -v ON_ERROR_STOP=1 -f "$tmp/complete-a.sql" >"$tmp/complete-a.out" 2>&1 &
complete_a=$!
psql -X -q -v ON_ERROR_STOP=1 -f "$tmp/complete-b.sql" >"$tmp/complete-b.out" 2>&1 &
complete_b=$!
wait "$complete_a"
wait "$complete_b"
successes="$(grep -h -c 'RESULT=SUCCESS' "$tmp/complete-a.out" "$tmp/complete-b.out" | awk '{s+=$1} END {print s+0}')"
rejected="$(grep -h -c 'RESULT=REJECTED' "$tmp/complete-a.out" "$tmp/complete-b.out" | awk '{s+=$1} END {print s+0}')"
if [[ "$successes" != "1" || "$rejected" != "1" ]]; then
  echo "Concurrent single-use assertion failed; success=$successes rejected=$rejected" >&2
  cat "$tmp/complete-a.out" "$tmp/complete-b.out" >&2
  exit 1
fi

psql -X -v ON_ERROR_STOP=1 <<'SQL'
do $body$
begin
  if (select count(*) from public.campus_members where user_id='30000000-0000-4000-8000-000000000005') <> 1 then
    raise exception 'concurrent completion created missing or duplicate Campus Board membership';
  end if;
  if not exists (
    select 1 from public.profiles
    where user_id='30000000-0000-4000-8000-000000000005'
      and college_email_verified is true
      and verification_method='email_domain'
  ) then
    raise exception 'concurrent completion did not leave the student verified';
  end if;
end
$body$;
select 'Phase 29 concurrent PostgreSQL tests passed: hourly issuance boundary and single-use token completion.' as result;
SQL
