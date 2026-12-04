# Club event publishing permissions

## Behavior

- An active Club Lead (an active `club_memberships` row with `club_role='lead'`) uses the shared Admin event form.
- The College Admin controls publishing separately for each club in Admin → Clubs.
- Default is **Submit for College Admin approval**. A missing policy row is treated as `direct_publish=false`.
- When Direct Publish is enabled, the Club Lead's event is immediately public.
- When approval is required, the Club Lead can submit the same event form, including Hapn internal registration or an external registration URL. The event remains unpublished until a College Admin approves it in the Clubs page.
- A rejection leaves the event unpublished. The Club Lead can revise and resubmit it.
- Club Leads can see and manage only events belonging to clubs where they are active leads. Poster objects are confined to the owning college's event-poster folder.
- Club Leads need an AAL2 live session for event writes and registration-roster access. Attendance QR controls remain College Admin-only.
- Policy changes and event review decisions are written to `admin_audit_log`.

## Database migrations

The feature is additive and depends on the Phase 7 Clubs schema, the multi-college event policies, and the Phase 8 event-registration schema:

1. `20261205070000_club_event_publishing_permissions.sql`
2. `20261205080000_club_event_poster_access.sql`
3. `20261205090000_harden_club_event_authorization.sql`
4. `20261205100000_club_event_live_session_helpers.sql`
5. `20261205110000_club_lead_event_delete_scope.sql`
6. `20261205120000_club_event_integrity_and_audit.sql`
7. `20261205130000_respect_college_mfa_for_club_event_controls.sql`
8. `20261205140000_require_active_student_for_club_event_access.sql`

These migrations are committed to the repository but are **not applied to hosted production**. The Phase 7–9 activation runbook's migration-history reconciliation, admin MFA, backup/restore, and secret-readiness gates still apply. Do not selectively push these migrations or bypass those gates.
