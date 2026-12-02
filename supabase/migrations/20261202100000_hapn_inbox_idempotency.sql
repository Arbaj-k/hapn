-- Durable idempotency for public Hapn Inbox submissions.
-- A retry with the same UUID returns the original inbox row instead of inserting a duplicate.
begin;

create table if not exists public.hapn_inbox_idempotency (
  idempotency_key uuid primary key,
  submission_id uuid not null unique
    references public.hapn_inbox(id) on delete cascade,
  created_at timestamptz not null default pg_catalog.now()
);

alter table public.hapn_inbox_idempotency enable row level security;
revoke all on public.hapn_inbox_idempotency from public, anon, authenticated;

create or replace function public.submit_hapn_inbox_idempotent(
  p_idempotency_key uuid,
  p_user_id uuid,
  p_college_id uuid,
  p_first_name text,
  p_last_name text,
  p_email text,
  p_phone text,
  p_message text,
  p_source_type text default 'message',
  p_source_id uuid default null,
  p_source_label text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_submission_id uuid;
  v_submission public.hapn_inbox%rowtype;
begin
  if p_idempotency_key is null then
    raise exception 'A valid submission key is required.';
  end if;

  -- Serialize identical keys. The lock and mapping insert share the same transaction.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('hapn-inbox-idempotency:' || p_idempotency_key::text, 0)
  );

  select i.submission_id
    into v_submission_id
    from public.hapn_inbox_idempotency i
   where i.idempotency_key = p_idempotency_key;

  if found then
    select h.* into v_submission
      from public.hapn_inbox h
     where h.id = v_submission_id;

    if not found then
      raise exception 'The previous submission could not be recovered.';
    end if;

    -- A key may only replay the exact same logical submission.
    if v_submission.user_id is distinct from p_user_id
       or v_submission.first_name is distinct from pg_catalog.btrim(p_first_name)
       or v_submission.last_name is distinct from pg_catalog.btrim(p_last_name)
       or v_submission.email is distinct from pg_catalog.lower(pg_catalog.btrim(p_email))
       or v_submission.phone is distinct from pg_catalog.nullif(pg_catalog.btrim(p_phone), '')
       or v_submission.message is distinct from pg_catalog.btrim(p_message)
       or v_submission.source_type is distinct from p_source_type
       or v_submission.source_id is distinct from p_source_id
       or (p_college_id is not null and v_submission.college_id is distinct from p_college_id)
       or (p_source_label is not null and v_submission.source_label is distinct from pg_catalog.nullif(pg_catalog.btrim(p_source_label), '')) then
      raise exception 'This submission key was already used for different details.';
    end if;

    return v_submission_id;
  end if;

  -- The existing RPC retains all validation, college routing, and rate limits.
  v_submission_id := public.submit_hapn_inbox(
    p_user_id => p_user_id,
    p_college_id => p_college_id,
    p_first_name => p_first_name,
    p_last_name => p_last_name,
    p_email => p_email,
    p_phone => p_phone,
    p_message => p_message,
    p_source_type => p_source_type,
    p_source_id => p_source_id,
    p_source_label => p_source_label
  );

  insert into public.hapn_inbox_idempotency(idempotency_key, submission_id)
  values (p_idempotency_key, v_submission_id);

  return v_submission_id;
end
$function$;

revoke all on function public.submit_hapn_inbox_idempotent(uuid,uuid,uuid,text,text,text,text,text,text,uuid,text)
  from public, anon, authenticated;
grant execute on function public.submit_hapn_inbox_idempotent(uuid,uuid,uuid,text,text,text,text,text,text,uuid,text)
  to service_role;

commit;
