-- Prevent the same account from submitting duplicate reports for one private message.
-- Existing rows were checked for duplicates before this index was applied live.
create unique index if not exists chat_private_reports_reporter_message_key
on public.chat_private_reports (reporter_id, message_id);
