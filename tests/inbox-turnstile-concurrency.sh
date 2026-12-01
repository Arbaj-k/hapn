#!/usr/bin/env bash
set -euo pipefail

# Requires the disposable database populated by inbox-turnstile-postgres-runtime.sql.
# Each psql process is a distinct concurrent transaction/session.
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

run_burst() {
  local label="$1"
  local user_id="$2"
  local email_prefix="$3"
  local limit="$4"
  local total="$5"
  local i
  for i in $(seq 1 "$total"); do
    (
      if [[ "$user_id" == "null" ]]; then
        psql -X -v ON_ERROR_STOP=1 -Atqc "set role service_role; select public.submit_hapn_inbox(null,null,'Race','Test','${email_prefix}',null,'Concurrent request','message',null,null);" \
          >"$tmpdir/$label-$i.out" 2>"$tmpdir/$label-$i.err"
      else
        psql -X -v ON_ERROR_STOP=1 -Atqc "set role service_role; select public.submit_hapn_inbox('${user_id}',null,'Race','Test','${email_prefix}-${i}@example.com',null,'Concurrent request','message',null,null);" \
          >"$tmpdir/$label-$i.out" 2>"$tmpdir/$label-$i.err"
      fi
    ) &
  done
  wait
  local accepted
  accepted="$(find "$tmpdir" -name "$label-*.out" -type f -size +0c | wc -l | tr -d ' ')"
  if [[ "$accepted" -ne "$limit" ]]; then
    echo "$label: expected $limit accepted requests, observed $accepted" >&2
    cat "$tmpdir"/"$label"-*.err >&2 || true
    exit 1
  fi
  echo "$label: exactly $accepted of $total concurrent requests accepted"
}

# Same normalized email: the database policy allows at most three in one hour.
run_burst email null "parallel-limit@example.com" 3 12

# Distinct emails for one account: the account-level lock allows at most five.
# Reset the sequential fixture's five earlier requests so this burst starts at zero.
psql -X -v ON_ERROR_STOP=1 -c "delete from public.hapn_inbox where user_id = '11111111-1111-4111-8111-111111111111';"
run_burst account "11111111-1111-4111-8111-111111111111" "parallel-user" 5 12

echo "Inbox concurrent rate-limit checks passed."
