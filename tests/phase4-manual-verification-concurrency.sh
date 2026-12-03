#!/usr/bin/env bash
set -euo pipefail
: "${DATABASE_URL:?DATABASE_URL is required}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$ROOT/tests/fixtures/phase4-manual-verification-concurrency.sql"
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$ROOT/supabase/migrations/20261202160000_phase4_atomic_manual_verification_requests.sql"

# Eight simultaneous submissions for one student must produce exactly one
# pending request; all other sessions must observe the committed pending row.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
for i in $(seq 1 8); do
  (
    psql "$DATABASE_URL" -X -qAt -v ON_ERROR_STOP=1 \
      -c "set request.jwt.claim.sub='11111111-1111-1111-1111-111111111111'; select public.request_manual_college_verification('student1@college.edu', 'parallel test');" \
      >"$tmp/one-$i.out" 2>"$tmp/one-$i.err"
  ) &
done
wait || true
successes=0
for i in $(seq 1 8); do
  if [ -s "$tmp/one-$i.out" ]; then successes=$((successes+1)); fi
done
if [ "$successes" -ne 1 ]; then
  echo "Expected exactly one accepted concurrent request; got $successes"
  cat "$tmp"/*.err
  exit 1
fi
for i in $(seq 1 8); do
  if [ ! -s "$tmp/one-$i.out" ] && ! grep -q "already have a pending verification request" "$tmp/one-$i.err"; then
    echo "Concurrent request $i failed for an unexpected reason:"
    cat "$tmp/one-$i.err"
    exit 1
  fi
done

# A second student already at the 3-per-24-hour limit must get zero accepted
# requests even when eight sessions race at once.
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 <<'SQL'
insert into public.college_verification_requests(user_id,college_id,college_email,status)
select '22222222-2222-2222-2222-222222222222',
       'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
       'student2@college.edu','rejected'
from generate_series(1,3);
SQL
for i in $(seq 1 8); do
  (
    psql "$DATABASE_URL" -X -qAt -v ON_ERROR_STOP=1 \
      -c "set request.jwt.claim.sub='22222222-2222-2222-2222-222222222222'; select public.request_manual_college_verification('student2@college.edu', 'parallel limit test');" \
      >"$tmp/two-$i.out" 2>"$tmp/two-$i.err"
  ) &
done
wait || true
successes=0
for i in $(seq 1 8); do
  if [ -s "$tmp/two-$i.out" ]; then successes=$((successes+1)); fi
done
if [ "$successes" -ne 0 ]; then
  echo "Expected zero accepted requests at the 24-hour cap; got $successes"
  cat "$tmp"/two-*.err
  exit 1
fi
for i in $(seq 1 8); do
  if ! grep -qi "submitted too many manual verification requests" "$tmp/two-$i.err"; then
    echo "Rate-limit request $i failed for an unexpected reason:"
    cat "$tmp/two-$i.err"
    exit 1
  fi
done
echo "PostgreSQL concurrency integration passed: 1/8 accepted for pending guard; 0/8 accepted at 3-per-24h cap."
