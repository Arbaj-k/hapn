#!/usr/bin/env bash
# Phase 30 is intentionally isolated from the hosted Hapn Supabase project.
set -euo pipefail

: "${API_URL:?API_URL is required}"
: "${ANON_KEY:?ANON_KEY is required}"

email="phase30-$(date +%s)-$RANDOM@hapn.test"
password="Hapn-Phase30-$(openssl rand -hex 12)-Aa9!"

request() {
  local method="$1" path="$2" token="${3:-}" body="${4:-}"
  local args=(-sS -X "$method" "$API_URL/auth/v1/$path" -H "apikey: $ANON_KEY" -H "Content-Type: application/json" -w '\n%{http_code}')
  if [[ -n "$token" ]]; then args+=(-H "Authorization: Bearer $token"); fi
  if [[ -n "$body" ]]; then args+=(-d "$body"); fi
  curl "${args[@]}"
}

signup="$(request POST signup "" "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"Phase 30 Integration Student"}}')")"
signup_code="$(tail -n1 <<<"$signup")"
signup_json="$(sed '$d' <<<"$signup")"
[[ "$signup_code" == "200" || "$signup_code" == "201" ]] || { echo "Signup failed HTTP $signup_code: $signup_json" >&2; exit 1; }
user_id="$(jq -r '.user.id // empty' <<<"$signup_json")"
access_token="$(jq -r '.access_token // empty' <<<"$signup_json")"
refresh_token="$(jq -r '.refresh_token // empty' <<<"$signup_json")"
[[ -n "$user_id" && -n "$access_token" && -n "$refresh_token" ]] || { echo "Signup response did not include user and session tokens" >&2; exit 1; }

login="$(request POST 'token?grant_type=password' "" "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p}')")"
login_code="$(tail -n1 <<<"$login")"
login_json="$(sed '$d' <<<"$login")"
[[ "$login_code" == "200" ]] || { echo "Password login failed HTTP $login_code: $login_json" >&2; exit 1; }
login_access="$(jq -r '.access_token // empty' <<<"$login_json")"
login_refresh="$(jq -r '.refresh_token // empty' <<<"$login_json")"
[[ -n "$login_access" && -n "$login_refresh" ]] || { echo "Login did not return session tokens" >&2; exit 1; }

profile="$(curl -sS -w '\n%{http_code}' "$API_URL/auth/v1/user" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $login_access")"
profile_code="$(tail -n1 <<<"$profile")"
profile_json="$(sed '$d' <<<"$profile")"
[[ "$profile_code" == "200" && "$(jq -r '.id' <<<"$profile_json")" == "$user_id" ]] || { echo "Authenticated user lookup failed: HTTP $profile_code $profile_json" >&2; exit 1; }

refresh="$(request POST 'token?grant_type=refresh_token' "" "$(jq -nc --arg r "$login_refresh" '{refresh_token:$r}')")"
refresh_code="$(tail -n1 <<<"$refresh")"
refresh_json="$(sed '$d' <<<"$refresh")"
[[ "$refresh_code" == "200" ]] || { echo "Refresh token exchange failed HTTP $refresh_code: $refresh_json" >&2; exit 1; }
refreshed_access="$(jq -r '.access_token // empty' <<<"$refresh_json")"
[[ -n "$refreshed_access" ]] || { echo "Refresh response did not include access token" >&2; exit 1; }

logout="$(request POST logout "$refreshed_access")"
logout_code="$(tail -n1 <<<"$logout")"
[[ "$logout_code" == "204" || "$logout_code" == "200" ]] || { echo "Logout failed HTTP $logout_code" >&2; exit 1; }

# Verify that an invalid password is rejected rather than creating a session.
bad_login="$(request POST 'token?grant_type=password' "" "$(jq -nc --arg e "$email" '{email:$e,password:"definitely-wrong-password"}')")"
bad_code="$(tail -n1 <<<"$bad_login")"
[[ "$bad_code" == "400" || "$bad_code" == "401" ]] || { echo "Invalid-password login unexpectedly returned HTTP $bad_code" >&2; exit 1; }

echo "Phase 30 local GoTrue API passed: signup, password login, authenticated user lookup, refresh-token exchange, logout, and invalid-password rejection. User: $user_id"
