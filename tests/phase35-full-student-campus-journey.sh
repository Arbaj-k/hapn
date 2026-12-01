#!/usr/bin/env bash
set -euo pipefail
: "${API_URL:?API_URL required}"
: "${ANON_KEY:?ANON_KEY required}"
: "${DB_URL:?DB_URL required}"
FUNCTION_URL="${FUNCTION_URL:-$API_URL/functions/v1/college-verification}"
MAILPIT_API="${MAILPIT_API:-http://127.0.0.1:54324/api/v1}"
ORIGIN="https://hapn.info"
COLLEGE_A="aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
email="phase35-$(date +%s)-$RANDOM@personalmail.test"
password="Hapn-Phase35-$(openssl rand -hex 12)-Aa9!"
fail(){ echo "FAIL: $*" >&2; exit 1; }

# 1. Create a real GoTrue user. Email confirmation must not issue a session yet.
signup="$(curl -sS -w '\n%{http_code}' -X POST "$API_URL/auth/v1/signup" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' \
  -d "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"Phase 35 End-to-End Student"}}')")"
code="$(tail -n1 <<<"$signup")"; body="$(sed '$d' <<<"$signup")"
[[ "$code" == "200" || "$code" == "201" ]] || fail "GoTrue signup failed HTTP $code: $body"
uid="$(jq -r '.user.id // .id // empty' <<<"$body")"
[[ -n "$uid" ]] || fail "signup response omitted user id"
[[ "$(jq -r '.session // empty' <<<"$body")" == "" ]] || fail "unconfirmed signup unexpectedly issued a session"

# 2. Fetch the actual confirmation email from local Mailpit and redeem its link.
message_id=""
for attempt in $(seq 1 40); do
  listing="$(curl -fsS "$MAILPIT_API/messages?limit=50" || true)"
  message_id="$(jq -r --arg email "$email" '.messages[]? | select([.To[]?.Address] | any(. == $email)) | .ID' <<<"$listing" | head -n1)"
  [[ -n "$message_id" ]] && break
  sleep 1
done
[[ -n "$message_id" ]] || fail "GoTrue confirmation email not captured"
message="$(curl -fsS "$MAILPIT_API/message/$message_id")"
confirmation_url="$(python3 - "$message" <<'PY'
import html,json,re,sys,urllib.parse
m=json.loads(sys.argv[1])
for part in (m.get("Text",""),m.get("HTML","")):
 for candidate in re.findall(r"""https?://[^\s<>"']+""",html.unescape(part)):
  candidate=candidate.rstrip(").,;")
  q=urllib.parse.parse_qs(urllib.parse.urlparse(candidate).query)
  if q.get("type")==["signup"] and ("token" in q or "token_hash" in q):
   print(candidate); raise SystemExit(0)
PY
)"
[[ -n "$confirmation_url" ]] || fail "confirmation URL missing from email"
confirm_status="$(curl -sS -D /tmp/phase35-confirm-headers -o /tmp/phase35-confirm-body -w '%{http_code}' "$confirmation_url")"
[[ "$confirm_status" == "302" || "$confirm_status" == "303" ]] || fail "confirmation link returned HTTP $confirm_status"
location="$(awk 'BEGIN{IGNORECASE=1} /^Location:/ {sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit}' /tmp/phase35-confirm-headers)"
access="$(python3 -c 'import sys,urllib.parse; print(urllib.parse.parse_qs(urllib.parse.urlparse(sys.argv[1]).fragment).get("access_token",[""])[0])' "$location")"
[[ -n "$access" ]] || fail "email confirmation did not produce an authenticated access token"

# 3. Confirm the Auth-created student profile through PostgREST; Auth confirmation
# must not grant college verification. Student selects College A under RLS.
profile="$(curl -fsS "$API_URL/rest/v1/profiles?select=user_id,role,college_id,college_email_verified&user_id=eq.$uid" \
 -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access")"
[[ "$(jq -r '.[0].role // empty' <<<"$profile")" == "student" ]] || fail "student profile not provisioned after email confirmation: $profile"
[[ "$(jq -r '.[0].college_email_verified' <<<"$profile")" == "false" ]] || fail "Auth email confirmation incorrectly granted college verification"
select_college="$(curl -sS -w '\n%{http_code}' -X PATCH "$API_URL/rest/v1/profiles?user_id=eq.$uid" \
 -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access" -H 'Content-Type: application/json' -H 'Prefer: return=minimal' \
 -d "$(jq -nc --arg c "$COLLEGE_A" '{college_id:$c}')")"
