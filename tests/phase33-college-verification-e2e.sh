#!/usr/bin/env bash
set -euo pipefail
: "${API_URL:?API_URL required}"
: "${ANON_KEY:?ANON_KEY required}"
: "${SERVICE_ROLE_KEY:?SERVICE_ROLE_KEY required}"
: "${DB_URL:?DB_URL required}"
FUNCTION_URL="${FUNCTION_URL:-$API_URL/functions/v1/college-verification}"
ORIGIN="https://hapn.info"
COLLEGE_A="aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
COLLEGE_B="bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
PASSWORD="Hapn-Phase33-$(openssl rand -hex 12)-Aa9!"

fail() { echo "FAIL: $*" >&2; exit 1; }
request_json() {
  local token="$1" payload="$2"
  curl -sS -w '\n%{http_code}' -X POST "$FUNCTION_URL" \
    -H "Origin: $ORIGIN" -H "apikey: $ANON_KEY" \
    -H "Authorization: Bearer $token" -H "Content-Type: application/json" \
    -d "$payload"
}
create_student() {
  local email="$1" response body code uid access
  response="$(curl -sS -w '\n%{http_code}' -X POST "$API_URL/auth/v1/signup" \
    -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
    -d "$(jq -nc --arg e "$email" --arg p "$PASSWORD" '{email:$e,password:$p,data:{full_name:"Phase 33 E2E Student"}}')")"
  code="$(tail -n1 <<<"$response")"; body="$(sed '$d' <<<"$response")"
  [[ "$code" == "200" || "$code" == "201" ]] || fail "student signup failed: HTTP $code $body"
  uid="$(jq -r '.user.id // .id // empty' <<<"$body")"
  access="$(jq -r '.access_token // .session.access_token // empty' <<<"$body")"
  [[ -n "$uid" && -n "$access" ]] || fail "signup omitted user/session"
  curl -fsS -X PATCH "$API_URL/rest/v1/profiles?user_id=eq.$uid" \
    -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access" \
    -H "Content-Type: application/json" -H "Prefer: return=minimal" \
    -d "$(jq -nc --arg c "$COLLEGE_A" '{college_id:$c}')" >/dev/null
  printf '%s\n%s\n' "$uid" "$access"
}
college_request() {
  local token="$1" email="$2"
  request_json "$token" "$(jq -nc --arg c "$COLLEGE_A" --arg e "$email" '{action:"request",college_id:$c,college_email:$e,return_to:"/connect/board/"}')"
}
extract_raw_token() {
  local mail="$1"
  python3 - "$mail" <<'PY'
import json,re,sys
message=json.loads(sys.argv[1])
text=(message.get("text") or "")+"\n"+(message.get("html") or "")
match=re.search(r"/verify-college-email/\?token=([0-9a-f]{64})",text)
if not match: raise SystemExit("mock email did not contain a valid college verification token")
print(match.group(1))
PY
}
status_of() { tail -n1 <<<"$1"; }
body_of() { sed '$d' <<<"$1"; }

# CORS and authentication boundary checks.
preflight="$(curl -sS -o /dev/null -w '%{http_code}' -X OPTIONS "$FUNCTION_URL" -H "Origin: $ORIGIN")"
[[ "$preflight" == "204" ]] || fail "allowed CORS preflight returned $preflight"
bad_origin="$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$FUNCTION_URL" -H 'Origin: https://evil.example' -H 'Content-Type: application/json' -d '{}')"
[[ "$bad_origin" == "403" ]] || fail "untrusted origin returned $bad_origin"
unauth="$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$FUNCTION_URL" -H "Origin: $ORIGIN" -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' -d '{"action":"request"}')"
[[ "$unauth" == "401" ]] || fail "unauthenticated request returned $unauth"

