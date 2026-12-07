#!/usr/bin/env bash
set -euo pipefail

host="${PGHOST:-127.0.0.1}"
port="${PGPORT:-5432}"
user="${PGUSER:-postgres}"
database="${PGDATABASE:-hapn_event_submission_runtime}"
password="${PGPASSWORD:-postgres}"
email="db04-concurrency-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}@example.edu"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for n in 1 2 3 4; do
  (
    if PGPASSWORD="$password" psql -h "$host" -p "$port" -U "$user" -d "$database" \
      -v ON_ERROR_STOP=1 -c "insert into public.event_submissions(submitter_email) values ('$email');" \
      >"$tmp/$n.log" 2>&1; then
      printf 'success\n' >"$tmp/$n.result"
    elif grep -Fq "Too many submissions from this email" "$tmp/$n.log"; then
      printf 'limited\n' >"$tmp/$n.result"
    else
      cat "$tmp/$n.log" >&2
      printf 'unexpected\n' >"$tmp/$n.result"
    fi
  ) &
done

wait || true
successes="$(awk '$0 == "success" { count++ } END { print count+0 }' "$tmp"/*.result)"
limited="$(awk '$0 == "limited" { count++ } END { print count+0 }' "$tmp"/*.result)"
unexpected="$(awk '$0 == "unexpected" { count++ } END { print count+0 }' "$tmp"/*.result)"

if [[ "$successes" != "3" || "$limited" != "1" || "$unexpected" != "0" ]]; then
  echo "FAIL: expected 3 successful inserts and 1 rate-limited insert; got success=$successes limited=$limited unexpected=$unexpected"
  for log in "$tmp"/*.log; do echo "--- $log"; cat "$log"; done
  exit 1
fi

echo "PASS: four concurrent inserts produced exactly 3 successes and 1 rate-limit rejection."
