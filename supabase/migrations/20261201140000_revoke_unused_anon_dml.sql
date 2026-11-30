-- Remove anonymous DML privileges that have no corresponding
-- anon RLS policy. Keep the explicitly supported public read/insert paths.
begin;

revoke insert, update, delete on table
  public.chat_rooms,
  public.college_email_domains,
  public.colleges,
  public.fests
from anon;

revoke select, insert, update, delete on table
  public.event_archive
from anon;

revoke select, update, delete on table
  public.event_submissions
from anon;

commit;