# Happy path: personal Hapn email signup, approved college-domain email request,
# mocked Resend delivery, one-time confirmation, and Campus Board activation.
mapfile -t student < <(create_student "phase33-happy-$(date +%s)-$RANDOM@personalmail.test")
uid="${student[0]}"; access="${student[1]}"
sent="$(college_request "$access" "student-$RANDOM@college-a.edu")"
[[ "$(status_of "$sent")" == "200" ]] || fail "verification request failed: $(body_of "$sent")"
mail="$(curl -fsS http://127.0.0.1:54329/last)"
raw_token="$(extract_raw_token "$mail")"
confirmed="$(request_json "$access" "$(jq -nc --arg t "$raw_token" '{action:"confirm",token:$t}')")"
[[ "$(status_of "$confirmed")" == "200" ]] || fail "confirmation failed: $(body_of "$confirmed")"
replay="$(request_json "$access" "$(jq -nc --arg t "$raw_token" '{action:"confirm",token:$t}')")"
[[ "$(status_of "$replay")" == "400" ]] || fail "confirmation token replay was not rejected"
profile="$(curl -fsS "$API_URL/rest/v1/profiles?select=college_email_verified,verified_campus_badge,verification_method&user_id=eq.$uid" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access")"
[[ "$(jq -r '.[0].college_email_verified' <<<"$profile")" == "true" ]] || fail "college verification flag was not set"
[[ "$(jq -r '.[0].verified_campus_badge' <<<"$profile")" == "true" ]] || fail "verified campus badge was not set"
[[ "$(jq -r '.[0].verification_method' <<<"$profile")" == "email_domain" ]] || fail "verification method mismatch"
member="$(curl -fsS "$API_URL/rest/v1/campus_members?select=user_id,college_id&user_id=eq.$uid" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access")"
[[ "$(jq -r '.[0].user_id // empty' <<<"$member")" == "$uid" ]] || fail "Campus Board membership was not created"
[[ "$(jq -r '.[0].college_id // empty' <<<"$member")" == "$COLLEGE_A" ]] || fail "Campus Board membership college mismatch"

# Unapproved domain and college mismatch are rejected before email delivery.
mapfile -t negative < <(create_student "phase33-negative-$(date +%s)-$RANDOM@personalmail.test")
negative_uid="${negative[0]}"; negative_access="${negative[1]}"
unapproved="$(college_request "$negative_access" "student@not-approved.example")"
[[ "$(status_of "$unapproved")" == "422" ]] || fail "unapproved domain did not return 422"
mismatch="$(request_json "$negative_access" "$(jq -nc --arg e "student@college-b.edu" --arg c "$COLLEGE_B" '{action:"request",college_id:$c,college_email:$e}')")"
[[ "$(status_of "$mismatch")" == "409" ]] || fail "college mismatch did not return 409"

# Atomic three-per-hour rate limit.
mapfile -t limited < <(create_student "phase33-limit-$(date +%s)-$RANDOM@personalmail.test")
limit_uid="${limited[0]}"; limit_access="${limited[1]}"
for n in 1 2 3; do
  result="$(college_request "$limit_access" "limit-$n@college-a.edu")"
  [[ "$(status_of "$result")" == "200" ]] || fail "rate-limit slot $n unexpectedly failed: $(body_of "$result")"
done
fourth="$(college_request "$limit_access" "limit-4@college-a.edu")"
[[ "$(status_of "$fourth")" == "429" ]] || fail "fourth request was not rate-limited"

# Expiry is forced in the disposable database, then confirmed through the Edge Function.
mapfile -t expired < <(create_student "phase33-expired-$(date +%s)-$RANDOM@personalmail.test")
expired_uid="${expired[0]}"; expired_access="${expired[1]}"
result="$(college_request "$expired_access" "expired@college-a.edu")"
[[ "$(status_of "$result")" == "200" ]] || fail "expiry test token issuance failed"
expired_mail="$(curl -fsS http://127.0.0.1:54329/last)"
expired_raw="$(extract_raw_token "$expired_mail")"
expired_hash="$(printf '%s' "$expired_raw" | sha256sum | awk '{print $1}')"
psql "$DB_URL" -v ON_ERROR_STOP=1 -c "update public.college_verification_tokens set expires_at=now()-interval '1 second' where user_id='$expired_uid' and token_hash='$expired_hash'" >/dev/null
expired_result="$(request_json "$expired_access" "$(jq -nc --arg t "$expired_raw" '{action:"confirm",token:$t}')")"
[[ "$(status_of "$expired_result")" == "400" ]] || fail "expired verification token was not rejected"

echo "Phase 33 Edge Function E2E passed: CORS/origin and auth guards, college-domain validation, atomic hourly limit, Resend mock delivery, valid/expired/replayed token behavior, student verification flags, and Campus Board membership."
