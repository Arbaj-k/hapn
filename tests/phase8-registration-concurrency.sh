#!/usr/bin/env bash
set -euo pipefail
psql -v ON_ERROR_STOP=1 -f tests/phase8-registration-concurrency-setup.sql
psql -v ON_ERROR_STOP=1 -f tests/phase8-registration-concurrency-session-a.sql &
session_a=$!
set +e
psql -v ON_ERROR_STOP=1 -f tests/phase8-registration-concurrency-session-b.sql
session_b_status=$?
wait "$session_a"
session_a_status=$?
set -e
if [[ "$session_a_status" -ne 0 || "$session_b_status" -ne 0 ]]; then
  echo "Concurrent final-seat test failed (session A=$session_a_status, session B=$session_b_status)." >&2
  exit 1
fi
echo "Phase 8 concurrent final-seat race test passed."
