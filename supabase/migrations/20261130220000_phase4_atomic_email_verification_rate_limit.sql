-- Make college verification email issuance and hourly throttling atomic.
begin;
create or replace function public.issue_college_verification_token(
  p_token_hash text,p_user_id uuid,p_college_id uuid,p_college_email text,
  p_return_path text,p_expires_at timestamptz
)
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare v_recent_count integer;
begin
  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$'
     or p_user_id is null or p_college_id is null or p_college_email is null
     or char_length(p_college_email) not between 5 and 254
     or p_college_email <> lower(p_college_email)
     or p_college_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or p_return_path is null
     or p_return_path not in ('/profile/','/connect/board/')
     or p_expires_at is null or p_expires_at <= pg_catalog.now()
     or p_expires_at > pg_catalog.now() + interval '31 minutes' then
    raise exception 'Invalid college verification token request' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,0));

  -- Lock the profile before touching token rows. College switching uses the same
  -- profile-then-token order, so a token cannot be issued for a college being left.
  perform 1
  from auth.users u
  join public.profiles p on p.user_id=u.id
  join public.colleges c on c.id=p_college_id and c.is_active=true
  join public.college_email_domains d on d.college_id=c.id
    and d.domain=lower(pg_catalog.split_part(p_college_email,'@',2)) and d.is_active=true
  where u.id=p_user_id and u.email_confirmed_at is not null
    and coalesce(u.is_anonymous,false)=false
    and p.role='student' and p.is_active=true and p.college_email_verified is not true
    and p.college_id=p_college_id
  for update of p;
  if not found then
    raise exception 'Active student, selected college, and approved email domain are required'
      using errcode='42501';
  end if;
  select count(*)::integer into v_recent_count from public.college_verification_tokens t
  where t.user_id=p_user_id and t.created_at >= pg_catalog.now()-interval '1 hour';
  if v_recent_count >= 3 then return false; end if;
  update public.college_verification_tokens
    set consumed_at=coalesce(consumed_at,pg_catalog.now())
  where user_id=p_user_id and consumed_at is null;
  insert into public.college_verification_tokens(
    token_hash,user_id,college_id,college_email,return_path,expires_at
  ) values (p_token_hash,p_user_id,p_college_id,p_college_email,p_return_path,p_expires_at);
  return true;
end
$function$;
revoke all on function public.issue_college_verification_token(text,uuid,uuid,text,text,timestamptz)
  from public,anon,authenticated;
grant execute on function public.issue_college_verification_token(text,uuid,uuid,text,text,timestamptz)
  to service_role;
