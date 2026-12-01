#!/usr/bin/env bash
set -euo pipefail
: "${API_URL:?API_URL required}"
: "${ANON_KEY:?ANON_KEY required}"
MAILPIT_API="${MAILPIT_API:-http://127.0.0.1:54324/api/v1}"
email="phase32-$(date +%s)-$RANDOM@personalmail.test"
mailbox="${email%@*}"
password="Hapn-Phase32-$(openssl rand -hex 12)-Aa9!"
signup="$(curl -sS -w '\n%{http_code}' -X POST "$API_URL/auth/v1/signup" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"Phase 32 Confirmed Student"}}')")"
code="$(tail -n1 <<<"$signup")"; body="$(sed '$d' <<<"$signup")"
[[ "$code" == "200" || "$code" == "201" ]] || { echo "Signup failed: HTTP $code $body" >&2; exit 1; }
uid="$(jq -r '.user.id // .id // empty' <<<"$body")"
[[ -n "$uid" ]] || { echo "Signup response omitted user id: $body" >&2; exit 1; }
[[ "$(jq -r '.session // empty' <<<"$body")" == "" ]] || { echo "Confirmation-enabled signup unexpectedly returned an authenticated session." >&2; exit 1; }

message_id=""
for attempt in $(seq 1 30); do
  listing="$(curl -fsS "$MAILPIT_API/messages?limit=50" || true)"
  message_id="$(jq -r --arg email "$email" '.messages[]? | select([.To[]?.Address] | any(. == $email)) | .ID' <<<"$listing" | head -n1)"
  [[ -n "$message_id" ]] && break
  sleep 1
done
[[ -n "$message_id" ]] || { echo "Confirmation email was not captured by local Mailpit." >&2; exit 1; }
message="$(curl -fsS "$MAILPIT_API/message/$message_id")"
echo "Mailpit message top-level keys: $(jq -r 'keys|join(",")' <<<"$message")"
echo "Mailpit Text type: $(jq -r '.Text|type' <<<"$message"), HTML type: $(jq -r '.HTML|type' <<<"$message")"
echo "Mailpit subject: $(jq -r '.Subject' <<<"$message")"
echo "Mailpit text (long credential-like strings redacted):"
jq -r '.Text // ""' <<<"$message" | sed -E 's/[A-Za-z0-9_-]{24,}/[REDACTED]/g' | head -c 2500
links="$(python3 - "$message" <<'PY'
import html, json, re, sys, urllib.parse
message=json.loads(sys.argv[1])
parts=[]
for key in ("Text","HTML","text","html","Body","body"):
    value=message.get(key)
    if isinstance(value,str): parts.append(value)
    elif isinstance(value,dict): parts.extend(str(v) for v in value.values() if isinstance(v,str))
if not parts:
    parts=[json.dumps(message)]
for part in parts:
    decoded=html.unescape(part).replace("\\u003d","=").replace("\\u0026","&")
    for candidate in re.findall(r'https?://[^\\s<>"\\']+', decoded):
        candidate=candidate.rstrip(").,;")
        parsed=urllib.parse.urlparse(candidate)
        query=urllib.parse.parse_qs(parsed.query)
        if "token_hash" in query or "token" in query:
            print(candidate)
            raise SystemExit(0)
PY
)"
[[ -n "$links" ]] || { echo "Captured confirmation email did not contain a URL with token or token_hash query parameter." >&2; exit 1; }
token_hash="$(python3 -c 'import sys,urllib.parse; q=urllib.parse.parse_qs(urllib.parse.urlparse(sys.argv[1]).query); print(q.get("token_hash",[""])[0])' "$links")"
otp="$(python3 -c 'import sys,urllib.parse; q=urllib.parse.parse_qs(urllib.parse.urlparse(sys.argv[1]).query); print(q.get("token",[""])[0])' "$links")"
type="$(python3 -c 'import sys,urllib.parse; q=urllib.parse.parse_qs(urllib.parse.urlparse(sys.argv[1]).query); print(q.get("type",["signup"])[0])' "$links")"
[[ -n "$token_hash" || -n "$otp" ]] || { echo "Confirmation URL has no supported token parameter." >&2; exit 1; }
[[ "$type" == "signup" ]] || { echo "Unexpected confirmation link type: $type" >&2; exit 1; }

if [[ -n "$token_hash" ]]; then
  verify_body="$(jq -nc --arg t "$token_hash" --arg type "$type" '{token_hash:$t,type:$type}')"
else
  verify_body="$(jq -nc --arg e "$email" --arg t "$otp" --arg type "$type" '{email:$e,token:$t,type:$type}')"
fi
verified="$(curl -sS -w '\\n%{http_code}' -X POST "$API_URL/auth/v1/verify" \\
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" -d "$verify_body")"
vcode="$(tail -n1 <<<"$verified")"; vbody="$(sed '$d' <<<"$verified")"
[[ "$vcode" == "200" ]] || { echo "Email confirmation failed: HTTP $vcode $vbody" >&2; exit 1; }
access="$(jq -r '.access_token // empty' <<<"$vbody")"
[[ -n "$access" ]] || { echo "Confirmation did not return an authenticated session." >&2; exit 1; }
profile="$(curl -sS -w '\n%{http_code}' "$API_URL/rest/v1/profiles?select=user_id,role,college_email_verified&user_id=eq.$uid" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $access")"
pcode="$(tail -n1 <<<"$profile")"; pbody="$(sed '$d' <<<"$profile")"
[[ "$pcode" == "200" && "$(jq -r '.[0].role // empty' <<<"$pbody")" == "student" ]] || { echo "Confirmed student profile not visible through PostgREST: HTTP $pcode $pbody" >&2; exit 1; }
[[ "$(jq -r '.[0].college_email_verified' <<<"$pbody")" == "false" ]] || { echo "Auth email confirmation incorrectly implied college verification." >&2; exit 1; }

# A confirmation token is one-time: replay must fail.
replay="$(curl -sS -o /tmp/phase32-replay.json -w '%{http_code}' -X POST "$API_URL/auth/v1/verify" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "$verify_body")"
[[ "$replay" != "200" ]] || { echo "Confirmation token replay unexpectedly succeeded." >&2; exit 1; }

echo "Phase 32 email-confirmation lifecycle passed: GoTrue signup without session, email captured by local Inbucket, token_hash extracted and confirmed, authenticated session issued, student profile provisioned and readable through PostgREST, college verification remains separate, and confirmation token replay rejected. Test user: $uid"
