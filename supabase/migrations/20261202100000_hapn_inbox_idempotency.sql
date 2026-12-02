-- Durable idempotency for public Hapn Inbox submissions.
-- A retry with the same UUID returns the original inbox row instead of inserting a duplicate.
begin;

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.hapn_inbox_idempotency (
  idempotency_key uuid primary key,
  submission_id uuid not null unique
    references public.hapn_inbox(id) on delete cascade,
  request_fingerprint bytea not null,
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
  v_existing_fingerprint bytea;
  v_request_payload jsonb;
  v_request_fingerprint bytea;
begin
  if p_idempotency_key is null then
    raise exception 'A valid submission key is required.';
  end if;

  -- Build a canonical normalized payload in memory, then persist only its SHA-256 digest.
  -- Names, email, phone, and message are never copied into the idempotency table.
  v_request_payload := pg_catalog.jsonb_build_object(
    'user_id', p_user_id,
    'college_id', p_college_id,
    'first_name', pg_catalog.btrim(p_first_name),
    'last_name', pg_catalog.btrim(p_last_name),
    'email', pg_catalog.lower(pg_catalog.btrim(p_email)),
    'phone', nullif(pg_catalog.btrim(p_phone), ''),
    'message', pg_catalog.btrim(p_message),
    'source_type', p_source_type,
    'source_id', p_source_id,
    'source_label', nullif(pg_catalog.btrim(p_source_label), '')
  );
  v_request_fingerprint := extensions.digest(convert_to(v_request_payload::text, 'UTF8'), 'sha256');

  -- Serialize identical keys. The lock and mapping insert share the same transaction.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('hapn-inbox-idempotency:' || p_idempotency_key::text, 0)
  );

  select i.submission_id, i.request_fingerprint
    into v_submission_id, v_existing_fingerprint
    from public.hapn_inbox_idempotency i
   where i.idempotency_key = p_idempotency_key;

  if found then
    select h.* into v_submission
      from public.hapn_inbox h
     where h.id = v_submission_id;

    if not found then
      raise exception 'The previous submission could not be recovered.';
    end if;

    -- Exact digest equality covers every normalized input, including explicit null values.
    if v_existing_fingerprint is distinct from v_request_fingerprint then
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

  insert into public.hapn_inbox_idempotency(idempotency_key, submission_id, request_fingerprint)
  values (p_idempotency_key, v_submission_id, v_request_fingerprint);

  return v_submission_id;
end
$function$;

revoke all on function public.submit_hapn_inbox_idempotent(uuid,uuid,uuid,text,text,text,text,text,text,uuid,text)
  from public, anon, authenticated;
grant execute on function public.submit_hapn_inbox_idempotent(uuid,uuid,uuid,text,text,text,text,text,text,uuid,text)
  to service_role;

commit;
