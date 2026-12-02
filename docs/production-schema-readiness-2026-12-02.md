# Production schema readiness snapshot — 2026-12-02

Project: `xeablvxtlxdwuiiawsgq`
Method: read-only queries against `information_schema.columns`, `information_schema.tables`, and `pg_proc`. No DDL or data writes were executed.

## Confirmed present
- `public.profiles` — only the baseline columns `user_id,email,full_name,role,college_id,is_active,created_at,updated_at` were returned by this targeted check.
- `public.events` — includes the existing event fields such as `date,time,end_date,end_time,poster_url,visibility_scope`.
- `public.campus_members` — present with existing membership columns.

## Confirmed absent in this targeted check
- Tables: `event_registrations`, `college_verification_requests`, `college_verification_tokens`, `public_profiles`.
- Profile fields expected by Phase 4: `phone,roll_number,college_email,college_email_verified,verified_campus_badge,campus_verified_at,verification_method,department,graduation_year,bio,avatar_path,account_settings`.
- Event fields expected by Phase 8: `registration_mode,registration_capacity,internal_registration_deadline`.
- RPCs: `register_for_event(uuid)`, `cancel_event_registration(uuid)`, `my_event_registrations()`, `college_event_registration_roster(uuid)`, `issue_college_verification_token(text,uuid,uuid,text,text,timestamptz)`, `complete_college_email_verification(text,uuid)`.

## Interpretation
The targeted production schema check confirms Phase 4 and Phase 8 are not activated in this database. The existing base `profiles`, `events`, and `campus_members` objects remain present. This query did not inspect every policy, trigger, storage object, or all migration SQL, so it is not a full migration-equivalence audit.

## Safety gate
Do not apply Phase 4/8/9 migrations or edit the hosted migration ledger yet. First complete migration SQL equivalence and dependency/order review, obtain a full production backup, and verify restore. Existing admin and campus membership rows must be preserved during any later rollout.
