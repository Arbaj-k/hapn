-- Allow event organisers to submit an event before its date is confirmed.
-- The public form already treats the From date as optional; keep end-date
-- validation in the client and retain all other required submission fields.
alter table public.event_submissions
  alter column date drop not null;
