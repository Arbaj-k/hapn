#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:?PGHOST is required}"
: "${PGUSER:?PGUSER is required}"
: "${PGDATABASE:?PGDATABASE is required}"

psql -v ON_ERROR_STOP=1 -f tests/inbox-idempotency-postgres.sql

key="223e4567-e89b-12d3-a456-426614174000"
query="select public.submit_hapn_inbox_idempotent('$key', null, null, 'Concurrent', 'Student', 'concurrent@example.com', null, 'same payload', 'message', null, null);"
first_file="$(mktemp)"
second_file="$(mktemp)"
trap 'rm -f "$first_file" "$second_file"' EXIT

psql -X -A -t -v ON_ERROR_STOP=1 -c "$query" >"$first_file" &
first_pid=$!
psql -X -A -t -v ON_ERROR_STOP=1 -c "$query" >"$second_file" &
second_pid=$!
wait "$first_pid"
wait "$second_pid"

first_id="$(tr -d '[:space:]' <"$first_file")"
second_id="$(tr -d '[:space:]' <"$second_file")"
if [[ -z "$first_id" || "$first_id" != "$second_id" ]]; then
  echo "Concurrent same-key requests returned different IDs: '$first_id' vs '$second_id'" >&2
  exit 1
fi

count="$(psql -X -A -t -v ON_ERROR_STOP=1 -c "select count(*) from public.hapn_inbox_idempotency where idempotency_key = '$key';" | tr -d '[:space:]')"
if [[ "$count" != "1" ]]; then
  echo "Expected one idempotency mapping, found $count" >&2
  exit 1
fi

echo "PostgreSQL idempotency integration passed: exact replay, conflict, and concurrent duplicate suppression."
