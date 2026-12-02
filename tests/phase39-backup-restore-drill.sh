#!/usr/bin/env bash
set -euo pipefail
export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-5432}" PGUSER="${PGUSER:-postgres}" PGPASSWORD="${PGPASSWORD:-postgres}"
trap 'sudo rm -f /tmp/hapn-phase39.dump /tmp/hapn-phase39.toc' EXIT
command -v docker >/dev/null
command -v psql >/dev/null
for attempt in $(seq 1 30); do
  if pg_isready -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" >/dev/null 2>&1; then break; fi
  sleep 2
done
pg_isready -h "$PGHOST" -p "$PGPORT" -U "$PGUSER"
psql -v ON_ERROR_STOP=1 -d postgres -c "DROP DATABASE IF EXISTS hapn_restore_source WITH (FORCE)"
psql -v ON_ERROR_STOP=1 -d postgres -c "DROP DATABASE IF EXISTS hapn_restore_target WITH (FORCE)"
psql -v ON_ERROR_STOP=1 -d postgres -c "CREATE DATABASE hapn_restore_source"
psql -v ON_ERROR_STOP=1 -d hapn_restore_source <<'SQL'
CREATE TABLE profiles (user_id uuid PRIMARY KEY, email text NOT NULL UNIQUE, role text NOT NULL CHECK (role IN ('super_admin','college_admin','student')), college_id uuid, college_email_verified boolean NOT NULL DEFAULT false);
CREATE TABLE campus_members (user_id uuid PRIMARY KEY, email text NOT NULL UNIQUE, college_id uuid NOT NULL);
CREATE TABLE admin_audit_log (id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, entity_type text NOT NULL, action text NOT NULL, created_at timestamptz NOT NULL DEFAULT now());
INSERT INTO profiles(user_id,email,role) VALUES
 ('10000000-0000-4000-8000-000000000001','admin@hapn.test','super_admin'),
 ('10000000-0000-4000-8000-000000000002','student@personal.test','student');
INSERT INTO campus_members(user_id,email,college_id) VALUES
 ('10000000-0000-4000-8000-000000000002','student@personal.test','20000000-0000-4000-8000-000000000001');
INSERT INTO admin_audit_log(entity_type,action) VALUES ('profile','insert'),('profile','insert'),('campus_member','insert');
SQL
# Capture deterministic logical fingerprints before taking a custom-format backup.
before="$(psql -X -A -t -v ON_ERROR_STOP=1 -d hapn_restore_source -c "SELECT (SELECT count(*) FROM profiles)||':'||(SELECT count(*) FROM campus_members)||':'||(SELECT count(*) FROM admin_audit_log)||':'||(SELECT md5(string_agg(user_id::text||'|'||email||'|'||role||'|'||college_email_verified::text,',' ORDER BY user_id)) FROM profiles)")"
docker run --rm --user "$(id -u):$(id -g)" --network host -v /tmp:/tmp -e PGPASSWORD="$PGPASSWORD" postgres:16 pg_dump -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" --format=custom --no-owner --no-acl --file=/tmp/hapn-phase39.dump hapn_restore_source
test -s /tmp/hapn-phase39.dump
docker run --rm --user "$(id -u):$(id -g)" --network host -v /tmp:/tmp postgres:16 pg_restore --list /tmp/hapn-phase39.dump >/tmp/hapn-phase39.toc
grep -Eq "TABLE DATA public profiles" /tmp/hapn-phase39.toc
psql -v ON_ERROR_STOP=1 -d postgres -c "CREATE DATABASE hapn_restore_target"
docker run --rm --user "$(id -u):$(id -g)" --network host -v /tmp:/tmp -e PGPASSWORD="$PGPASSWORD" postgres:16 pg_restore --host "$PGHOST" --port "$PGPORT" --username "$PGUSER" --exit-on-error --no-owner --no-acl --dbname=hapn_restore_target /tmp/hapn-phase39.dump
after="$(psql -X -A -t -v ON_ERROR_STOP=1 -d hapn_restore_target -c "SELECT (SELECT count(*) FROM profiles)||':'||(SELECT count(*) FROM campus_members)||':'||(SELECT count(*) FROM admin_audit_log)||':'||(SELECT md5(string_agg(user_id::text||'|'||email||'|'||role||'|'||college_email_verified::text,',' ORDER BY user_id)) FROM profiles)")"
[[ "$before" == "$after" ]] || { echo "restore fingerprint mismatch: before=$before after=$after" >&2; exit 1; }
# Prove a failed transactional schema/data change leaves the restored database unchanged.
set +e
psql -v ON_ERROR_STOP=1 -d hapn_restore_target <<'SQL'
BEGIN;
ALTER TABLE profiles ADD COLUMN unsafe_partial_change text;
INSERT INTO profiles(user_id,email,role) VALUES ('10000000-0000-4000-8000-000000000099','must-rollback@hapn.test','student');
SELECT 1/0;
COMMIT;
SQL
rollback_status=$?
set -e
[[ "$rollback_status" -ne 0 ]] || { echo "expected injected failure did not fail" >&2; exit 1; }
psql -v ON_ERROR_STOP=1 -d hapn_restore_target <<'SQL'
DO $$
BEGIN
 IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='profiles' AND column_name='unsafe_partial_change') THEN RAISE EXCEPTION 'transactional DDL was not rolled back'; END IF;
 IF EXISTS (SELECT 1 FROM profiles WHERE email='must-rollback@hapn.test') THEN RAISE EXCEPTION 'transactional DML was not rolled back'; END IF;
 IF (SELECT count(*) FROM profiles) <> 2 THEN RAISE EXCEPTION 'restored profile count changed'; END IF;
END $$;
SQL
echo "Phase 39 PASS: custom-format backup created; clean database restore completed; logical row-count/content fingerprints match; injected failed transaction rolled back DDL and DML without partial state."
