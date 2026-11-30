-- Phase 3 follow-up: protect event-submission moderation with the same
-- AAL2 and live-session gates used for other privileged admin writes.
-- Public/anonymous INSERTs are deliberately not covered by these triggers.
begin;

do $preflight$
begin
  if to_regprocedure('public.require_admin_aal2_for_sensitive_writes()') is null then
    raise exception 'Phase 3 AAL2 guard is missing; apply Phase 3 admin MFA migrations first';
  end if;
  if to_regprocedure('public.require_live_admin_session_for_sensitive_writes()') is null then
    raise exception 'Phase 3 live-session guard is missing; apply Phase 3 session migrations first';
  end if;
end;
$preflight$;

drop trigger if exists aaa_require_live_admin_session_event_submissions on public.event_submissions;
create trigger aaa_require_live_admin_session_event_submissions
before update or delete on public.event_submissions
for each row execute function public.require_live_admin_session_for_sensitive_writes();

drop trigger if exists require_admin_aal2_event_submissions on public.event_submissions;
create trigger require_admin_aal2_event_submissions
before update or delete on public.event_submissions
for each row execute function public.require_admin_aal2_for_sensitive_writes();

commit;
