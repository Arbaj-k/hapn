#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:?PGHOST must point to the disposable CI PostgreSQL service}"
: "${PGDATABASE:?PGDATABASE must name the disposable CI database}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Fresh students dedicated to the manual-verification race. This runs only
# after phase4-postgres-runtime.sql has applied the full disposable migration chain.
psql -X -v ON_ERROR_STOP=1 <<'SQL'
insert into auth.users(id,email,raw_user_meta_data,is_anonymous,email_confirmed_at)
values
 ('30000000-0000-4000-8000-000000000006','manual-race@personalmail.com','{"full_name":"Manual Race"}',false,now()),
 ('30000000-0000-4000-8000-000000000007','manual-cap@personalmail.com','{"full_name":"Manual Cap"}',false,now());

update public.profiles
set college_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
where user_id in (
 '30000000-0000-4000-8000-000000000006',
 '30000000-0000-4000-8000-000000000007'
);

insert into public.college_verification_requests(user_id,college_id,college_email,status)
select '30000000-0000-4000-8000-000000000007',
       'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
       'cap-'||n||'@college-b.edu','rejected'
from generate_series(1,3) n;

-- Hold the winning insert briefly so independent sessions overlap on the
-- transaction-scoped advisory lock and exercise the race deterministically.
create or replace function public.test_delay_manual_verification_insert()
returns trigger language plpgsql as $body$
begin
  if new.user_id='30000000-0000-4000-8000-000000000006' then
    perform pg_catalog.pg_sleep(0.5);
  end if;
  return new;
end
$body$;
create trigger test_delay_manual_verification_insert
before insert on public.college_verification_requests
for each row execute function public.test_delay_manual_verification_insert();
SQL

for i in $(seq 1 8); do
  (
    psql -X -qAt -v ON_ERROR_STOP=1 \
      -c "set role authenticated; set request.jwt.claim.sub='30000000-0000-4000-8000-000000000006'; select public.request_manual_college_verification('race-$i@college-b.edu','parallel test');" \
      >"$tmp/pending-$i.out" 2>"$tmp/pending-$i.err"
  ) &
done
wait || true
successes=0
for i in $(seq 1 8); do
  if [ -s "$tmp/pending-$i.out" ]; then successes=$((successes+1)); fi
done
if [ "$successes" -ne 1 ]; then
  echo "Expected exactly one accepted concurrent manual request; got $successes" >&2
  cat "$tmp"/pending-*.err >&2
  exit 1
fi
for i in $(seq 1 8); do
  if [ ! -s "$tmp/pending-$i.out" ] && ! grep -q "already have a pending verification request" "$tmp/pending-$i.err"; then
    echo "Pending-request race $i failed unexpectedly:" >&2
    cat "$tmp/pending-$i.err" >&2
    exit 1
  fi
done

for i in $(seq 1 8); do
  (
    psql -X -qAt -v ON_ERROR_STOP=1 \
      -c "set role authenticated; set request.jwt.claim.sub='30000000-0000-4000-8000-000000000007'; select public.request_manual_college_verification('cap-$i@college-b.edu','parallel limit test');" \
      >"$tmp/cap-$i.out" 2>"$tmp/cap-$i.err"
  ) &
done
wait || true
successes=0
for i in $(seq 1 8); do
  if [ -s "$tmp/cap-$i.out" ]; then successes=$((successes+1)); fi
done
if [ "$successes" -ne 0 ]; then
  echo "Expected zero accepted requests at the 3-per-24h cap; got $successes" >&2
  cat "$tmp"/cap-*.err >&2
  exit 1
fi
for i in $(seq 1 8); do
  if ! grep -qi "submitted too many manual verification requests" "$tmp/cap-$i.err"; then
    echo "Rate-limit request $i failed unexpectedly:" >&2
    cat "$tmp/cap-$i.err" >&2
    exit 1
  fi
done

psql -X -v ON_ERROR_STOP=1 <<'SQL'
do $body$
begin
  if (select count(*) from public.college_verification_requests
      where user_id='30000000-0000-4000-8000-000000000006' and status='pending') <> 1 then
    raise exception 'pending-request race did not leave exactly one pending request';
  end if;
  if (select count(*) from public.college_verification_requests
      where user_id='30000000-0000-4000-8000-000000000007'
        and created_at > now()-interval '24 hours') <> 3 then
    raise exception 'rate-limit race changed the 3-per-24-hour request count';
  end if;
end
$body$;
select 'Phase 4 manual verification concurrency passed: 1/8 pending race accepted; 0/8 accepted at the 3-per-24-hour cap.' as result;
SQL
