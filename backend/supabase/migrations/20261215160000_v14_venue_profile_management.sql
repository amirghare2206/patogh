-- PATOQ V14: owner-managed venue profile with atomic provider sync.
-- Apply on Staging after backup and after 20261215150000_v14_venue_host_audit_hardening.sql.
begin;

create or replace function public.ensure_venue_entity_v14(p_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_profile public.venue_profiles%rowtype;
  v_venue_id uuid;
begin
  if p_user_id is null then raise exception 'USER_REQUIRED'; end if;
  if not exists (
    select 1 from public.user_roles
    where user_id=p_user_id and role='venue' and status='active'
  ) then
    update public.venues set approved=false where owner_id=p_user_id;
    return null;
  end if;

  select * into v_profile from public.venue_profiles where user_id=p_user_id;
  if not found then raise exception 'VENUE_PROFILE_REQUIRED'; end if;

  perform pg_advisory_xact_lock(hashtext(p_user_id::text)::bigint);
  select id into v_venue_id
  from public.venues where owner_id=p_user_id
  order by created_at asc limit 1;

  if v_venue_id is null then
    insert into public.venues(owner_id,name,city,address,description,capacity,approved)
    values(
      p_user_id,trim(v_profile.business_name),trim(v_profile.city),
      nullif(trim(v_profile.address),''),coalesce(v_profile.description,''),
      greatest(coalesce(v_profile.capacity,0),0),true
    ) returning id into v_venue_id;
  else
    update public.venues
    set name=trim(v_profile.business_name),
        city=trim(v_profile.city),
        address=nullif(trim(v_profile.address),''),
        description=coalesce(v_profile.description,''),
        capacity=greatest(coalesce(v_profile.capacity,0),0),
        approved=true
    where id=v_venue_id;
  end if;

  update public.venues set approved=false
  where owner_id=p_user_id and id<>v_venue_id;
  return v_venue_id;
end;
$$;
revoke all on function public.ensure_venue_entity_v14(uuid) from public,anon,authenticated;

create or replace function public.sync_venue_entity_from_profile_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if exists(select 1 from public.user_roles
    where user_id=new.user_id and role='venue' and status='active') then
    perform public.ensure_venue_entity_v14(new.user_id);
  end if;
  return new;
end;
$$;
revoke all on function public.sync_venue_entity_from_profile_v14() from public,anon,authenticated;
drop trigger if exists trg_sync_venue_entity_profile_v14 on public.venue_profiles;
create trigger trg_sync_venue_entity_profile_v14
after insert or update on public.venue_profiles
for each row execute function public.sync_venue_entity_from_profile_v14();

create or replace function public.sync_venue_entity_from_role_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if new.role='venue' then
    if new.status='active' then
      perform public.ensure_venue_entity_v14(new.user_id);
    else
      update public.venues set approved=false where owner_id=new.user_id;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.sync_venue_entity_from_role_v14() from public,anon,authenticated;
drop trigger if exists trg_sync_venue_entity_role_v14 on public.user_roles;
create trigger trg_sync_venue_entity_role_v14
after insert or update of status on public.user_roles
for each row when (new.role='venue')
execute function public.sync_venue_entity_from_role_v14();

create or replace function public.get_my_venue_profile_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_profile public.venue_profiles%rowtype;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles
    where user_id=auth.uid() and role='venue' and status='active') then
    raise exception 'ACTIVE_VENUE_ROLE_REQUIRED';
  end if;
  select * into v_profile from public.venue_profiles where user_id=auth.uid();
  if not found then raise exception 'VENUE_PROFILE_NOT_FOUND'; end if;
  return to_jsonb(v_profile);
end;
$$;

create or replace function public.update_my_venue_profile_v14(p_profile jsonb)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_type text;
  v_name text;
  v_city text;
  v_address text;
  v_description text;
  v_capacity integer;
  v_amenities text[];
  v_tags text[];
  v_website text;
  v_phone text;
  v_province text;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles
    where user_id=v_user and role='venue' and status='active') then
    raise exception 'ACTIVE_VENUE_ROLE_REQUIRED';
  end if;
  if p_profile is null or jsonb_typeof(p_profile)<>'object' then
    raise exception 'INVALID_PROFILE_PAYLOAD';
  end if;

  v_type := trim(coalesce(p_profile->>'business_type',''));
  v_name := trim(coalesce(p_profile->>'business_name',''));
  v_city := trim(coalesce(p_profile->>'city',''));
  v_address := trim(coalesce(p_profile->>'address',''));
  v_description := trim(coalesce(p_profile->>'description',''));
  v_capacity := coalesce(nullif(p_profile->>'capacity','')::integer,0);
  v_province := trim(coalesce(p_profile->>'province',''));
  v_website := trim(coalesce(p_profile->>'website',''));
  v_phone := trim(coalesce(p_profile->>'contact_phone',''));

  if length(v_type) not between 2 and 80 then raise exception 'INVALID_VENUE_TYPE'; end if;
  if length(v_name) not between 2 and 120 then raise exception 'INVALID_VENUE_NAME'; end if;
  if length(v_city) not between 2 and 80 then raise exception 'INVALID_VENUE_CITY'; end if;
  if length(v_address) not between 5 and 500 then raise exception 'INVALID_VENUE_ADDRESS'; end if;
  if length(v_description)>2000 then raise exception 'VENUE_DESCRIPTION_TOO_LONG'; end if;
  if v_capacity not between 0 and 100000 then raise exception 'INVALID_VENUE_CAPACITY'; end if;
  if jsonb_typeof(coalesce(p_profile->'amenities','[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_profile->'service_tags','[]'::jsonb))<>'array' then
    raise exception 'INVALID_VENUE_LIST_FIELDS';
  end if;
  v_amenities := array(select left(trim(x),80) from jsonb_array_elements_text(coalesce(p_profile->'amenities','[]'::jsonb)) as a(value) where trim(a.value)<>'');
  v_tags := array(select left(trim(x),80) from jsonb_array_elements_text(coalesce(p_profile->'service_tags','[]'::jsonb)) as a(value) where trim(a.value)<>'');
  if cardinality(v_amenities)>40 or cardinality(v_tags)>40 then raise exception 'TOO_MANY_VENUE_TAGS'; end if;
  if v_website<>'' and v_website !~* '^https?://' then raise exception 'INVALID_VENUE_WEBSITE'; end if;

  update public.venue_profiles set
    business_type=v_type,business_name=v_name,description=v_description,
    province=v_province,city=v_city,address=v_address,capacity=v_capacity,
    amenities=v_amenities,service_tags=v_tags,website=v_website,
    contact_phone=v_phone,updated_at=now()
  where user_id=v_user;
  if not found then raise exception 'VENUE_PROFILE_NOT_FOUND'; end if;

  perform public.ensure_venue_entity_v14(v_user);
  return public.get_my_venue_profile_v14();
end;
$$;

revoke all on function public.get_my_venue_profile_v14() from public,anon;
revoke all on function public.update_my_venue_profile_v14(jsonb) from public,anon;
grant execute on function public.get_my_venue_profile_v14() to authenticated;
grant execute on function public.update_my_venue_profile_v14(jsonb) to authenticated;

-- Backfill only active, already-approved venue roles with existing profiles.
do $$
declare v_user_id uuid;
begin
  for v_user_id in
    select ur.user_id from public.user_roles ur
    join public.venue_profiles vp on vp.user_id=ur.user_id
    where ur.role='venue' and ur.status='active'
  loop
    perform public.ensure_venue_entity_v14(v_user_id);
  end loop;
end;
$$;

commit;
