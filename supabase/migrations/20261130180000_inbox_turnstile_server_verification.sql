-- Verify Cloudflare Turnstile server-side before accepting public Hapn Inbox submissions.
-- The browser no longer has direct EXECUTE permission on this RPC.
begin;

drop function if exists public.submit_hapn_inbox(uuid,text,text,text,text,text,text,uuid,text);

create or replace function public.submit_hapn_inbox(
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
  v_id uuid;
  v_college uuid := p_college_id;
  v_event_title text;
  v_email_hour integer;
  v_email_day integer;
  v_user_hour integer;
  v_user_day integer;
begin
  if length(trim(coalesce(p_first_name,''))) not between 1 and 60 then
    raise exception 'Enter your first name.';
  end if;
  if length(trim(coalesce(p_last_name,''))) not between 1 and 60 then
    raise exception 'Enter your last name.';
  end if;
  if length(trim(coalesce(p_email,''))) not between 5 and 254
     or trim(p_email) !~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$' then
    raise exception 'Enter a valid email address.';
  end if;
  if coalesce(p_phone,'') <> '' and p_phone !~ '^[+]?[0-9][0-9 -]{6,20}$' then
    raise exception 'Enter a valid phone number.';
  end if;
  if length(trim(coalesce(p_message,''))) not between 5 and 5000 then
    raise exception 'Message must contain 5 to 5000 characters.';
  end if;
  if p_source_type not in ('message','event_report','campus_post_report') then
    raise exception 'Invalid message type.';
  end if;
  if p_user_id is not null and not exists (
    select 1 from auth.users u where u.id = p_user_id
  ) then
    raise exception 'Invalid submitting account.';
  end if;

  if p_source_type = 'event_report' then
    if p_source_id is null then raise exception 'The event could not be identified.'; end if;
    select e.college_id, e.title into v_college, v_event_title
      from public.events e where e.id = p_source_id;
    if not found then raise exception 'The event could not be found.'; end if;
    if p_college_id is not null and p_college_id is distinct from v_college then
      raise exception 'Event college does not match.';
    end if;
  elsif p_source_type = 'campus_post_report' then
    if p_source_id is null then raise exception 'The Campus Board post could not be identified.'; end if;
    select p.college_id into v_college from public.campus_posts p where p.id = p_source_id;
    if not found then raise exception 'The Campus Board post could not be found.'; end if;
    if p_college_id is not null and p_college_id is distinct from v_college then
      raise exception 'Post college does not match.';
    end if;
  end if;

  if v_college is not null and not exists (
    select 1 from public.colleges c where c.id = v_college and c.is_active
  ) then
    raise exception 'Choose an active college.';
  end if;

  if p_user_id is not null and v_college is null then
    select cm.college_id into v_college
      from public.campus_members cm where cm.user_id = p_user_id limit 1;
  end if;

  -- Serialize requests by normalized email and account before counting, so
  -- concurrent requests cannot race the database-side throttles.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('hapn-inbox-email:' || lower(trim(p_email)), 0)
  );
  if p_user_id is not null then
    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended('hapn-inbox-user:' || p_user_id::text, 0)
    );
  end if;

  select count(*) filter (where i.created_at > pg_catalog.now() - interval '1 hour'),
         count(*) filter (where i.created_at > pg_catalog.now() - interval '1 day')
    into v_email_hour, v_email_day
    from public.hapn_inbox i
   where lower(i.email) = lower(trim(p_email));
  if v_email_hour >= 3 or v_email_day >= 8 then
    raise exception 'Too many messages from this email. Please try again later.';
  end if;

  if p_user_id is not null then
    select count(*) filter (where i.created_at > pg_catalog.now() - interval '1 hour'),
           count(*) filter (where i.created_at > pg_catalog.now() - interval '1 day')
      into v_user_hour, v_user_day
      from public.hapn_inbox i where i.user_id = p_user_id;
    if v_user_hour >= 5 or v_user_day >= 12 then
      raise exception 'Too many messages from this account. Please try again later.';
    end if;
  end if;

  insert into public.hapn_inbox(
    college_id,user_id,first_name,last_name,email,phone,message,
    source_type,source_id,source_label
  ) values (
    v_college,p_user_id,trim(p_first_name),trim(p_last_name),lower(trim(p_email)),
    nullif(trim(p_phone),''),trim(p_message),p_source_type,p_source_id,
    coalesce(nullif(trim(p_source_label),''),v_event_title)
  ) returning id into v_id;

  return v_id;
end
$function$;

revoke all on function public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)
  from public, anon, authenticated;
grant execute on function public.submit_hapn_inbox(uuid,uuid,text,text,text,text,text,text,uuid,text)
  to service_role;

commit;
