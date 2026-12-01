#!/usr/bin/env bash
set -euo pipefail
: "${API_URL:?API_URL is required}"
: "${ANON_KEY:?ANON_KEY is required}"
: "${SERVICE_ROLE_KEY:?SERVICE_ROLE_KEY is required}"
: "${DB_URL:?DB_URL is required}"
email="phase31-$(date +%s)-$RANDOM@personalmail.test"
password="Hapn-Phase31-$(openssl rand -hex 12)-Aa9!"
request() {
  local method="$1" path="$2" token="${3:-}" body="${4:-}"
  local args=(-sS -X "$method" "$API_URL/$path" -H "apikey: $ANON_KEY" -H "Content-Type: application/json" -w '\n%{http_code}')
  [[ -z "$token" ]] || args+=(-H "Authorization: Bearer $token")
  [[ -z "$body" ]] || args+=(-d "$body")
  curl "${args[@]}"
}
signup="$(request POST auth/v1/signup "" "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"Phase 31 Student"}}')")"
code="$(tail -n1 <<<"$signup")"; json="$(sed '$d' <<<"$signup")"
[[ "$code" == "200" || "$code" == "201" ]] || { echo "GoTrue signup failed: HTTP $code $json" >&2; exit 1; }
uid="$(jq -r '.user.id // empty' <<<"$json")"; token="$(jq -r '.access_token // empty' <<<"$json")"
[[ -n "$uid" && -n "$token" ]] || { echo "Signup did not return user/session; ensure local email confirmations are disabled." >&2; exit 1; }

profile="$(request GET "rest/v1/profiles?select=user_id,role,is_active,college_email_verified&user_id=eq.$uid" "$token")"
pcode="$(tail -n1 <<<"$profile")"; pjson="$(sed '$d' <<<"$profile")"
[[ "$pcode" == "200" ]] || { echo "PostgREST profile read failed: HTTP $pcode $pjson" >&2; exit 1; }
[[ "$(jq -r '.[0].role // empty' <<<"$pjson")" == "student" ]] || { echo "Auth trigger did not provision a student profile: $pjson" >&2; exit 1; }
[[ "$(jq -r '.[0].college_email_verified' <<<"$pjson")" == "false" ]] || { echo "Personal-email signup was incorrectly campus-verified." >&2; exit 1; }

# A student may set their selected college, but cannot self-assert verification.
patch="$(curl -sS -o /tmp/phase31-patch.json -w '%{http_code}' -X PATCH "$API_URL/rest/v1/profiles?user_id=eq.$uid" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $token" -H "Content-Type: application/json" -H "Prefer: return=minimal" -d '{"college_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}')"
[[ "$patch" == "204" ]] || { echo "Student college selection failed through PostgREST: HTTP $patch $(cat /tmp/phase31-patch.json)" >&2; exit 1; }
protected="$(curl -sS -o /tmp/phase31-protected.json -w '%{http_code}' -X PATCH "$API_URL/rest/v1/profiles?user_id=eq.$uid" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $token" -H "Content-Type: application/json" -H "Prefer: return=minimal" -d '{"college_email_verified":true,"verified_campus_badge":true}')"
[[ "$protected" != "204" ]] || { echo "Student self-verification unexpectedly succeeded." >&2; exit 1; }

raw_token="$(openssl rand -hex 32)"
token_hash="$(printf %s "$raw_token" | sha256sum | cut -d' ' -f1)"
psql "$DB_URL" -v ON_ERROR_STOP=1 <<SQL
select public.issue_college_verification_token(
 '$token_hash','$uid','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 'student@college-a.edu','/profile/',now()+interval '30 minutes'
);
select public.complete_college_email_verification('$token_hash','$uid');
do \$\$
begin
 if not exists(select 1 from public.profiles where user_id='$uid' and college_email_verified and verified_campus_badge and verification_method='email_domain') then
   raise exception 'Phase 4 completion did not verify the profile';
 end if;
 if not exists(select 1 from public.campus_members where user_id='$uid' and college_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then
   raise exception 'Phase 4 completion did not create Campus Board membership';
 end if;
end
\$\$;
SQL
final="$(request GET "rest/v1/profiles?select=role,college_email_verified,verified_campus_badge&user_id=eq.$uid" "$token")"
fcode="$(tail -n1 <<<"$final")"; fjson="$(sed '$d' <<<"$final")"
[[ "$fcode" == "200" && "$(jq -r '.[0].college_email_verified' <<<"$fjson")" == "true" ]] || { echo "Post-verification profile read failed: HTTP $fcode $fjson" >&2; exit 1; }
echo "Phase 31 Supabase Auth + PostgREST + Phase 4 integration passed: GoTrue signup, Auth-trigger profile provisioning, student RLS read/update, protected-field rejection, token issue/consume, college verification, and Campus Board membership. Test user: $uid"