[[ "$(tail -n1 <<<"$select_college")" == "204" || "$(tail -n1 <<<"$select_college")" == "200" ]] || fail "student could not select college under RLS: $(sed '$d' <<<"$select_college")"

# 4. Request college-domain verification through the real local Edge Function.
preflight="$(curl -sS -o /dev/null -w '%{http_code}' -X OPTIONS "$FUNCTION_URL" -H "Origin: $ORIGIN")"
[[ "$preflight" == "204" ]] || fail "Edge Function CORS preflight returned $preflight"
request="$(curl -sS -w '\n%{http_code}' -X POST "$FUNCTION_URL" \
 -H "Origin: $ORIGIN" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access" -H 'Content-Type: application/json' \
 -d "$(jq -nc --arg c "$COLLEGE_A" --arg e "phase35-$RANDOM@college-a.edu" '{action:"request",college_id:$c,college_email:$e,return_to:"/connect/board/"}')")"
[[ "$(tail -n1 <<<"$request")" == "200" ]] || fail "college verification request failed: $(sed '$d' <<<"$request")"
mail="$(curl -fsS http://127.0.0.1:54329/last)"
raw_token="$(python3 - "$mail" <<'PY'
import json,re,sys
m=json.loads(sys.argv[1]); text=(m.get("text") or "")+"\n"+(m.get("html") or "")
x=re.search(r"/verify-college-email/\?token=([0-9a-f]{64})",text)
if not x: raise SystemExit("Resend mock did not capture one-time confirmation link")
print(x.group(1))
PY
)"
confirmed="$(curl -sS -w '\n%{http_code}' -X POST "$FUNCTION_URL" \
 -H "Origin: $ORIGIN" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access" -H 'Content-Type: application/json' \
 -d "$(jq -nc --arg t "$raw_token" '{action:"confirm",token:$t}')")"
[[ "$(tail -n1 <<<"$confirmed")" == "200" ]] || fail "college email verification failed: $(sed '$d' <<<"$confirmed")"

# 5. Verify separate college-verification flags and Campus Board membership.
profile="$(curl -fsS "$API_URL/rest/v1/profiles?select=role,college_id,college_email_verified,verified_campus_badge,verification_method&user_id=eq.$uid" \
 -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access")"
[[ "$(jq -r '.[0].college_email_verified' <<<"$profile")" == "true" ]] || fail "college_email_verified flag missing"
[[ "$(jq -r '.[0].verified_campus_badge' <<<"$profile")" == "true" ]] || fail "verified campus badge missing"
[[ "$(jq -r '.[0].verification_method' <<<"$profile")" == "email_domain" ]] || fail "verification method mismatch"
[[ "$(jq -r '.[0].college_id' <<<"$profile")" == "$COLLEGE_A" ]] || fail "selected college changed unexpectedly"
member="$(curl -fsS "$API_URL/rest/v1/campus_members?select=user_id,college_id&user_id=eq.$uid" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access")"
[[ "$(jq -r '.[0].user_id // empty' <<<"$member")" == "$uid" ]] || fail "Campus Board membership was not provisioned"
[[ "$(jq -r '.[0].college_id // empty' <<<"$member")" == "$COLLEGE_A" ]] || fail "Campus Board membership college mismatch"

# 6. A consumed college verification token must not be reusable.
replay="$(curl -sS -w '\n%{http_code}' -X POST "$FUNCTION_URL" \
 -H "Origin: $ORIGIN" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access" -H 'Content-Type: application/json' \
 -d "$(jq -nc --arg t "$raw_token" '{action:"confirm",token:$t}')")"
[[ "$(tail -n1 <<<"$replay")" == "400" ]] || fail "college verification token replay was not rejected"

echo "Phase 35 PASS: GoTrue signup -> confirmation email -> authenticated session -> student profile -> RLS college selection -> real local college-verification Edge Function -> verified campus badge -> Campus Board membership -> one-time token replay rejection. User: $uid"