create or replace function public.complete_college_email_verification(p_token_hash text,p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_token public.college_verification_tokens;
  v_name text;
begin
  if p_token_hash is null or pg_catalog.length(p_token_hash) <> 64
     or p_token_hash !~ '^[0-9a-f]{64}$' or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id
    and consumed_at is null and expires_at>pg_catalog.now();
  if not found then
    raise exception 'This verification link is invalid, expired, or already used';
  end if;

  -- Keep lock order consistent with token issuance and college switching:
  -- advisory lock, student profile row, then token row.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,0));
  select p.full_name into v_name
  from public.profiles p
  where p.user_id=p_user_id and p.role='student' and p.is_active=true
    and p.college_id=v_token.college_id
  for update;
  if not found then
    raise exception 'Your selected college changed. Request a new verification link.';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id
    and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then
    raise exception 'This verification link is invalid, expired, or already used';
  end if;

  if not exists (
    select 1
    from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(pg_catalog.split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then
    raise exception 'This college email domain is no longer approved';
  end if;

  update public.college_verification_tokens
    set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
  where user_id=p_user_id and role='student' and is_active=true
  returning full_name into v_name;

  if not found then raise exception 'Student profile is unavailable'; end if;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (p_user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text,uuid) from public,anon,authenticated;
grant execute on function public.complete_college_email_verification(text,uuid) to service_role;

commit;
 or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id
    and consumed_at is null and expires_at>pg_catalog.now();
  if not found then
    raise exception 'This verification link is invalid, expired, or already used';
  end if;

  -- Keep lock order consistent with token issuance and college switching:
  -- advisory lock, student profile row, then token row.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,0));
  select p.full_name into v_name
  from public.profiles p
  where p.user_id=p_user_id and p.role='student' and p.is_active=true
    and p.college_id=v_token.college_id
  for update;
  if not found then
    raise exception 'Your selected college changed. Request a new verification link.';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id
    and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then
    raise exception 'This verification link is invalid, expired, or already used';
  end if;

  if not exists (
    select 1
    from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(pg_catalog.split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then
    raise exception 'This college email domain is no longer approved';
  end if;

  update public.college_verification_tokens
    set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
  where user_id=p_user_id and role='student' and is_active=true
  returning full_name into v_name;

  if not found then raise exception 'Student profile is unavailable'; end if;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (p_user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text,uuid) from public,anon,authenticated;
grant execute on function public.complete_college_email_verification(text,uuid) to service_role;

commit;
 or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id
    and consumed_at is null and expires_at>pg_catalog.now();
  if not found then
    raise exception 'This verification link is invalid, expired, or already used';
  end if;

  -- Keep lock order consistent with token issuance and college switching:
  -- advisory lock, student profile row, then token row.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,0));
  select p.full_name into v_name
  from public.profiles p
  where p.user_id=p_user_id and p.role='student' and p.is_active=true
    and p.college_id=v_token.college_id
  for update;
  if not found then
    raise exception 'Your selected college changed. Request a new verification link.';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id
    and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then
    raise exception 'This verification link is invalid, expired, or already used';
  end if;

  if not exists (
    select 1
    from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(pg_catalog.split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then
    raise exception 'This college email domain is no longer approved';
  end if;

  update public.college_verification_tokens
    set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
  where user_id=p_user_id and role='student' and is_active=true
  returning full_name into v_name;

  if not found then raise exception 'Student profile is unavailable'; end if;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (p_user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text,uuid) from public,anon,authenticated;
grant execute on function public.complete_college_email_verification(text,uuid) to service_role;

commit;
 or p_user_id is null then
    raise exception 'Invalid or expired verification link' using errcode='22023';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id
    and consumed_at is null and expires_at>pg_catalog.now();
  if not found then
    raise exception 'This verification link is invalid, expired, or already used';
  end if;

  -- Keep lock order consistent with token issuance and college switching:
  -- advisory lock, student profile row, then token row.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,0));
  select p.full_name into v_name
  from public.profiles p
  where p.user_id=p_user_id and p.role='student' and p.is_active=true
    and p.college_id=v_token.college_id
  for update;
  if not found then
    raise exception 'Your selected college changed. Request a new verification link.';
  end if;

  select * into v_token
  from public.college_verification_tokens
  where token_hash=p_token_hash and user_id=p_user_id
    and consumed_at is null and expires_at>pg_catalog.now()
  for update;
  if not found then
    raise exception 'This verification link is invalid, expired, or already used';
  end if;

  if not exists (
    select 1
    from public.college_email_domains d
    join public.colleges c on c.id=d.college_id and c.is_active=true
    where d.college_id=v_token.college_id
      and d.domain=lower(pg_catalog.split_part(v_token.college_email,'@',2))
      and d.is_active=true
  ) then
    raise exception 'This college email domain is no longer approved';
  end if;

  update public.college_verification_tokens
    set consumed_at=pg_catalog.now()
  where token_hash=p_token_hash;

  update public.profiles
    set college_email=v_token.college_email,
        college_email_verified=true,
        verified_campus_badge=true,
        campus_verified_at=pg_catalog.now(),
        verification_method='email_domain'
  where user_id=p_user_id and role='student' and is_active=true
  returning full_name into v_name;

  if not found then raise exception 'Student profile is unavailable'; end if;

  insert into public.campus_members(user_id,email,college_id,full_name)
  values (p_user_id,v_token.college_email,v_token.college_id,v_name)
  on conflict (user_id) do update
    set email=excluded.email,college_id=excluded.college_id,
        full_name=coalesce(excluded.full_name,campus_members.full_name),
        updated_at=pg_catalog.now();

  return jsonb_build_object('success',true,'college_id',v_token.college_id,'return_path',v_token.return_path);
end
$function$;

revoke all on function public.complete_college_email_verification(text,uuid) from public,anon,authenticated;
grant execute on function public.complete_college_email_verification(text,uuid) to service_role;

commit;
