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
     or p_return_path not in ('/profile/','/connect/board/')
     or p_expires_at is null or p_expires_at <= pg_catalog.now()
     or p_expires_at > pg_catalog.now() + interval '31 minutes' then
    raise exception 'Invalid college verification token request' using errcode='22023';
  end if;
  if not exists (
    select 1 from auth.users u
    join public.profiles p on p.user_id=u.id
    join public.colleges c on c.id=p_college_id and c.is_active=true
    join public.college_email_domains d on d.college_id=c.id
      and d.domain=lower(pg_catalog.split_part(p_college_email,'@',2)) and d.is_active=true
    where u.id=p_user_id and u.email_confirmed_at is not null
      and coalesce(u.is_anonymous,false)=false
      and p.role='student' and p.is_active=true and p.college_id=p_college_id
  ) then
    raise exception 'Active student, selected college, and approved email domain are required'
      using errcode='42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,0));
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
commit;
