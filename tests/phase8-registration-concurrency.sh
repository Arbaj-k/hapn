#!/usr/bin/env bash
set -euo pipefail
psql -v ON_ERROR_STOP=1 -f tests/phase8-registration-concurrency-setup.sql

PGAPPNAME=hapn-phase8-session-a psql -v ON_ERROR_STOP=1 -f tests/phase8-registration-concurrency-session-a.sql &
session_a=$!
PGAPPNAME=hapn-phase8-session-b psql -v ON_ERROR_STOP=1 -f tests/phase8-registration-concurrency-session-b.sql &
session_b=$!

blocked=0
for attempt in $(seq 1 150); do
  if [[ "$(psql -X -A -t -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='hapn-phase8-session-b' AND state='active' AND wait_event_type='Lock'")" -gt 0 ]]; then
    blocked=1
    break
  fi
  if ! kill -0 "$session_b" 2>/dev/null; then
    break
  fi
  sleep 0.2
done

# Release session A only after B is confirmed waiting on the event-row lock.
psql -v ON_ERROR_STOP=1 -c "UPDATE public.phase8_test_coordination SET release_session_a=true WHERE id=1"

set +e
wait "$session_a"
session_a_status=$?
wait "$session_b"
session_b_status=$?
set -e

if [[ "$blocked" -ne 1 || "$session_a_status" -ne 0 || "$session_b_status" -ne 0 ]]; then
  echo "Concurrent final-seat test failed (blocked=$blocked, session A=$session_a_status, session B=$session_b_status)." >&2
  exit 1
fi
echo "Phase 8 concurrent final-seat race test passed; session B was observed waiting on a database lock before session A committed."
