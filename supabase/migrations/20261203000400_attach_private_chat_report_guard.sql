-- Ensure the private-chat report authorization guard is attached in every environment.
-- The guarded function is created by 20261202000100_unify_chat_auth_identity.sql.
begin;

drop trigger if exists hapn_guard_private_chat_report_insert
  on public.chat_private_reports;
create trigger hapn_guard_private_chat_report_insert
before insert on public.chat_private_reports
for each row execute function public.hapn_guard_private_chat_report_insert();

commit;
