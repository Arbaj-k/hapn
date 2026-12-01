#!/usr/bin/env bash
set -euo pipefail

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

run_parallel_batch() {
  local mode="$1"
  local count="$2"
  local i
  for i in $(seq 1 "$count"); do
    if [[ "$mode" == "email" ]]; then
      query="DO \\$\$ BEGIN PERFORM public.submit_hapn_inbox(null,null,'Concurrent','Email','parallel-email@example.test',null,'Parallel email rate test','message',null,null); RAISE NOTICE 'ACCEPTED'; EXCEPTION WHEN OTHERS THEN IF SQLERRM = 'Too many messages from this email. Please try again later.' THEN RAISE NOTICE 'THROTTLED'; ELSE RAISE; END IF; END \\$\$;"
    else
      query="DO \\$\$ BEGIN PERFORM public.submit_hapn_inbox('30000000-0000-0000-0000-000000000001',null,'Concurrent','Account','parallel-account-$i@example.test',null,'Parallel account rate test','message',null,null); RAISE NOTICE 'ACCEPTED'; EXCEPTION WHEN OTHERS THEN IF SQLERRM = 'Too many messages from this account. Please try again later.' THEN RAISE NOTICE 'THROTTLED'; ELSE RAISE; END IF; END \\$\$;"
    fi
    psql -X -v ON_ERROR_STOP=1 -q -c "SET ROLE service_role; $query" >"$tmp_dir/$mode-$i.log" 2>&1 &
  done
  wait

  local accepted throttled
  accepted="$(grep -h -c 'NOTICE:  ACCEPTED' "$tmp_dir"/"$mode"-*.log | awk '{s+=$1} END {print s+0}')"
  throttled="$(grep -h -c 'NOTICE:  THROTTLED' "$tmp_dir"/"$mode"-*.log | awk '{s+=$1} END {print s+0}')"
  if [[ "$mode" == "email" ]]; then
    [[ "$accepted" -eq 3 && "$throttled" -eq 5 ]] || {
      echo "Email concurrency expected 3 accepted/5 throttled; got $accepted/$throttled"
      cat "$tmp_dir"/"$mode"-*.log
      return 1
    }
  else
    [[ "$accepted" -eq 5 && "$throttled" -eq 3 ]] || {
      echo "Account concurrency expected 5 accepted/3 throttled; got $accepted/$throttled"
      cat "$tmp_dir"/"$mode"-*.log
      return 1
    }
  fi
  echo "$mode concurrency: $accepted accepted, $throttled throttled"
}

psql -X -v ON_ERROR_STOP=1 -q -c "INSERT INTO auth.users(id) VALUES ('30000000-0000-0000-0000-000000000001');"
run_parallel_batch email 8
run_parallel_batch account 8
