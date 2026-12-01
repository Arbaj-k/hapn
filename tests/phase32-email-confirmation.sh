#!/usr/bin/env bash
set -euo pipefail
: "${API_URL:?API_URL required}"
: "${ANON_KEY:?ANON_KEY required}"
MAILPIT_API="${MAILPIT_API:-http://127.0.0.1:54324/api/v1}"
email="phase32-$(date +%s)-$RANDOM@personalmail.test"
password="Hapn-Phase32-$(openssl rand -hex 12)-Aa9!"

signup="$(curl -sS -w '\n%{http_code}' -X POST "$API_URL/auth/v1/signup" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"Phase 32 Confirmed Student"}}')")"
code="$(tail -n1 <<<"$signup")"
body="$(sed '$d' <<<"$signup")"
[[ "$code" == "200" || "$code" == "201" ]] || { echo "Signup failed: HTTP $code $body" >&2; exit 1; }
uid="$(jq -r '.user.id // .id // empty' <<<"$body")"
[[ -n "$uid" ]] || { echo "GoTrue signup response omitted user id." >&2; exit 1; }
[[ "$(jq -r '.session // empty' <<<"$body")" == "" ]] || { echo "Unconfirmed signup unexpectedly returned a session." >&2; exit 1; }

message_id=""
for attempt in $(seq 1 30); do
  listing="$(curl -fsS "$MAILPIT_API/messages?limit=50" || true)"
  message_id="$(jq -r --arg email "$email" '.messages[]? | select([.To[]?.Address] | any(. == $email)) | .ID' <<<"$listing" | head -n1)"
  [[ -n "$message_id" ]] && break
  sleep 1
done
[[ -n "$message_id" ]] || { echo "GoTrue confirmation email was not captured by local Mailpit." >&2; exit 1; }
message="$(curl -fsS "$MAILPIT_API/message/$message_id")"
confirmation_url="$(python3 - "$message" <<'PY'
import html, json, re, sys, urllib.parse
m=json.loads(sys.argv[1])
for part in (m.get("Text",""),m.get("HTML","")):
    for candidate in re.findall(r"""https?://[^\s<>"']+""", html.unescape(part)):
        candidate=candidate.rstrip(").,;")
        q=urllib.parse.parse_qs(urllib.parse.urlparse(candidate).query)
        if q.get("type")==["signup"] and ("token" in q or "token_hash" in q):
            print(candidate)
            raise SystemExit(0)
PY
)"
[[ -n "$confirmation_url" ]] || { echo "Captured GoTrue email did not contain its signup confirmation URL." >&2; exit 1; }

# Simulate the user clicking the exact link from the captured email.
status="$(curl -sS -D /tmp/phase32-confirm-headers -o /tmp/phase32-confirm-body -w '%{http_code}' "$confirmation_url")"
[[ "$status" == "302" || "$status" == "303" ]] || {
  echo "GoTrue confirmation link returned HTTP $status: $(head -c 300 /tmp/phase32-confirm-body)" >&2
  exit 1
}
location="$(awk 'BEGIN{IGNORECASE=1} /^Location:/ {sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit}' /tmp/phase32-confirm-headers)"
[[ -n "$location" ]] || { echo "GoTrue confirmation did not redirect after verification." >&2; exit 1; }
access="$(python3 -c 'import sys,urllib.parse; u=urllib.parse.urlparse(sys.argv[1]); print(urllib.parse.parse_qs(u.fragment).get("access_token",[""])[0])' "$location")"
[[ -n "$access" ]] || { echo "Confirmation redirect did not issue an access token." >&2; exit 1; }

profile="$(curl -sS -w '\n%{http_code}' "$API_URL/rest/v1/profiles?select=user_id,role,college_email_verified&user_id=eq.$uid" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access")"
pcode="$(tail -n1 <<<"$profile")"
pbody="$(sed '$d' <<<"$profile")"
[[ "$pcode" == "200" && "$(jq -r '.[0].role // empty' <<<"$pbody")" == "student" ]] || {
  echo "Confirmed student profile was not visible through PostgREST: HTTP $pcode $pbody" >&2; exit 1;
}
[[ "$(jq -r '.[0].college_email_verified' <<<"$pbody")" == "false" ]] || {
  echo "Auth email confirmation incorrectly granted college verification." >&2; exit 1;
}

# The same confirmation link must not grant a second session.
replay_status="$(curl -sS -D /tmp/phase32-replay-headers -o /tmp/phase32-replay-body -w '%{http_code}' "$confirmation_url")"
replay_location="$(awk 'BEGIN{IGNORECASE=1} /^Location:/ {sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit}' /tmp/phase32-replay-headers)"
if [[ "$replay_status" == "302" || "$replay_status" == "303" ]]; then
  [[ "$replay_location" == *"error"* || "$replay_location" == *"otp_expired"* || "$replay_location" == *"access_denied"* ]] || {
    echo "Confirmation URL replay redirected without an explicit rejection." >&2; exit 1;
  }
else
  [[ "$replay_status" -ge 400 ]] || { echo "Confirmation URL replay was not rejected." >&2; exit 1; }
fi

echo "Phase 32 passed: real GoTrue signup, confirmation email captured by Mailpit, exact email link consumed, authenticated session issued, student profile readable through PostgREST, college verification remains separate, and confirmation link replay rejected. Test user: $uid"
