-- PATOQ V17: deep security, profile persistence, dependent reservations,
-- review moderation, and public lifecycle/privacy hardening.
-- Apply on Staging only after all V16 migrations; back up first.
begin;

-- ---------------------------------------------------------------------------
-- 1) Authorization source of truth: active user_roles, never mutable profiles.role.
-- ---------------------------------------------------------------------------
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1 from public.user_roles ur
    where ur.user_id = auth.uid()
      and ur.role = 'admin'
      and ur.status = 'active'
  );
$$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated, service_role;

update public.profiles p
set role = 'participant', updated_at = now()
where p.role = 'admin'
  and not exists (
    select 1 from public.user_roles ur
    where ur.user_id = p.id and ur.role = 'admin' and ur.status = 'active'
  );

drop policy if exists "profiles_self_write" on public.profiles;
drop policy if exists profiles_self_insert_v17 on public.profiles;
drop policy if exists profiles_self_update_v17 on public.profiles;
drop policy if exists profiles_self_delete_v17 on public.profiles;
drop policy if exists profiles_self_select on public.profiles;
create policy profiles_self_select on public.profiles
  for select to authenticated using (auth.uid() = id);
revoke insert, update, delete on public.profiles from public, anon, authenticated;
grant select on public.profiles to authenticated;

drop policy if exists stories_venue_organizer_insert on public.stories;
create policy stories_venue_organizer_insert on public.stories
  for insert to authenticated
  with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.user_roles ur
      where ur.user_id = auth.uid()
        and ur.status = 'active'
        and ur.role in ('venue','organizer','admin')
    )
  );

-- ---------------------------------------------------------------------------
-- 2) Durable participant profile: province and profile writes through RPC only.
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists province text not null default '';

create or replace function public.save_my_profile_v17(
  p_profile jsonb,
  p_accept_terms boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_phone text;
  v_existing_onboarded boolean := false;
  v_profile_exists boolean := false;
  v_name text;
  v_age integer;
  v_province text;
  v_city text;
  v_interests text[];
  v_avatar_url text;
  v_education text;
  v_marital_status text;
  v_has_children boolean;
  v_military_status text;
  v_personality_type text;
  v_leisure_style text;
  v_personality_tags text[];
  v_personality_answers jsonb;
  v_show_age boolean;
  v_allow_chat boolean;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_profile is null or jsonb_typeof(p_profile) <> 'object' then
    raise exception 'INVALID_PROFILE_PAYLOAD';
  end if;

  select coalesce(p.onboarding_completed,false) into v_existing_onboarded
  from public.profiles p where p.id = v_uid for update;
  v_profile_exists := found;
  if not v_profile_exists and not coalesce(p_accept_terms,false) then
    raise exception 'TERMS_ACCEPTANCE_REQUIRED';
  end if;

  v_name := btrim(coalesce(p_profile->>'name',''));
  v_province := btrim(coalesce(p_profile->>'province',''));
  v_city := btrim(coalesce(p_profile->>'city',''));
  if char_length(v_name) not between 2 and 80 then raise exception 'INVALID_PROFILE_NAME'; end if;
  if v_province <> '' and char_length(v_province) not between 2 and 80 then
    raise exception 'INVALID_PROFILE_PROVINCE';
  end if;
  if not v_profile_exists and char_length(v_province) not between 2 and 80 then
    raise exception 'INVALID_PROFILE_PROVINCE';
  end if;
  if char_length(v_city) not between 2 and 80 then raise exception 'INVALID_PROFILE_CITY'; end if;

  if jsonb_typeof(p_profile->'age') is distinct from 'number' then raise exception 'INVALID_PROFILE_AGE'; end if;
  if (p_profile->>'age')::numeric <> trunc((p_profile->>'age')::numeric)
     or (p_profile->>'age')::numeric not between 13 and 120 then
    raise exception 'INVALID_PROFILE_AGE';
  end if;
  v_age := (p_profile->>'age')::integer;

  if jsonb_typeof(p_profile->'interests') is distinct from 'array' then
    raise exception 'INVALID_PROFILE_INTERESTS';
  end if;
  if jsonb_array_length(p_profile->'interests') > 40
     or exists (
       select 1 from jsonb_array_elements(p_profile->'interests') e
       where jsonb_typeof(e) <> 'string'
          or char_length(btrim(e #>> '{}')) not between 1 and 80
     ) then
    raise exception 'INVALID_PROFILE_INTERESTS';
  end if;
  select coalesce(array_agg(distinct btrim(value)), '{}'::text[]) into v_interests
  from jsonb_array_elements_text(p_profile->'interests') as a(value);
  if cardinality(v_interests) < 3 and (not v_profile_exists or not v_existing_onboarded) then
    raise exception 'INVALID_PROFILE_INTERESTS';
  end if;

  if jsonb_typeof(coalesce(p_profile->'personality_tags','[]'::jsonb)) is distinct from 'array'
     or jsonb_array_length(coalesce(p_profile->'personality_tags','[]'::jsonb)) > 40
     or exists (
       select 1 from jsonb_array_elements(coalesce(p_profile->'personality_tags','[]'::jsonb)) e
       where jsonb_typeof(e) <> 'string' or char_length(btrim(e #>> '{}')) > 80
     ) then
    raise exception 'INVALID_PERSONALITY_TAGS';
  end if;
  select coalesce(array_agg(distinct btrim(value)), '{}'::text[])
    into v_personality_tags
  from jsonb_array_elements_text(coalesce(p_profile->'personality_tags','[]'::jsonb)) as a(value);

  v_personality_answers := coalesce(p_profile->'personality_answers','{}'::jsonb);
  if jsonb_typeof(v_personality_answers) is distinct from 'object'
     or (select count(*) from jsonb_object_keys(v_personality_answers)) > 40
     or exists (
       select 1 from jsonb_each(v_personality_answers) e
       where jsonb_typeof(e.value) <> 'string' or char_length(e.value #>> '{}') > 500
     ) then
    raise exception 'INVALID_PERSONALITY_ANSWERS';
  end if;

  v_avatar_url := nullif(btrim(coalesce(p_profile->>'avatar_url','')),'');
  if v_avatar_url is not null and v_avatar_url !~* '^https?://' then
    raise exception 'INVALID_PROFILE_AVATAR_URL';
  end if;
  v_education := left(btrim(coalesce(p_profile->>'education','')),100);
  v_marital_status := left(btrim(coalesce(p_profile->>'marital_status','')),80);
  v_military_status := left(btrim(coalesce(p_profile->>'military_status','')),80);
  v_personality_type := left(btrim(coalesce(p_profile->>'personality_type','')),120);
  v_leisure_style := left(btrim(coalesce(p_profile->>'leisure_style','')),120);

  if p_profile ? 'has_children'
     and jsonb_typeof(p_profile->'has_children') not in ('boolean','null') then
    raise exception 'INVALID_HAS_CHILDREN_VALUE';
  end if;
  v_has_children := case
    when not (p_profile ? 'has_children') or jsonb_typeof(p_profile->'has_children')='null' then null
    else (p_profile->>'has_children')::boolean
  end;
  if jsonb_typeof(p_profile->'show_age') is distinct from 'boolean'
     or jsonb_typeof(p_profile->'allow_chat') is distinct from 'boolean' then
    raise exception 'INVALID_PROFILE_PRIVACY_SETTINGS';
  end if;
  v_show_age := (p_profile->>'show_age')::boolean;
  v_allow_chat := (p_profile->>'allow_chat')::boolean;
  select u.phone into v_phone from auth.users u where u.id = v_uid;

  if not v_profile_exists then
    insert into public.profiles(
      id,phone,name,age,province,city,interests,avatar_url,education,
      marital_status,has_children,military_status,personality_type,leisure_style,
      personality_tags,personality_answers,show_age,allow_chat,onboarding_completed,
      terms_accepted_at,terms_version,privacy_version,updated_at
    ) values (
      v_uid,v_phone,v_name,v_age,v_province,v_city,v_interests,v_avatar_url,v_education,
      v_marital_status,v_has_children,v_military_status,v_personality_type,v_leisure_style,
      v_personality_tags,v_personality_answers,v_show_age,v_allow_chat,true,
      now(),'v14-1','v14-1',now()
    );
  else
    if not v_existing_onboarded and not coalesce(p_accept_terms,false) then
      raise exception 'TERMS_ACCEPTANCE_REQUIRED';
    end if;
    update public.profiles set
      phone = coalesce(v_phone,phone),
      name = v_name,
      age = v_age,
      province = case when v_province <> '' then v_province else province end,
      city = v_city,
      interests = v_interests,
      avatar_url = coalesce(v_avatar_url,avatar_url),
      education = v_education,
      marital_status = v_marital_status,
      has_children = v_has_children,
      military_status = v_military_status,
      personality_type = v_personality_type,
      leisure_style = v_leisure_style,
      personality_tags = v_personality_tags,
      personality_answers = v_personality_answers,
      show_age = v_show_age,
      allow_chat = v_allow_chat,
      onboarding_completed = true,
      terms_accepted_at = case when coalesce(p_accept_terms,false) then now() else terms_accepted_at end,
      terms_version = case when coalesce(p_accept_terms,false) then 'v14-1' else terms_version end,
      privacy_version = case when coalesce(p_accept_terms,false) then 'v14-1' else privacy_version end,
      updated_at = now()
    where id = v_uid;
  end if;

  insert into public.user_roles(user_id,role,status)
  values(v_uid,'participant','active')
  on conflict(user_id,role) do nothing;

  return jsonb_build_object(
    'saved',true,
    'province',coalesce(nullif(v_province,''),(select p.province from public.profiles p where p.id=v_uid)),
    'city',v_city,
    'onboarding_completed',true
  );
end;
$$;
revoke all on function public.save_my_profile_v17(jsonb,boolean) from public, anon;
grant execute on function public.save_my_profile_v17(jsonb,boolean) to authenticated;

-- Matching now uses the durable province field and does not expose allow_chat
-- as an active messaging promise (direct 1:1 messaging is not enabled here).
create or replace function public.list_suggested_profiles_v14(p_limit integer default 20)
returns setof jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $function$
  with me as (
    select id,city,province,interests,personality_tags
    from public.profiles
    where id=auth.uid() and onboarding_completed=true
  ), candidates as (
    select p.id,p.name,p.city,p.province,p.avatar_url,
      case when p.show_age then p.age else null end as visible_age,
      p.show_age,p.interests,p.personality_type,p.leisure_style,p.personality_tags,
      me.city as viewer_city,me.province as viewer_province,
      array(select distinct pi from unnest(coalesce(p.interests,array[]::text[])) as pi
        where pi=any(coalesce(me.interests,array[]::text[]))) as shared_interests,
      array(select distinct pt from unnest(coalesce(p.personality_tags,array[]::text[])) as pt
        where pt=any(coalesce(me.personality_tags,array[]::text[]))) as shared_tags,
      p.updated_at
    from public.profiles p cross join me
    where p.id<>me.id and p.onboarding_completed=true
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=me.id and b.blocked_id=p.id)
           or (b.blocker_id=p.id and b.blocked_id=me.id))
  )
  select jsonb_build_object(
    'id',id,'name',name,'city',city,'province',province,'avatar_url',avatar_url,
    'age',visible_age,'show_age',show_age,'interests',interests,
    'personality_type',personality_type,'leisure_style',leisure_style,
    'personality_tags',personality_tags,'shared_interests',shared_interests,
    'shared_tags',shared_tags
  )
  from candidates
  order by cardinality(shared_interests)+cardinality(shared_tags) desc,
    (city=viewer_city) desc,(province=viewer_province) desc,updated_at desc
  limit greatest(1,least(coalesce(p_limit,20),50));
$function$;
revoke all on function public.list_suggested_profiles_v14(integer) from public,anon;
grant execute on function public.list_suggested_profiles_v14(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- 3) Professional profile reads are owner/admin only; writes use validated RPCs.
-- ---------------------------------------------------------------------------
drop policy if exists venue_profile_owner_admin on public.venue_profiles;
drop policy if exists coordinator_profile_owner_admin on public.coordinator_profiles;
drop policy if exists organizer_profile_owner_admin on public.organizer_profiles;
drop policy if exists venue_profile_owner_admin_read on public.venue_profiles;
drop policy if exists coordinator_profile_owner_admin_read on public.coordinator_profiles;
drop policy if exists organizer_profile_owner_admin_read on public.organizer_profiles;

create policy venue_profile_owner_admin_read on public.venue_profiles
  for select to authenticated using (auth.uid()=user_id or public.is_admin());
create policy coordinator_profile_owner_admin_read on public.coordinator_profiles
  for select to authenticated using (auth.uid()=user_id or public.is_admin());
create policy organizer_profile_owner_admin_read on public.organizer_profiles
  for select to authenticated using (auth.uid()=user_id or public.is_admin());

revoke insert, update, delete on public.venue_profiles from public, anon, authenticated;
revoke insert, update, delete on public.coordinator_profiles from public, anon, authenticated;
revoke insert, update, delete on public.organizer_profiles from public, anon, authenticated;
grant select on public.venue_profiles, public.coordinator_profiles, public.organizer_profiles to authenticated;

create or replace function public.get_my_professional_profile_v17(p_role text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_profile jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role not in ('coordinator','organizer') then raise exception 'INVALID_PROFESSIONAL_ROLE'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role=p_role and ur.status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  if p_role='coordinator' then
    select to_jsonb(cp) into v_profile from public.coordinator_profiles cp where cp.user_id=v_uid;
  else
    select to_jsonb(op) into v_profile from public.organizer_profiles op where op.user_id=v_uid;
  end if;
  if v_profile is null then raise exception 'PROFESSIONAL_PROFILE_NOT_FOUND'; end if;
  return v_profile;
end;
$$;

create or replace function public.update_my_professional_profile_v17(p_role text,p_profile jsonb)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_display_name text;
  v_bio text;
  v_specialties text[];
  v_service_areas text[];
  v_languages text[];
  v_portfolio_urls text[];
  v_certifications jsonb;
  v_experience integer;
  v_description text;
  v_team_size integer;
  v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role not in ('coordinator','organizer') then raise exception 'INVALID_PROFESSIONAL_ROLE'; end if;
  if p_profile is null or jsonb_typeof(p_profile) is distinct from 'object' then
    raise exception 'INVALID_PROFILE_PAYLOAD';
  end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role=p_role and ur.status='active') then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;
  v_display_name:=btrim(coalesce(p_profile->>'display_name',''));
  if char_length(v_display_name) not between 2 and 120 then raise exception 'INVALID_DISPLAY_NAME'; end if;
  v_experience:=coalesce(nullif(p_profile->>'experience_years','')::integer,0);
  if v_experience not between 0 and 60 then raise exception 'INVALID_EXPERIENCE_YEARS'; end if;

  if jsonb_typeof(coalesce(p_profile->'service_areas','[]'::jsonb)) is distinct from 'array'
     or jsonb_typeof(coalesce(p_profile->'portfolio_urls','[]'::jsonb)) is distinct from 'array'
     or jsonb_array_length(coalesce(p_profile->'service_areas','[]'::jsonb))>40
     or jsonb_array_length(coalesce(p_profile->'portfolio_urls','[]'::jsonb))>40 then
    raise exception 'INVALID_PROFILE_LIST_FIELDS';
  end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_profile->'service_areas','[]'::jsonb)) e
    where jsonb_typeof(e)<>'string' or char_length(btrim(e #>> '{}'))>100)
     or exists(select 1 from jsonb_array_elements(coalesce(p_profile->'portfolio_urls','[]'::jsonb)) e
    where jsonb_typeof(e)<>'string' or char_length(btrim(e #>> '{}'))>2048
      or (btrim(e #>> '{}')<>'' and btrim(e #>> '{}') !~* '^https?://')) then
    raise exception 'INVALID_PROFILE_LIST_ITEM';
  end if;
  select coalesce(array_agg(distinct btrim(value)),'{}'::text[]) into v_service_areas
    from jsonb_array_elements_text(coalesce(p_profile->'service_areas','[]'::jsonb)) a(value)
    where btrim(value)<>'';
  select coalesce(array_agg(distinct btrim(value)),'{}'::text[]) into v_portfolio_urls
    from jsonb_array_elements_text(coalesce(p_profile->'portfolio_urls','[]'::jsonb)) a(value)
    where btrim(value)<>'';

  if p_role='coordinator' then
    v_bio:=left(btrim(coalesce(p_profile->>'bio','')),2000);
    if jsonb_typeof(coalesce(p_profile->'specialties','[]'::jsonb)) is distinct from 'array'
       or jsonb_typeof(coalesce(p_profile->'languages','[]'::jsonb)) is distinct from 'array'
       or jsonb_typeof(coalesce(p_profile->'certifications','[]'::jsonb)) is distinct from 'array'
       or jsonb_array_length(coalesce(p_profile->'specialties','[]'::jsonb)) not between 1 and 40
       or jsonb_array_length(coalesce(p_profile->'languages','[]'::jsonb))>20
       or jsonb_array_length(coalesce(p_profile->'certifications','[]'::jsonb))>40 then
      raise exception 'INVALID_COORDINATOR_LIST_FIELDS';
    end if;
    if exists(select 1 from jsonb_array_elements(coalesce(p_profile->'specialties','[]'::jsonb)) e
      where jsonb_typeof(e)<>'string' or char_length(btrim(e #>> '{}')) not between 1 and 100)
       or exists(select 1 from jsonb_array_elements(coalesce(p_profile->'languages','[]'::jsonb)) e
      where jsonb_typeof(e)<>'string' or char_length(btrim(e #>> '{}'))>80)
       or exists(select 1 from jsonb_array_elements(coalesce(p_profile->'certifications','[]'::jsonb)) e
      where jsonb_typeof(e)<>'string' or char_length(btrim(e #>> '{}'))>200) then
      raise exception 'INVALID_COORDINATOR_LIST_ITEM';
    end if;
    select coalesce(array_agg(distinct btrim(value)),'{}'::text[]) into v_specialties
      from jsonb_array_elements_text(coalesce(p_profile->'specialties','[]'::jsonb)) a(value)
      where btrim(value)<>'';
    select coalesce(array_agg(distinct btrim(value)),'{}'::text[]) into v_languages
      from jsonb_array_elements_text(coalesce(p_profile->'languages','[]'::jsonb)) a(value)
      where btrim(value)<>'';
    v_certifications:=coalesce(p_profile->'certifications','[]'::jsonb);
    update public.coordinator_profiles set
      display_name=v_display_name,bio=v_bio,specialties=v_specialties,
      experience_years=v_experience,certifications=v_certifications,
      portfolio_urls=v_portfolio_urls,service_areas=v_service_areas,
      languages=v_languages,updated_at=now()
    where user_id=v_uid;
    if not found then raise exception 'PROFESSIONAL_PROFILE_NOT_FOUND'; end if;
    select to_jsonb(cp) into v_result from public.coordinator_profiles cp where cp.user_id=v_uid;
  else
    v_description:=left(btrim(coalesce(p_profile->>'description','')),2000);
    v_team_size:=coalesce(nullif(p_profile->>'team_size','')::integer,1);
    if v_team_size not between 1 and 100000 then raise exception 'INVALID_TEAM_SIZE'; end if;
    update public.organizer_profiles set
      display_name=v_display_name,description=v_description,
      experience_years=v_experience,portfolio_urls=v_portfolio_urls,
      team_size=v_team_size,service_areas=v_service_areas,updated_at=now()
    where user_id=v_uid;
    if not found then raise exception 'PROFESSIONAL_PROFILE_NOT_FOUND'; end if;
    select to_jsonb(op) into v_result from public.organizer_profiles op where op.user_id=v_uid;
  end if;
  return v_result;
end;
$$;

revoke all on function public.get_my_professional_profile_v17(text) from public,anon;
grant execute on function public.get_my_professional_profile_v17(text) to authenticated;
revoke all on function public.update_my_professional_profile_v17(text,jsonb) from public,anon;
grant execute on function public.update_my_professional_profile_v17(text,jsonb) to authenticated;

-- Dependent-safe event policies must be able to describe child age bands.
alter table public.event_policies_v14
  drop constraint if exists event_policies_v14_min_age_check;
alter table public.event_policies_v14
  drop constraint if exists event_policies_v14_min_age_v17_check;
alter table public.event_policies_v14
  add constraint event_policies_v14_min_age_v17_check
  check (min_age between 0 and 120);

-- ---------------------------------------------------------------------------
-- 4) Dependents are private guardian-owned records; no direct client DML.
--    Reservations remain one guardian-owned row per event, with seat_count.
-- ---------------------------------------------------------------------------
alter table public.dependents enable row level security;
drop policy if exists "dependents_guardian_all" on public.dependents;
drop policy if exists dependents_guardian_select_v17 on public.dependents;
create policy dependents_guardian_select_v17 on public.dependents
  for select to authenticated using (guardian_user_id=auth.uid());
revoke insert,update,delete on public.dependents from public,anon,authenticated;
grant select on public.dependents to authenticated;

create table if not exists public.reservation_dependents_v17 (
  reservation_id uuid not null references public.reservations(id) on delete cascade,
  dependent_id uuid not null references public.dependents(id) on delete cascade,
  guardian_user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(reservation_id,dependent_id)
);
alter table public.reservation_dependents_v17 enable row level security;
revoke all on public.reservation_dependents_v17 from public,anon,authenticated;

do $$
begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    if not exists(select 1 from pg_publication_tables
      where pubname='supabase_realtime' and schemaname='public' and tablename='dependents') then
      alter publication supabase_realtime add table public.dependents;
    end if;
    if not exists(select 1 from pg_publication_tables
      where pubname='supabase_realtime' and schemaname='public' and tablename='dependent_pickup_people') then
      alter publication supabase_realtime add table public.dependent_pickup_people;
    end if;
  end if;
end $$;

alter table public.reservations
  add column if not exists seat_count integer not null default 1;
alter table public.reservations
  drop constraint if exists reservations_seat_count_v17_check;
alter table public.reservations
  add constraint reservations_seat_count_v17_check check (seat_count between 1 and 11);

create or replace function public.list_my_dependents_v17()
returns jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',d.id,'name',d.name,
    'age',coalesce(d.age,extract(year from age(current_date,d.birth_date))::integer),
    'relation',d.relation
  ) order by d.created_at desc),'[]'::jsonb)
  from public.dependents d
  where d.guardian_user_id=auth.uid();
$$;

create or replace function public.save_my_dependent_v17(
  p_name text,p_age integer,p_relation text default 'فرزند',p_dependent_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_old_age integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(btrim(coalesce(p_name,''))) not between 2 and 80 then raise exception 'INVALID_DEPENDENT_NAME'; end if;
  if p_age is null or p_age not between 0 and 120 then raise exception 'INVALID_DEPENDENT_AGE'; end if;
  if char_length(btrim(coalesce(p_relation,''))) not between 2 and 40 then raise exception 'INVALID_DEPENDENT_RELATION'; end if;
  if p_dependent_id is null then
    insert into public.dependents(guardian_user_id,name,age,relation)
    values(v_uid,btrim(p_name),p_age,btrim(p_relation)) returning id into v_id;
  else
    select age into v_old_age from public.dependents
    where id=p_dependent_id and guardian_user_id=v_uid for update;
    if not found then raise exception 'DEPENDENT_NOT_FOUND_OR_FORBIDDEN'; end if;
    if v_old_age is distinct from p_age and (
      exists(
        select 1 from public.reservation_dependents_v17 rd
        join public.reservations r on r.id=rd.reservation_id
        where rd.dependent_id=p_dependent_id and rd.guardian_user_id=v_uid
          and r.status in ('reserved','confirmed','waitlist')
      ) or exists(
        select 1 from public.reservations r
        where r.dependent_id=p_dependent_id and r.user_id=v_uid
          and r.status in ('reserved','confirmed','waitlist')
      )
    ) then raise exception 'DEPENDENT_AGE_LOCKED_BY_ACTIVE_RESERVATION'; end if;
    update public.dependents set name=btrim(p_name),age=p_age,relation=btrim(p_relation)
    where id=p_dependent_id and guardian_user_id=v_uid returning id into v_id;
  end if;
  return v_id;
end;
$$;

create or replace function public.delete_my_dependent_v17(p_dependent_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if exists(
    select 1 from public.reservation_dependents_v17 rd
    join public.reservations r on r.id=rd.reservation_id
    where rd.dependent_id=p_dependent_id and rd.guardian_user_id=auth.uid()
      and r.status in ('reserved','confirmed','waitlist')
  ) or exists(
    select 1 from public.reservations r
    where r.dependent_id=p_dependent_id and r.user_id=auth.uid()
      and r.status in ('reserved','confirmed','waitlist')
  ) then raise exception 'DEPENDENT_HAS_ACTIVE_RESERVATIONS'; end if;
  delete from public.dependents where id=p_dependent_id and guardian_user_id=auth.uid();
  if not found then raise exception 'DEPENDENT_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;

revoke all on function public.list_my_dependents_v17() from public,anon;
grant execute on function public.list_my_dependents_v17() to authenticated;
revoke all on function public.save_my_dependent_v17(text,integer,text,uuid) from public,anon;
grant execute on function public.save_my_dependent_v17(text,integer,text,uuid) to authenticated;
revoke all on function public.delete_my_dependent_v17(uuid) from public,anon;
grant execute on function public.delete_my_dependent_v17(uuid) to authenticated;

alter table public.dependent_pickup_people enable row level security;
drop policy if exists "pickup_guardian_all" on public.dependent_pickup_people;
drop policy if exists dependent_pickup_guardian_select_v17 on public.dependent_pickup_people;
create policy dependent_pickup_guardian_select_v17 on public.dependent_pickup_people
  for select to authenticated using (guardian_user_id=auth.uid());
revoke insert,update,delete on public.dependent_pickup_people from public,anon,authenticated;
grant select on public.dependent_pickup_people to authenticated;

create or replace function public.list_my_dependent_pickup_people_v17(p_dependent_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.dependents d
    where d.id=p_dependent_id and d.guardian_user_id=v_uid) then
    raise exception 'DEPENDENT_NOT_FOUND_OR_FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',pp.id,'name',pp.name,'relation',coalesce(pp.relation,''),'phone',coalesce(pp.phone,''),'active',pp.active
  ) order by pp.created_at desc),'[]'::jsonb) into v_rows
  from public.dependent_pickup_people pp
  where pp.dependent_id=p_dependent_id and pp.guardian_user_id=v_uid;
  return v_rows;
end;
$$;

create or replace function public.save_my_dependent_pickup_person_v17(
  p_dependent_id uuid,p_name text,p_relation text,p_phone text,p_contact_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_id uuid;
  v_phone text:=regexp_replace(
    translate(coalesce(p_phone,''),'۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩','01234567890123456789'),
    '[^0-9+]','','g'
  );
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.dependents d
    where d.id=p_dependent_id and d.guardian_user_id=v_uid) then
    raise exception 'DEPENDENT_NOT_FOUND_OR_FORBIDDEN';
  end if;
  if char_length(btrim(coalesce(p_name,''))) not between 2 and 80 then raise exception 'INVALID_PICKUP_NAME'; end if;
  if char_length(btrim(coalesce(p_relation,''))) not between 2 and 60 then raise exception 'INVALID_PICKUP_RELATION'; end if;
  if v_phone !~ '^\+?[0-9]{8,15}$' then raise exception 'INVALID_PICKUP_PHONE'; end if;
  if p_contact_id is null then
    insert into public.dependent_pickup_people(
      dependent_id,guardian_user_id,name,relation,phone,active
    ) values(p_dependent_id,v_uid,btrim(p_name),btrim(p_relation),v_phone,true)
    returning id into v_id;
  else
    update public.dependent_pickup_people set
      name=btrim(p_name),relation=btrim(p_relation),phone=v_phone,active=true
    where id=p_contact_id and dependent_id=p_dependent_id and guardian_user_id=v_uid
    returning id into v_id;
    if v_id is null then raise exception 'PICKUP_CONTACT_NOT_FOUND_OR_FORBIDDEN'; end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.delete_my_dependent_pickup_person_v17(p_contact_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if exists(
    select 1 from public.dependent_pickup_people pp
    join public.reservation_dependents_v17 rd
      on rd.dependent_id=pp.dependent_id and rd.guardian_user_id=pp.guardian_user_id
    join public.reservations r on r.id=rd.reservation_id
    where pp.id=p_contact_id and pp.guardian_user_id=auth.uid()
      and r.status in ('reserved','confirmed','waitlist')
  ) or exists(
    select 1 from public.dependent_pickup_people pp
    join public.reservations r on r.dependent_id=pp.dependent_id
      and r.user_id=pp.guardian_user_id
    where pp.id=p_contact_id and pp.guardian_user_id=auth.uid()
      and r.status in ('reserved','confirmed','waitlist')
  ) then raise exception 'PICKUP_CONTACT_LOCKED_BY_ACTIVE_RESERVATION'; end if;
  delete from public.dependent_pickup_people
  where id=p_contact_id and guardian_user_id=auth.uid();
  if not found then raise exception 'PICKUP_CONTACT_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;

revoke all on function public.list_my_dependent_pickup_people_v17(uuid) from public,anon;
grant execute on function public.list_my_dependent_pickup_people_v17(uuid) to authenticated;
revoke all on function public.save_my_dependent_pickup_person_v17(uuid,text,text,text,uuid) from public,anon;
grant execute on function public.save_my_dependent_pickup_person_v17(uuid,text,text,text,uuid) to authenticated;
revoke all on function public.delete_my_dependent_pickup_person_v17(uuid) from public,anon;
grant execute on function public.delete_my_dependent_pickup_person_v17(uuid) to authenticated;

create or replace function public.reserve_event_with_dependents_v17(
  p_event_id text,
  p_include_self boolean default true,
  p_dependent_ids uuid[] default '{}'::uuid[],
  p_waitlist_only boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_event public.patogh_events%rowtype;
  v_policy public.event_policies_v14%rowtype;
  v_age integer;
  v_min_age integer;
  v_max_age integer;
  v_mode text;
  v_gender text;
  v_seats integer;
  v_reserved integer;
  v_status text;
  v_reservation_id uuid;
  v_existing_status text;
  v_existing_seat_count integer;
  v_existing_payment_status text;
  v_existing_amount bigint;
  v_dep record;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p
    where p.id=v_uid and p.onboarding_completed=true) then
    raise exception 'PROFILE_ONBOARDING_REQUIRED';
  end if;
  if coalesce(p_include_self,false)=false and coalesce(cardinality(p_dependent_ids),0)=0 then
    raise exception 'AT_LEAST_ONE_PARTICIPANT_REQUIRED';
  end if;
  if coalesce(cardinality(p_dependent_ids),0)>10 then raise exception 'TOO_MANY_DEPENDENTS'; end if;
  if coalesce(cardinality(p_dependent_ids),0) <>
     (select count(distinct u.dependent_id) from unnest(coalesce(p_dependent_ids,'{}'::uuid[])) as u(dependent_id)) then
    raise exception 'DUPLICATE_DEPENDENT_ID';
  end if;

  select * into v_event from public.patogh_events
  where id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if not coalesce(v_event.published,false)
     or v_event.lifecycle_status not in ('booking_open','full')
     or coalesce(v_event.event_mode,'community') in ('conference','private_family')
     or coalesce(v_event.visibility,'public') not in ('public','sponsored')
     or coalesce(v_event.access_type,'public') not in ('public','sponsored') then
    raise exception 'EVENT_NOT_OPEN_FOR_BOOKING';
  end if;
  if coalesce(v_event.price,0)>0
     or exists(
       select 1 from public.pricing_offers_v15 o
       where o.subject_type='event' and o.subject_id=p_event_id
         and o.status='active' and o.participant_visible=true
         and (coalesce(o.price_amount,0)>0
           or jsonb_array_length(coalesce(o.mandatory_fees,'[]'::jsonb))>0)
     ) then
    raise exception 'PAYMENT_REQUIRED';
  end if;

  select * into v_policy from public.event_policies_v14 where event_id=p_event_id;
  v_min_age:=coalesce(v_policy.min_age,18);
  v_max_age:=coalesce(v_policy.max_age,65);
  v_mode:=coalesce(v_policy.attendance_mode,'بزرگسال');
  v_gender:=coalesce(v_policy.gender_policy,'عمومی');

  if p_include_self then
    select age into v_age from public.profiles where id=v_uid;
    if v_age is null then raise exception 'PROFILE_AGE_REQUIRED'; end if;
    -- In a child-with-guardian event the adult is recorded as accompanying
    -- guardian, not as a child participant subject to the child's age band.
    if not (v_mode='کودک با والد' and coalesce(cardinality(p_dependent_ids),0)>0)
       and (v_age<v_min_age or v_age>v_max_age) then
      raise exception 'EVENT_AGE_RESTRICTION';
    end if;
    if v_gender not in ('عمومی','خانوادگی') then
      raise exception 'EVENT_GENDER_VERIFICATION_NOT_SUPPORTED';
    end if;
  end if;

  if coalesce(cardinality(p_dependent_ids),0)>0 then
    if v_mode not in ('کودک با والد','کودک بدون والد با تحویل امن','خانوادگی','نوجوان و بزرگسال') then
      raise exception 'EVENT_DEPENDENT_BOOKING_NOT_SUPPORTED';
    end if;
    if v_gender not in ('عمومی','خانوادگی') then
      raise exception 'DEPENDENT_GENDER_VERIFICATION_NOT_SUPPORTED';
    end if;
    if v_mode='کودک با والد' and not p_include_self then
      raise exception 'GUARDIAN_MUST_ATTEND';
    end if;
    if v_mode='کودک بدون والد با تحویل امن' and p_include_self then
      raise exception 'GUARDIAN_MUST_NOT_BE_A_PARTICIPANT_IN_UNACCOMPANIED_MODE';
    end if;
    for v_dep in
      select d.id,d.age,d.birth_date
      from public.dependents d
      where d.id=any(coalesce(p_dependent_ids,'{}'::uuid[]))
        and d.guardian_user_id=v_uid
      for update
    loop
      v_age:=coalesce(v_dep.age,extract(year from age(current_date,v_dep.birth_date))::integer);
      if v_age is null or v_age<v_min_age or v_age>v_max_age then
        raise exception 'DEPENDENT_AGE_RESTRICTION';
      end if;
      if v_mode='کودک بدون والد با تحویل امن' and not exists(
        select 1 from public.dependent_pickup_people pp
        where pp.dependent_id=v_dep.id and pp.guardian_user_id=v_uid and pp.active=true
      ) then raise exception 'DEPENDENT_PICKUP_CONTACT_REQUIRED'; end if;
    end loop;
    if (select count(*) from public.dependents d
        where d.id=any(coalesce(p_dependent_ids,'{}'::uuid[])) and d.guardian_user_id=v_uid)
       <> cardinality(p_dependent_ids) then
      raise exception 'DEPENDENT_NOT_FOUND_OR_FORBIDDEN';
    end if;
  end if;

  v_seats:=(case when p_include_self then 1 else 0 end)+coalesce(cardinality(p_dependent_ids),0);
  if coalesce(v_event.capacity,0)<1 then raise exception 'INVALID_EVENT_CAPACITY'; end if;
  select status,seat_count,payment_status,amount
    into v_existing_status,v_existing_seat_count,v_existing_payment_status,v_existing_amount
  from public.reservations
  where user_id=v_uid and event_id=p_event_id for update;

  if v_existing_status='confirmed' then
    select id into v_reservation_id from public.reservations
    where user_id=v_uid and event_id=p_event_id;
    return jsonb_build_object(
      'status','confirmed','reservation_id',v_reservation_id,
      'seat_count',coalesce(v_existing_seat_count,1),
      'dependent_count',(select count(*)::integer from public.reservation_dependents_v17
        where reservation_id=v_reservation_id and guardian_user_id=v_uid),
      'payment_status',coalesce(v_existing_payment_status,'not_required'),
      'amount',coalesce(v_existing_amount,0)
    );
  end if;
  if v_existing_status in ('reserved','waitlist')
     and coalesce(cardinality(p_dependent_ids),0)=0
     and exists(select 1 from public.reservation_dependents_v17 rd
       join public.reservations r on r.id=rd.reservation_id
       where r.user_id=v_uid and r.event_id=p_event_id and rd.guardian_user_id=v_uid) then
    select id into v_reservation_id from public.reservations
    where user_id=v_uid and event_id=p_event_id;
    return jsonb_build_object(
      'status',v_existing_status,'reservation_id',v_reservation_id,
      'seat_count',coalesce(v_existing_seat_count,1),
      'dependent_count',(select count(*)::integer from public.reservation_dependents_v17
        where reservation_id=v_reservation_id and guardian_user_id=v_uid),
      'payment_status',coalesce(v_existing_payment_status,'not_required'),
      'amount',coalesce(v_existing_amount,0)
    );
  end if;

  select coalesce(sum(coalesce(r.seat_count,1)),0)::integer into v_reserved
  from public.reservations r
  where r.event_id=p_event_id and r.status in ('reserved','confirmed')
    and r.user_id<>v_uid;

  if p_waitlist_only or v_reserved+v_seats>coalesce(v_event.capacity,0) then
    v_status:='waitlist';
  else
    v_status:='reserved';
  end if;

  insert into public.reservations(
    user_id,event_id,status,payment_status,amount,participant_user_id,dependent_id,seat_count
  ) values (
    v_uid,p_event_id,v_status,'not_required',0,
    case when p_include_self then v_uid else null end,null,v_seats
  )
  on conflict(user_id,event_id) do update set
    status=excluded.status,
    payment_status=case when reservations.payment_status='paid' then 'paid' else 'not_required' end,
    amount=case when reservations.payment_status='paid' then reservations.amount else 0 end,
    participant_user_id=excluded.participant_user_id,dependent_id=null,seat_count=excluded.seat_count
  returning id into v_reservation_id;

  delete from public.reservation_dependents_v17
  where reservation_id=v_reservation_id and guardian_user_id=v_uid;
  insert into public.reservation_dependents_v17(reservation_id,dependent_id,guardian_user_id)
  select v_reservation_id,d.id,v_uid
  from public.dependents d
  where d.id=any(coalesce(p_dependent_ids,'{}'::uuid[])) and d.guardian_user_id=v_uid;

  select payment_status,amount into v_existing_payment_status,v_existing_amount
  from public.reservations where id=v_reservation_id;

  update public.patogh_events e set
    reserved_count=(select coalesce(sum(coalesce(r.seat_count,1)),0)::integer
      from public.reservations r where r.event_id=p_event_id and r.status in ('reserved','confirmed')),
    lifecycle_status=case
      when coalesce(v_event.capacity,0)>0
       and (select coalesce(sum(coalesce(r.seat_count,1)),0) from public.reservations r
            where r.event_id=p_event_id and r.status in ('reserved','confirmed'))>=v_event.capacity
       and e.lifecycle_status='booking_open' then 'full'
      when coalesce(v_event.capacity,0)>0
       and (select coalesce(sum(coalesce(r.seat_count,1)),0) from public.reservations r
            where r.event_id=p_event_id and r.status in ('reserved','confirmed'))<v_event.capacity
       and e.lifecycle_status='full' then 'booking_open'
      else e.lifecycle_status end
  where e.id=p_event_id;

  insert into public.notifications(user_id,title,body,data)
  values(v_uid,'رزرو گروهی ثبت شد',
    'رزرو رویداد با '||v_seats::text||' شرکت‌کننده ثبت شد.',
    jsonb_build_object('type','reservation','event_id',p_event_id,'reservation_id',v_reservation_id,'seat_count',v_seats))
  on conflict do nothing;

  return jsonb_build_object(
    'status',v_status,'reservation_id',v_reservation_id,'seat_count',v_seats,
    'dependent_count',coalesce(cardinality(p_dependent_ids),0),
    'payment_status',coalesce(v_existing_payment_status,'not_required'),
    'amount',coalesce(v_existing_amount,0)
  );
end;
$$;

create or replace function public.reserve_event(p_event_id text,p_waitlist_only boolean default false)
returns jsonb
language sql
security definer
set search_path=pg_catalog,public
as $$
  select public.reserve_event_with_dependents_v17(p_event_id,true,'{}'::uuid[],p_waitlist_only);
$$;
revoke all on function public.reserve_event_with_dependents_v17(text,boolean,uuid[],boolean) from public,anon;
grant execute on function public.reserve_event_with_dependents_v17(text,boolean,uuid[],boolean) to authenticated;
revoke all on function public.reserve_event(text,boolean) from public,anon;
grant execute on function public.reserve_event(text,boolean) to authenticated;

create or replace function public.list_my_reservation_dependents_v17(p_event_id text)
returns jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',d.id,'name',d.name,'age',coalesce(d.age,extract(year from age(current_date,d.birth_date))::integer),
    'relation',d.relation
  ) order by d.name),'[]'::jsonb)
  from public.reservation_dependents_v17 rd
  join public.reservations r on r.id=rd.reservation_id
  join public.dependents d on d.id=rd.dependent_id
  where r.event_id=p_event_id and r.user_id=auth.uid() and rd.guardian_user_id=auth.uid()
    and r.status in ('reserved','confirmed','waitlist');
$$;
revoke all on function public.list_my_reservation_dependents_v17(text) from public,anon;
grant execute on function public.list_my_reservation_dependents_v17(text) to authenticated;

-- Capacity must count seats, not only guardian reservation rows.
create or replace function public.sync_event_reservation_capacity_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_event_id text;
  v_count integer;
  v_capacity integer;
  v_event_mode text;
begin
  if tg_op='DELETE' then v_event_id:=old.event_id; else v_event_id:=new.event_id; end if;
  select capacity,event_mode into v_capacity,v_event_mode
  from public.patogh_events where id=v_event_id for update;
  select coalesce(sum(coalesce(r.seat_count,1)),0)::integer into v_count
  from public.reservations r
  where r.event_id=v_event_id and r.status in ('reserved','confirmed');
  if v_event_mode='conference' then
    v_count:=v_count+(select count(*)::integer from public.conference_registrations cr
      where cr.event_id=v_event_id and cr.registration_status='active');
  end if;
  update public.patogh_events set reserved_count=v_count,
    lifecycle_status=case
      when coalesce(v_capacity,0)>0 and v_count>=v_capacity and lifecycle_status='booking_open' then 'full'
      when coalesce(v_capacity,0)>0 and v_count<v_capacity and lifecycle_status='full' then 'booking_open'
      else lifecycle_status end
  where id=v_event_id;
  if tg_op='DELETE' then return old; else return new; end if;
end;
$$;
revoke all on function public.sync_event_reservation_capacity_v14() from public,anon,authenticated;
drop trigger if exists trg_sync_event_reservation_capacity_v14 on public.reservations;
create trigger trg_sync_event_reservation_capacity_v14
after insert or update of status,event_id,seat_count or delete on public.reservations
for each row execute function public.sync_event_reservation_capacity_v14();

update public.patogh_events e set reserved_count=(
  select coalesce(sum(coalesce(r.seat_count,1)),0)::integer
  from public.reservations r where r.event_id=e.id and r.status in ('reserved','confirmed')
)+case when e.event_mode='conference' then (
  select count(*)::integer from public.conference_registrations cr
  where cr.event_id=e.id and cr.registration_status='active'
) else 0 end;

-- Operational rosters show each dependent separately while retaining one
-- guardian-owned reservation/check-in record. Only owners and operational
-- manager/coordinator/check-in assignments receive pickup contact details.
create or replace function public.get_my_role_operations_v14(p_role text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_user uuid:=auth.uid();
  v_events jsonb;
  v_event_count integer;
  v_reservation_count integer;
  v_waitlist_count integer;
  v_checked_in_count integer;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role not in ('venue','coordinator','organizer','admin') then raise exception 'INVALID_ROLE'; end if;
  if p_role='admin' then
    if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  elsif not exists(select 1 from public.user_roles ur
    where ur.user_id=v_user and ur.role=p_role and ur.status='active') then
    raise exception 'ACTIVE_ROLE_REQUIRED';
  end if;

  with owned_events as (
    select e.* from public.patogh_events e
    where public.is_admin()
      or (p_role='venue' and (
        e.host_id=v_user or exists(select 1 from public.venues v
          where v.id=e.venue_id and v.owner_id=v_user)
      ))
      or (p_role='organizer' and (
        e.host_id=v_user or exists(select 1 from public.organizers o
          where o.id=e.organizer_id and o.owner_id=v_user)
      ))
      or (p_role='coordinator' and (
        exists(select 1 from public.coordinators c
          where c.id=e.coordinator_id and c.user_id=v_user)
        or exists(select 1 from public.event_staff s
          where s.event_id=e.id and s.user_id=v_user
            and s.staff_role in ('manager','coordinator','checkin_only'))
      ))
  ), event_rows as (
    select
      e.id,e.title,e.date_label,e.time_label,e.area,e.capacity,
      e.lifecycle_status,e.approval_status,e.published,e.event_mode,
      case when p_role='coordinator' then coalesce((
        select jsonb_agg(distinct st.staff_role)
        from public.event_staff st where st.event_id=e.id and st.user_id=v_user
      ),'[]'::jsonb) else '[]'::jsonb end as my_staff_roles,
      (p_role='coordinator' and exists(
        select 1 from public.coordinators c where c.id=e.coordinator_id and c.user_id=v_user
      )) as direct_coordinator,
      coalesce(a.reservation_count,0) as reservation_count,
      coalesce(a.waitlist_count,0) as waitlist_count,
      coalesce(a.checked_in_count,0) as checked_in_count,
      coalesce(a.attendees,'[]'::jsonb) as attendees
    from owned_events e
    left join lateral (
      with reservation_rows as (
        select r.*,coalesce(p.name,'سرپرست') as guardian_name,
          coalesce(ci.checked_in,false) as checked_in,ci.checked_at
        from public.reservations r
        left join public.profiles p on p.id=r.user_id
        left join public.event_checkins_v14 ci on ci.reservation_id=r.id
        where r.event_id=e.id and r.status in ('reserved','confirmed','waitlist')
      ), attendees as (
        -- The account holder is a participant only when explicitly included,
        -- or for legacy self-reservations created before V17.
        select
          'reservation'::text as registration_type,
          rr.id as reservation_id,
          null::uuid as registration_id,
          null::text as registration_code,
          rr.guardian_name as attendee_name,
          'self'::text as participant_kind,
          null::text as guardian_name,
          '[]'::jsonb as pickup_contacts,
          rr.status,rr.payment_status,rr.checked_in,rr.checked_at as checked_in_at,
          null::text as ticket_title,rr.created_at,1::integer as seat_units
        from reservation_rows rr
        where rr.participant_user_id is not null
          or (rr.dependent_id is null and not exists(
            select 1 from public.reservation_dependents_v17 rd
            where rd.reservation_id=rr.id
          ))

        union all

        -- Legacy single-dependent reservation rows.
        select
          'reservation'::text,rr.id,null::uuid,null::text,
          d.name,'dependent'::text,rr.guardian_name,
          (select coalesce(jsonb_agg(jsonb_build_object(
            'name',pp.name,'relation',pp.relation,'phone',pp.phone
          ) order by pp.created_at),'[]'::jsonb)
           from public.dependent_pickup_people pp
           where pp.dependent_id=d.id and pp.guardian_user_id=rr.user_id and pp.active=true),
          rr.status,rr.payment_status,rr.checked_in,rr.checked_at,null::text,
          rr.created_at,1::integer
        from reservation_rows rr
        join public.dependents d on d.id=rr.dependent_id

        union all

        -- V17 group reservations: one attendee row per dependent.
        select
          'reservation'::text,rr.id,null::uuid,null::text,
          d.name,'dependent'::text,rr.guardian_name,
          (select coalesce(jsonb_agg(jsonb_build_object(
            'name',pp.name,'relation',pp.relation,'phone',pp.phone
          ) order by pp.created_at),'[]'::jsonb)
           from public.dependent_pickup_people pp
           where pp.dependent_id=d.id and pp.guardian_user_id=rr.user_id and pp.active=true),
          rr.status,rr.payment_status,rr.checked_in,rr.checked_at,null::text,
          rr.created_at,1::integer
        from reservation_rows rr
        join public.reservation_dependents_v17 rd
          on rd.reservation_id=rr.id and rd.guardian_user_id=rr.user_id
        join public.dependents d on d.id=rd.dependent_id

        union all

        -- Conference attendees retain their separate ticket/check-in path.
        select
          'conference'::text,null::uuid,cr.id,cr.registration_code,
          coalesce(p.name,'شرکت‌کننده'),'conference'::text,null::text,'[]'::jsonb,
          cr.registration_status,
          case when coalesce(t.price,0)=0 then 'not_required' else 'pending' end,
          (cr.checked_in_at is not null),cr.checked_in_at,t.title,cr.created_at,1::integer
        from public.conference_registrations cr
        left join public.profiles p on p.id=cr.user_id
        left join public.conference_ticket_tiers t on t.id=cr.ticket_tier_id
        where cr.event_id=e.id and cr.registration_status in ('active','waitlisted')
      )
      select
        coalesce(sum(seat_units) filter(where status in ('reserved','confirmed','active')),0)::integer as reservation_count,
        coalesce(sum(seat_units) filter(where status in ('waitlist','waitlisted')),0)::integer as waitlist_count,
        coalesce(sum(seat_units) filter(where checked_in),0)::integer as checked_in_count,
        coalesce(jsonb_agg(jsonb_build_object(
          'registration_type',registration_type,
          'reservation_id',reservation_id,
          'registration_id',registration_id,
          'registration_code',registration_code,
          'attendee_name',attendee_name,
          'participant_kind',participant_kind,
          'guardian_name',guardian_name,
          'pickup_contacts',pickup_contacts,
          'status',status,
          'payment_status',payment_status,
          'checked_in',checked_in,
          'checked_in_at',checked_in_at,
          'ticket_title',ticket_title
        ) order by created_at),'[]'::jsonb) as attendees
      from attendees
    ) a on true
  )
  select
    coalesce(jsonb_agg(to_jsonb(event_rows) order by date_label desc),'[]'::jsonb),
    count(*)::integer,
    coalesce(sum(reservation_count),0)::integer,
    coalesce(sum(waitlist_count),0)::integer,
    coalesce(sum(checked_in_count),0)::integer
  into v_events,v_event_count,v_reservation_count,v_waitlist_count,v_checked_in_count
  from event_rows;

  return jsonb_build_object(
    'role',p_role,'events',v_events,
    'metrics',jsonb_build_object(
      'event_count',v_event_count,
      'reservation_count',v_reservation_count,
      'waitlist_count',v_waitlist_count,
      'checked_in_count',v_checked_in_count
    ),
    'generated_at',now()
  );
end;
$$;
revoke all on function public.get_my_role_operations_v14(text) from public,anon;
grant execute on function public.get_my_role_operations_v14(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 5) Lifecycle and privacy guards for public pricing, preorders and conferences.
-- ---------------------------------------------------------------------------
create or replace function public.list_public_event_pricing_v15(p_event_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_event public.patogh_events%rowtype;
  v_offer public.pricing_offers_v15%rowtype;
  v_assessment public.pricing_assessments_v15%rowtype;
  v_discounts jsonb;
begin
  select * into v_event from public.patogh_events e
  where e.id=p_event_id and e.published=true
    and e.lifecycle_status in ('published','booking_open','full')
    and coalesce(e.visibility,'public') in ('public','sponsored')
    and coalesce(e.access_type,'public') in ('public','sponsored')
    and coalesce(e.event_mode,'community') not in ('private_family','private');
  if not found then raise exception 'PUBLIC_EVENT_NOT_FOUND'; end if;

  select * into v_offer from public.pricing_offers_v15 o
  where o.subject_type='event' and o.subject_id=p_event_id
    and o.participant_visible=true and o.status='active'
  order by o.updated_at desc limit 1;
  if found then
    select * into v_assessment from public.pricing_assessments_v15 a
    where a.offer_id=v_offer.id and a.admin_decision<>'unreviewed';
    select coalesce(jsonb_agg(jsonb_build_object(
      'code',d.code,'discount_type',d.discount_type,'discount_value',d.discount_value,
      'min_purchase',d.min_purchase,'min_quantity',d.min_quantity,
      'starts_at',d.starts_at,'ends_at',d.ends_at
    ) order by d.created_at desc),'[]'::jsonb) into v_discounts
    from public.pricing_discount_rules_v15 d
    where d.offer_id=v_offer.id and d.active=true and (d.public_code=true or d.code is null)
      and (d.starts_at is null or d.starts_at<=now())
      and (d.ends_at is null or d.ends_at>now());
    return jsonb_build_object(
      'event_id',p_event_id,'title',v_offer.title,'price_basis',v_offer.price_basis,
      'price_unit',v_offer.price_unit,'price_amount',v_offer.price_amount,
      'min_price',v_offer.min_price,'max_price',v_offer.max_price,
      'currency_code',v_offer.currency_code,'amount_currency_unit',v_offer.amount_currency_unit,
      'included_items',v_offer.included_items,'mandatory_fees',v_offer.mandatory_fees,
      'official_tariff_issuer',v_offer.official_tariff_issuer,
      'official_tariff_reference',v_offer.official_tariff_reference,
      'official_tariff_effective_at',v_offer.official_tariff_effective_at,
      'public_note',v_offer.public_note,
      'market_assessment',case when v_assessment.id is null then null else jsonb_build_object(
        'market_position',v_assessment.market_position,'sample_count',v_assessment.sample_count,
        'benchmark_scope',v_assessment.benchmark_scope,'p25',v_assessment.p25,
        'median_amount',v_assessment.median_amount,'p75',v_assessment.p75,
        'delta_percent',v_assessment.delta_percent,'confidence',v_assessment.confidence,
        'admin_decision',v_assessment.admin_decision,'public_note',v_assessment.public_note,
        'reviewed_at',v_assessment.reviewed_at
      ) end,
      'public_discounts',v_discounts,
      'checkout_enabled',(v_offer.price_amount=0 and jsonb_array_length(v_offer.mandatory_fees)=0),
      'payment_note',case when v_offer.price_amount>0
        then 'نمایش تعرفه؛ پرداخت این نوع خدمت هنوز فعال نشده است.'
        when jsonb_array_length(v_offer.mandatory_fees)>0
        then 'هزینه‌های الزامی ثبت شده‌اند؛ رزرو تا فعال‌شدن تسویه غیرفعال است.'
        else '' end
    );
  end if;
  return jsonb_build_object(
    'event_id',p_event_id,'title',v_event.title,
    'price_basis',case when coalesce(v_event.price,0)=0 then 'free' else 'self_set' end,
    'price_unit','per_person','price_amount',coalesce(v_event.price,0),
    'legacy_discount_percent',case when v_event.discounted then coalesce(v_event.discount_percent,0) else 0 end,
    'included_items','[]'::jsonb,'mandatory_fees','[]'::jsonb,'market_assessment',null,
    'public_discounts','[]'::jsonb,'checkout_enabled',coalesce(v_event.price,0)=0,
    'coordination_disclosure',(select c.participant_disclosure from public.coordinator_compensations_v15 c
      where c.event_id=p_event_id and c.status='accepted' order by c.updated_at desc limit 1),
    'payment_note',case when coalesce(v_event.price,0)>0
      then 'پرداخت این رویداد تا تأیید درگاه فعال نیست.' else '' end
  );
end;
$$;

create or replace function public.list_public_event_venue_menu_pricing_v15(p_event_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_venue uuid; v_rows jsonb;
begin
  select venue_id into v_venue from public.patogh_events
  where id=p_event_id and published=true
    and lifecycle_status in ('published','booking_open','full')
    and coalesce(visibility,'public') in ('public','sponsored')
    and coalesce(access_type,'public') in ('public','sponsored')
    and coalesce(event_mode,'community') not in ('private_family','private');
  if v_venue is null then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,'title',m.title,'description',coalesce(m.description,''),'price',m.price,
    'stock_limit',m.stock_limit,'preparation_minutes',m.preparation_minutes,
    'market_assessment',case when a.id is null then null else jsonb_build_object(
      'market_position',a.market_position,'sample_count',a.sample_count,
      'median_amount',a.median_amount,'p25',a.p25,'p75',a.p75,
      'confidence',a.confidence,'admin_decision',a.admin_decision,
      'public_note',a.public_note,'reviewed_at',a.reviewed_at
    ) end
  ) order by m.created_at desc),'[]'::jsonb) into v_rows
  from public.venue_menu_items m
  left join public.pricing_offers_v15 o on o.subject_type='venue_menu_item'
    and o.subject_id=m.id::text and o.status='active' and o.participant_visible=true
  left join public.pricing_assessments_v15 a on a.offer_id=o.id and a.admin_decision<>'unreviewed'
  where m.venue_id=v_venue and m.active=true and (m.stock_limit is null or m.stock_limit>0);
  return v_rows;
end;
$$;

create or replace function public.list_public_conference_ticket_pricing_v15(p_event_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_result jsonb;
begin
  if not exists(
    select 1 from public.patogh_events e
    where e.id=p_event_id and e.event_mode='conference' and e.published=true
      and e.lifecycle_status in ('published','booking_open','full')
      and coalesce(e.visibility,'public') in ('public','sponsored')
      and coalesce(e.access_type,'public') in ('public','sponsored')
  ) then raise exception 'PUBLIC_CONFERENCE_NOT_FOUND'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',t.id,'title',t.title,'price',t.price,'capacity',t.capacity,'benefits',t.benefits,
    'market_assessment',case when a.id is null then null else jsonb_build_object(
      'market_position',a.market_position,'sample_count',a.sample_count,
      'median_amount',a.median_amount,'p25',a.p25,'p75',a.p75,
      'confidence',a.confidence,'admin_decision',a.admin_decision,
      'public_note',a.public_note,'reviewed_at',a.reviewed_at
    ) end,
    'public_discounts',(select coalesce(jsonb_agg(jsonb_build_object(
      'code',d.code,'discount_type',d.discount_type,'discount_value',d.discount_value
    )),'[]'::jsonb)
      from public.pricing_discount_rules_v15 d where d.offer_id=o.id and d.active=true
        and d.public_code=true and (d.starts_at is null or d.starts_at<=now())
        and (d.ends_at is null or d.ends_at>now())),
    'checkout_enabled',t.price=0
  ) order by t.price,t.title),'[]'::jsonb) into v_result
  from public.conference_ticket_tiers t
  left join public.pricing_offers_v15 o on o.subject_type='conference_ticket'
    and o.subject_id=t.id::text and o.status='active' and o.participant_visible=true
  left join public.pricing_assessments_v15 a on a.offer_id=o.id and a.admin_decision<>'unreviewed'
  where t.event_id=p_event_id and t.active=true;
  return v_result;
end;
$$;

-- Preorders are allowed only while the public event is still accepting bookings.
create or replace function public.create_event_preorder_v14(
  p_event_id text,p_reservation_id uuid,p_items jsonb,
  p_participant_user_id uuid default null,p_payment_method text default 'cash_at_venue'
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_event public.patogh_events%rowtype;
  v_res public.reservations%rowtype;
  v_order uuid;
  v_total bigint:=0;
  v_item jsonb;
  v_menu public.venue_menu_items%rowtype;
  v_qty integer;
  v_unit bigint;
  v_existing uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_payment_method is null or p_payment_method not in ('cash_at_venue','online') then
    raise exception 'INVALID_PREORDER_PAYMENT_METHOD';
  end if;
  if p_payment_method='online' then raise exception 'ONLINE_MENU_PAYMENT_NOT_CONFIGURED'; end if;
  if p_items is null or jsonb_typeof(p_items)<>'array'
     or jsonb_array_length(p_items)=0 or jsonb_array_length(p_items)>30 then
    raise exception 'INVALID_PREORDER_ITEMS';
  end if;
  select * into v_event from public.patogh_events
  where id=p_event_id and published=true and venue_id is not null
    and lifecycle_status in ('booking_open','full')
    and coalesce(visibility,'public') in ('public','sponsored')
    and coalesce(access_type,'public') in ('public','sponsored')
    and coalesce(event_mode,'community') not in ('private_family','private')
  for update;
  if not found then raise exception 'EVENT_NOT_OPEN_FOR_PREORDER'; end if;
  if not exists(
    select 1 from public.venues v
    left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
    where v.id=v_event.venue_id and v.is_active=true and v.approved=true
      and coalesce(((coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb))->>'food_menu')::boolean,false)
  ) then raise exception 'VENUE_MENU_NOT_SUPPORTED'; end if;

  select * into v_res from public.reservations
  where id=p_reservation_id and event_id=p_event_id and user_id=v_uid
    and status in ('reserved','confirmed')
    and payment_status in ('paid','not_required')
  for update;
  if not found then raise exception 'VALID_PAID_RESERVATION_REQUIRED'; end if;
  if p_participant_user_id is not null and p_participant_user_id<>v_uid then
    raise exception 'PARTICIPANT_MISMATCH';
  end if;

  perform pg_advisory_xact_lock(hashtext(p_reservation_id::text)::bigint);
  select id into v_existing from public.event_orders
  where reservation_id=p_reservation_id and buyer_user_id=v_uid
    and status not in ('cancelled','refunded') order by created_at desc limit 1;
  if v_existing is not null then
    select total_amount into v_total from public.event_orders where id=v_existing;
    return jsonb_build_object('order_id',v_existing,'event_id',p_event_id,
      'reservation_id',p_reservation_id,'total_amount',v_total,
      'status','existing','payment_status','unpaid','payment_method',p_payment_method);
  end if;

  insert into public.event_orders(event_id,reservation_id,buyer_user_id,participant_user_id,total_amount,status,payment_status,payment_method)
  values(p_event_id,p_reservation_id,v_uid,v_uid,0,'pending','unpaid',p_payment_method)
  returning id into v_order;

  for v_item in select value from jsonb_array_elements(p_items) loop
    if coalesce((v_item->>'quantity')::integer,0) not between 1 and 20 then
      raise exception 'INVALID_PREORDER_QUANTITY';
    end if;
    v_qty:=(v_item->>'quantity')::integer;
    select * into v_menu from public.venue_menu_items
    where id=(v_item->>'menu_item_id')::uuid and venue_id=v_event.venue_id and active=true
    for update;
    if not found then raise exception 'MENU_ITEM_UNAVAILABLE'; end if;
    if v_menu.stock_limit is not null and v_menu.stock_limit<v_qty then
      raise exception 'MENU_ITEM_STOCK_LIMIT';
    end if;
    v_unit:=v_menu.price;
    v_total:=v_total+(v_unit*v_qty);
    if v_total>1000000000000 then raise exception 'PREORDER_AMOUNT_LIMIT'; end if;
    insert into public.event_order_items(order_id,menu_item_id,quantity,unit_price,note)
    values(v_order,v_menu.id,v_qty,v_unit,left(coalesce(v_item->>'note',''),500));
    if v_menu.stock_limit is not null then
      update public.venue_menu_items set stock_limit=stock_limit-v_qty where id=v_menu.id;
    end if;
  end loop;
  update public.event_orders set total_amount=v_total where id=v_order;
  return jsonb_build_object('order_id',v_order,'event_id',p_event_id,
    'reservation_id',p_reservation_id,'total_amount',v_total,
    'status','pending','payment_status','unpaid','payment_method',p_payment_method,
    'payment_notice','ONLINE_MENU_PAYMENT_NOT_CONFIGURED');
end;
$$;

revoke all on function public.list_public_event_pricing_v15(text) from public;
grant execute on function public.list_public_event_pricing_v15(text) to anon,authenticated;
revoke all on function public.list_public_event_venue_menu_pricing_v15(text) from public;
grant execute on function public.list_public_event_venue_menu_pricing_v15(text) to anon,authenticated;
revoke all on function public.list_public_conference_ticket_pricing_v15(text) from public;
grant execute on function public.list_public_conference_ticket_pricing_v15(text) to anon,authenticated;
revoke all on function public.create_event_preorder_v14(text,uuid,jsonb,uuid,text) from public,anon;
grant execute on function public.create_event_preorder_v14(text,uuid,jsonb,uuid,text) to authenticated;

-- Conference payment-required responses must never bypass lifecycle/registration checks.
alter function public.register_conference_v14(text,uuid)
  rename to register_conference_v14_legacy_v17;
revoke all on function public.register_conference_v14_legacy_v17(text,uuid) from public,anon,authenticated;

create or replace function public.register_conference_v14(
  p_event_id text,p_ticket_tier_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_event public.patogh_events%rowtype;
  v_tier public.conference_ticket_tiers%rowtype;
  v_existing public.conference_registrations%rowtype;
  v_paid_amount bigint;
  v_registration_open boolean;
  v_active_count integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events e
  where e.id=p_event_id and e.event_mode='conference' and e.published=true
  for update;
  if not found then raise exception 'CONFERENCE_NOT_AVAILABLE'; end if;
  select * into v_existing from public.conference_registrations
  where event_id=p_event_id and user_id=v_uid
    and registration_status in ('active','waitlisted')
  order by created_at desc limit 1;
  if found then
    return jsonb_build_object(
      'status',case when v_existing.registration_status='active' then 'already_registered' else 'already_waitlisted' end,
      'registration_id',v_existing.id,
      'registration_code',v_existing.registration_code,
      'checked_in_at',v_existing.checked_in_at
    );
  end if;
  if v_event.lifecycle_status<>'booking_open'
     or coalesce(v_event.visibility,'public') not in ('public','sponsored')
     or coalesce(v_event.access_type,'public') not in ('public','sponsored') then
    raise exception 'CONFERENCE_REGISTRATION_CLOSED';
  end if;
  select registration_open into v_registration_open
  from public.conference_details where event_id=p_event_id;
  if not found or not coalesce(v_registration_open,false) then
    raise exception 'CONFERENCE_REGISTRATION_CLOSED';
  end if;
  select
    (select count(*)::integer from public.conference_registrations cr
      where cr.event_id=p_event_id and cr.registration_status='active')
    +
    (select count(*)::integer from public.reservations r
      where r.event_id=p_event_id and r.status in ('reserved','confirmed'))
  into v_active_count;
  if coalesce(v_event.capacity,0)>0 and v_active_count>=v_event.capacity then
    raise exception 'CONFERENCE_CAPACITY_FULL';
  end if;

  if coalesce(v_event.price,0)>0 then
    return jsonb_build_object('status','payment_required','amount',v_event.price,
      'message','CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED');
  end if;
  if p_ticket_tier_id is not null then
    select * into v_tier from public.conference_ticket_tiers t
    where t.id=p_ticket_tier_id and t.event_id=p_event_id and t.active=true;
    if not found then raise exception 'CONFERENCE_TICKET_NOT_AVAILABLE'; end if;
    if v_tier.price>0 then
      return jsonb_build_object('status','payment_required','amount',v_tier.price,
        'message','CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED');
    end if;
  else
    select * into v_tier from public.conference_ticket_tiers t
    where t.event_id=p_event_id and t.active=true and t.price=0 order by t.title limit 1;
    if not found then
      select min(t.price) into v_paid_amount from public.conference_ticket_tiers t
      where t.event_id=p_event_id and t.active=true and t.price>0;
      if v_paid_amount is not null then
        return jsonb_build_object('status','payment_required','amount',v_paid_amount,
          'message','CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED');
      end if;
    end if;
  end if;
  return public.register_conference_v14_legacy_v17(p_event_id,p_ticket_tier_id);
end;
$$;
revoke all on function public.register_conference_v14(text,uuid) from public,anon;
grant execute on function public.register_conference_v14(text,uuid) to authenticated;

-- Event chat permissions must match active role and active assignment.
create or replace function public.can_access_chat_room_v12(
  p_room_id text,p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select p_user_id is not null and (
    exists(select 1 from public.user_roles ur
      where ur.user_id=p_user_id and ur.role='admin' and ur.status='active')
    or p_room_id=('support:'||p_user_id::text)
    or exists(select 1 from public.reservations r
      where r.user_id=p_user_id and r.event_id=p_room_id
        and r.status in ('reserved','confirmed')
        and r.payment_status in ('not_required','paid'))
    or exists(
      select 1 from public.patogh_events e
      left join public.organizers o on o.id=e.organizer_id
      left join public.coordinators c on c.id=e.coordinator_id
      left join public.venues v on v.id=e.venue_id
      where e.id=p_room_id and (
        (e.host_id=p_user_id and exists(select 1 from public.user_roles ur
          where ur.user_id=p_user_id and ur.status='active' and ur.role in ('venue','organizer')))
        or (o.owner_id=p_user_id and exists(select 1 from public.user_roles ur
          where ur.user_id=p_user_id and ur.role='organizer' and ur.status='active'))
        or (c.user_id=p_user_id and exists(select 1 from public.user_roles ur
          where ur.user_id=p_user_id and ur.role='coordinator' and ur.status='active'))
        or (v.owner_id=p_user_id and exists(select 1 from public.user_roles ur
          where ur.user_id=p_user_id and ur.role='venue' and ur.status='active'))
      )
    )
    or exists(
      select 1 from public.event_staff s
      join public.user_roles ur on ur.user_id=s.user_id
        and ur.role='coordinator' and ur.status='active'
      where s.event_id=p_room_id and s.user_id=p_user_id
        and s.staff_role in ('manager','coordinator')
    )
    or exists(select 1 from public.community_members cm
      where cm.community_id::text=p_room_id and cm.user_id=p_user_id)
  );
$$;
revoke all on function public.can_access_chat_room_v12(text,uuid) from public,anon;
grant execute on function public.can_access_chat_room_v12(text,uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 6) Complete moderation of cross-role reviews, including an appeal path.
-- ---------------------------------------------------------------------------
alter table public.role_review_flags_v16
  add column if not exists status text not null default 'open',
  add column if not exists reviewed_by uuid references auth.users(id),
  add column if not exists reviewed_at timestamptz,
  add column if not exists admin_note text not null default '';

alter table public.role_review_flags_v16
  drop constraint if exists role_review_flags_v16_status_check;
alter table public.role_review_flags_v16
  drop constraint if exists role_review_flags_v17_status_check;
alter table public.role_review_flags_v16
  add constraint role_review_flags_v17_status_check
  check (status in ('open','upheld','dismissed'));

create index if not exists role_review_flags_v17_open_idx
  on public.role_review_flags_v16(review_id,status,created_at desc);

create table if not exists public.role_review_moderation_history_v17 (
  id uuid primary key default gen_random_uuid(),
  review_id uuid not null references public.role_reviews_v16(id) on delete cascade,
  actor_user_id uuid not null references auth.users(id),
  decision text not null check (decision in ('hide','restore')),
  note text not null,
  previous_visibility text not null,
  new_visibility text not null,
  created_at timestamptz not null default now()
);
alter table public.role_review_moderation_history_v17 enable row level security;
revoke all on public.role_review_moderation_history_v17 from public,anon,authenticated;

create table if not exists public.role_review_appeals_v17 (
  id uuid primary key default gen_random_uuid(),
  review_id uuid not null references public.role_reviews_v16(id) on delete cascade,
  appellant_user_id uuid not null references auth.users(id) on delete cascade,
  reason text not null,
  status text not null default 'open' check (status in ('open','approved','rejected')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  admin_note text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(review_id,appellant_user_id)
);
alter table public.role_review_appeals_v17 enable row level security;
revoke all on public.role_review_appeals_v17 from public,anon,authenticated;

create or replace function public.flag_role_review_v16(p_review_id uuid,p_reason text)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_review public.role_reviews_v16%rowtype;
  v_open_count integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(btrim(coalesce(p_reason,''))) not between 5 and 500 then
    raise exception 'INVALID_FLAG_REASON';
  end if;
  select * into v_review from public.role_reviews_v16
  where id=p_review_id and visibility_status='visible' and reviewer_user_id<>v_uid
  for update;
  if not found then raise exception 'REVIEW_NOT_FOUND_OR_SELF_REPORT'; end if;
  insert into public.role_review_flags_v16(review_id,reporter_user_id,reason)
  values(p_review_id,v_uid,btrim(p_reason))
  on conflict(review_id,reporter_user_id) do nothing;
  select count(*)::integer into v_open_count from public.role_review_flags_v16
  where review_id=p_review_id and status='open';
  if v_open_count>=3 then
    update public.role_reviews_v16 set visibility_status='under_review',updated_at=now()
    where id=p_review_id and visibility_status='visible';
  end if;
end;
$$;

create or replace function public.get_admin_role_review_queue_v17(
  p_status text default 'needs_review',p_limit integer default 100
)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_status not in ('needs_review','under_review','hidden','all') then
    raise exception 'INVALID_REVIEW_QUEUE_STATUS';
  end if;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.updated_at desc),'[]'::jsonb)
  into v_rows
  from (
    select rr.id as review_id,rr.event_id,e.title as event_title,
      rr.reviewer_user_id,coalesce(rp.name,'کاربر پاتوق') as reviewer_name,
      rr.reviewer_context_role,rr.target_user_id,coalesce(tp.name,'کاربر پاتوق') as target_name,
      rr.target_role,rr.overall_score,rr.dimensions,rr.public_comment,rr.positive_note,
      rr.improvement_note,rr.visibility_status,rr.created_at,rr.updated_at,
      (select count(*)::integer from public.role_review_flags_v16 f
       where f.review_id=rr.id and f.status='open') as open_flag_count,
      (select coalesce(jsonb_agg(jsonb_build_object('reason',f.reason,'created_at',f.created_at)
        order by f.created_at),'[]'::jsonb)
       from public.role_review_flags_v16 f where f.review_id=rr.id and f.status='open') as open_flags,
      exists(select 1 from public.role_review_appeals_v17 a
        where a.review_id=rr.id and a.status='open') as has_open_appeal,
      (select a.id from public.role_review_appeals_v17 a
        where a.review_id=rr.id and a.status='open' limit 1) as appeal_id,
      (select a.reason from public.role_review_appeals_v17 a
        where a.review_id=rr.id and a.status='open' limit 1) as appeal_reason,
      (select a.created_at from public.role_review_appeals_v17 a
        where a.review_id=rr.id and a.status='open' limit 1) as appeal_created_at
    from public.role_reviews_v16 rr
    join public.patogh_events e on e.id=rr.event_id
    left join public.profiles rp on rp.id=rr.reviewer_user_id
    left join public.profiles tp on tp.id=rr.target_user_id
    where
      (p_status='needs_review' and (
        rr.visibility_status='under_review'
        or exists(select 1 from public.role_review_flags_v16 f where f.review_id=rr.id and f.status='open')
        or exists(select 1 from public.role_review_appeals_v17 a where a.review_id=rr.id and a.status='open')
      ))
      or (p_status='under_review' and rr.visibility_status='under_review')
      or (p_status='hidden' and rr.visibility_status='hidden')
      or p_status='all'
    order by rr.updated_at desc
    limit greatest(1,least(coalesce(p_limit,100),200))
  ) q;
  return v_rows;
end;
$$;

create or replace function public.moderate_role_review_v17(
  p_review_id uuid,p_decision text,p_note text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_review public.role_reviews_v16%rowtype;
  v_new_visibility text;
  v_reporter uuid;
  v_reporters uuid[]:='{}'::uuid[];
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_decision not in ('hide','restore') then raise exception 'INVALID_MODERATION_DECISION'; end if;
  if char_length(btrim(coalesce(p_note,''))) not between 3 and 1000 then
    raise exception 'MODERATION_NOTE_REQUIRED';
  end if;
  select * into v_review from public.role_reviews_v16 where id=p_review_id for update;
  if not found then raise exception 'REVIEW_NOT_FOUND'; end if;
  v_new_visibility:=case when p_decision='hide' then 'hidden' else 'visible' end;
  update public.role_reviews_v16 set visibility_status=v_new_visibility,
    visible_after=case when p_decision='restore' then now() else visible_after end,
    updated_at=now()
  where id=p_review_id;
  select coalesce(array_agg(distinct reporter_user_id),'{}'::uuid[]) into v_reporters
  from public.role_review_flags_v16 where review_id=p_review_id and status='open';
  update public.role_review_flags_v16 set
    status=case when p_decision='hide' then 'upheld' else 'dismissed' end,
    reviewed_by=v_uid,reviewed_at=now(),admin_note=btrim(p_note)
  where review_id=p_review_id and status='open';
  insert into public.role_review_moderation_history_v17(
    review_id,actor_user_id,decision,note,previous_visibility,new_visibility
  ) values(p_review_id,v_uid,p_decision,btrim(p_note),v_review.visibility_status,v_new_visibility);
  insert into public.notifications(user_id,title,body,data)
  values(v_review.reviewer_user_id,'نتیجه بررسی بازخورد',
    case when p_decision='hide'
      then 'بازخورد ثبت‌شده پس از بررسی پاتوق از نمایش عمومی خارج شد.'
      else 'بررسی گزارش بازخورد پایان یافت و بازخورد دوباره قابل مشاهده شد.' end,
    jsonb_build_object('type','role_review_moderation','review_id',p_review_id,'decision',p_decision));
  foreach v_reporter in array v_reporters loop
    insert into public.notifications(user_id,title,body,data)
    values(v_reporter,'نتیجه گزارش بازخورد',
      'گزارشی که درباره یک بازخورد ثبت کرده بودی بررسی شد.',
      jsonb_build_object('type','role_review_report_result','review_id',p_review_id,'decision',p_decision));
  end loop;
  return jsonb_build_object('review_id',p_review_id,'decision',p_decision,'visibility_status',v_new_visibility);
end;
$$;

create or replace function public.get_role_review_moderation_history_v17(p_review_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'decision',h.decision,'note',h.note,
    'previous_visibility',h.previous_visibility,'new_visibility',h.new_visibility,
    'created_at',h.created_at,'actor_name',coalesce(p.name,'مدیر پاتوق')
  ) order by h.created_at desc),'[]'::jsonb) into v_rows
  from public.role_review_moderation_history_v17 h
  left join public.profiles p on p.id=h.actor_user_id
  where h.review_id=p_review_id;
  return v_rows;
end;
$$;

create or replace function public.list_my_authored_role_reviews_v17()
returns jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'review_id',rr.id,'event_id',rr.event_id,'event_title',e.title,
    'target_role',rr.target_role,'overall_score',rr.overall_score,
    'visibility_status',rr.visibility_status,'created_at',rr.created_at,
    'updated_at',rr.updated_at,
    'appeal_status',(select a.status from public.role_review_appeals_v17 a
      where a.review_id=rr.id and a.appellant_user_id=auth.uid())
  ) order by rr.created_at desc),'[]'::jsonb)
  from public.role_reviews_v16 rr
  join public.patogh_events e on e.id=rr.event_id
  where rr.reviewer_user_id=auth.uid();
$$;

create or replace function public.submit_role_review_appeal_v17(p_review_id uuid,p_reason text)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(btrim(coalesce(p_reason,''))) not between 10 and 1500 then
    raise exception 'INVALID_APPEAL_REASON';
  end if;
  if not exists(select 1 from public.role_reviews_v16 rr
    where rr.id=p_review_id and rr.reviewer_user_id=v_uid
      and rr.visibility_status='hidden' and rr.updated_at>=now()-interval '30 days') then
    raise exception 'REVIEW_NOT_APPEALABLE';
  end if;
  insert into public.role_review_appeals_v17(review_id,appellant_user_id,reason)
  values(p_review_id,v_uid,btrim(p_reason))
  on conflict(review_id,appellant_user_id) do update
    set reason=excluded.reason,status='open',reviewed_by=null,reviewed_at=null,
        admin_note='',updated_at=now()
    where public.role_review_appeals_v17.status='rejected';
  select id into v_id from public.role_review_appeals_v17
  where review_id=p_review_id and appellant_user_id=v_uid and status='open';
  if v_id is null then raise exception 'APPEAL_ALREADY_EXISTS_OR_CLOSED'; end if;
  insert into public.notifications(user_id,title,body,data)
  select ur.user_id,'اعتراض جدید به بازخورد',
    'یک نویسنده به تصمیم رسیدگی بازخورد اعتراض ثبت کرده است.',
    jsonb_build_object('type','role_review_appeal','review_id',p_review_id)
  from public.user_roles ur where ur.role='admin' and ur.status='active';
  return v_id;
end;
$$;

create or replace function public.resolve_role_review_appeal_v17(
  p_appeal_id uuid,p_decision text,p_note text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_appeal public.role_review_appeals_v17%rowtype;
  v_review public.role_reviews_v16%rowtype;
  v_visibility text;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_decision not in ('restore','keep_hidden') then raise exception 'INVALID_APPEAL_DECISION'; end if;
  if char_length(btrim(coalesce(p_note,''))) not between 3 and 1000 then
    raise exception 'APPEAL_DECISION_NOTE_REQUIRED';
  end if;
  select * into v_appeal from public.role_review_appeals_v17
  where id=p_appeal_id and status='open' for update;
  if not found then raise exception 'OPEN_APPEAL_NOT_FOUND'; end if;
  select * into v_review from public.role_reviews_v16
  where id=v_appeal.review_id for update;
  if not found then raise exception 'REVIEW_NOT_FOUND'; end if;
  v_visibility:=case when p_decision='restore' then 'visible' else 'hidden' end;
  update public.role_reviews_v16 set visibility_status=v_visibility,
    visible_after=case when p_decision='restore' then now() else visible_after end,
    updated_at=now() where id=v_review.id;
  update public.role_review_appeals_v17 set
    status=case when p_decision='restore' then 'approved' else 'rejected' end,
    reviewed_by=v_uid,reviewed_at=now(),admin_note=btrim(p_note),updated_at=now()
  where id=p_appeal_id;
  update public.role_review_flags_v16 set
    status=case when p_decision='restore' then 'dismissed' else 'upheld' end,
    reviewed_by=v_uid,reviewed_at=now(),admin_note=btrim(p_note)
  where review_id=v_review.id and status='open';
  insert into public.role_review_moderation_history_v17(
    review_id,actor_user_id,decision,note,previous_visibility,new_visibility
  ) values(v_review.id,v_uid,case when p_decision='restore' then 'restore' else 'hide' end,
    btrim(p_note),v_review.visibility_status,v_visibility);
  insert into public.notifications(user_id,title,body,data)
  values(v_appeal.appellant_user_id,'نتیجه اعتراض بازخورد',
    case when p_decision='restore'
      then 'اعتراض بررسی شد و بازخورد دوباره قابل مشاهده است.'
      else 'اعتراض بررسی شد و تصمیم قبلی حفظ شد.' end,
    jsonb_build_object('type','role_review_appeal_result','review_id',v_review.id,'decision',p_decision));
  return jsonb_build_object('appeal_id',p_appeal_id,'decision',p_decision,'visibility_status',v_visibility);
end;
$$;

revoke all on function public.flag_role_review_v16(uuid,text) from public,anon;
grant execute on function public.flag_role_review_v16(uuid,text) to authenticated;
revoke all on function public.get_admin_role_review_queue_v17(text,integer) from public,anon;
grant execute on function public.get_admin_role_review_queue_v17(text,integer) to authenticated;
revoke all on function public.moderate_role_review_v17(uuid,text,text) from public,anon;
grant execute on function public.moderate_role_review_v17(uuid,text,text) to authenticated;
revoke all on function public.get_role_review_moderation_history_v17(uuid) from public,anon;
grant execute on function public.get_role_review_moderation_history_v17(uuid) to authenticated;
revoke all on function public.list_my_authored_role_reviews_v17() from public,anon;
grant execute on function public.list_my_authored_role_reviews_v17() to authenticated;
revoke all on function public.submit_role_review_appeal_v17(uuid,text) from public,anon;
grant execute on function public.submit_role_review_appeal_v17(uuid,text) to authenticated;
revoke all on function public.resolve_role_review_appeal_v17(uuid,text,text) from public,anon;
grant execute on function public.resolve_role_review_appeal_v17(uuid,text,text) to authenticated;


-- Replace the original event creation guard so organizers can publish valid
-- family/child event policies; actual guardian, age and pickup checks run at reservation.
create or replace function public.create_professional_event_v14(
  p_event jsonb,
  p_policy jsonb,
  p_role text,
  p_event_mode text default 'community'
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_event_id text;
  v_organizer_id uuid;
  v_existing public.patogh_events%rowtype;
  v_inserted integer := 0;
  v_venue_id uuid;
  v_venue_space_id uuid;
  v_venue_capacity integer;
  v_venue_caps jsonb;
  v_venue_booking_mode text;
  v_space_capacity integer;
  v_space_booking_mode text;
  v_venue_count integer;
  v_profile public.venue_profiles%rowtype;
  v_title text;
  v_category_id text;
  v_area text;
  v_description text;
  v_price bigint;
  v_capacity integer;
  v_min_age integer;
  v_max_age integer;
  v_level text;
  v_gender text;
  v_attendance text;
  v_penalty bigint;
  v_event_mode text := coalesce(p_event_mode,'community');
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_event is null or jsonb_typeof(p_event)<>'object' then
    raise exception 'INVALID_EVENT_PAYLOAD';
  end if;
  if p_policy is null or jsonb_typeof(p_policy)<>'object' then
    raise exception 'INVALID_EVENT_POLICY';
  end if;
  if p_role not in ('organizer','venue','admin') then raise exception 'INVALID_ROLE'; end if;
  if v_event_mode not in ('community','conference') then raise exception 'INVALID_EVENT_MODE'; end if;

  if p_role='admin' then
    if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  elsif not exists (
    select 1 from public.user_roles
    where user_id=v_user and role=p_role and status='active'
  ) then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;

  v_event_id := nullif(trim(coalesce(p_event->>'id','')),'');
  v_title := trim(coalesce(p_event->>'title',''));
  v_category_id := nullif(trim(coalesce(p_event->>'category_id','')),'');
  v_area := trim(coalesce(p_event->>'area',''));
  v_description := trim(coalesce(p_event->>'description',''));
  v_price := coalesce(nullif(p_event->>'price','')::bigint,0);
  v_capacity := coalesce(nullif(p_event->>'capacity','')::integer,0);

  if v_event_id is null or length(v_event_id)>120 then raise exception 'INVALID_EVENT_ID'; end if;
  if length(v_title) not between 5 and 120 then raise exception 'INVALID_EVENT_TITLE'; end if;
  if v_category_id is null then raise exception 'EVENT_CATEGORY_REQUIRED'; end if;
  if length(v_area) not between 2 and 120 then raise exception 'INVALID_EVENT_AREA'; end if;
  if length(v_description) not between 20 and 2000 then raise exception 'INVALID_EVENT_DESCRIPTION'; end if;
  if length(trim(coalesce(p_event->>'date_label',''))) not between 4 and 32
     or length(trim(coalesce(p_event->>'time_label',''))) not between 4 and 16 then
    raise exception 'INVALID_EVENT_SCHEDULE';
  end if;
  if v_capacity not between 1 and 100000 then raise exception 'INVALID_EVENT_CAPACITY'; end if;
  if v_price<>0 then raise exception 'PAID_EVENTS_DISABLED_UNTIL_PAYMENT_VERIFICATION'; end if;
  if jsonb_typeof(coalesce(p_event->'tags','[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_event->'participants','[]'::jsonb))<>'array' then
    raise exception 'INVALID_EVENT_ARRAY_FIELDS';
  end if;

  v_level := coalesce(p_policy->>'geographic_level','شهری');
  v_gender := coalesce(p_policy->>'gender_policy','عمومی');
  v_attendance := coalesce(p_policy->>'attendance_mode','بزرگسال');
  v_min_age := coalesce(nullif(p_policy->>'min_age','')::integer,18);
  v_max_age := coalesce(nullif(p_policy->>'max_age','')::integer,65);
  v_penalty := coalesce(nullif(p_policy->>'no_show_penalty','')::bigint,0);

  if v_level not in ('محلی','شهری','منطقه‌ای','کشوری') then raise exception 'INVALID_GEOGRAPHIC_LEVEL'; end if;
  if v_gender not in ('عمومی','خانوادگی') then
    raise exception 'EVENT_GENDER_VERIFICATION_NOT_SUPPORTED';
  end if;
  if v_attendance not in (
    'بزرگسال','کودک با والد','کودک بدون والد با تحویل امن',
    'خانوادگی','نوجوان و بزرگسال','حرفه‌ای'
  ) then raise exception 'INVALID_ATTENDANCE_MODE'; end if;
  if v_min_age<0 or v_max_age>120 or v_min_age>v_max_age then
    raise exception 'INVALID_AGE_RANGE';
  end if;
  if v_attendance in ('کودک با والد','کودک بدون والد با تحویل امن')
     and v_max_age>17 then
    raise exception 'CHILD_EVENT_MAX_AGE_MUST_BE_UNDER_18';
  end if;
  if v_penalty<>0 then raise exception 'NO_SHOW_PENALTY_DISABLED_UNTIL_CONSENT_FLOW'; end if;

  if p_role='organizer' then
    v_organizer_id := public.ensure_organizer_entity_v14(v_user);
  elsif p_role='venue' then
    if nullif(trim(coalesce(p_event->>'venue_id','')),'') is null then
      select count(*)::integer into v_venue_count from public.venues
      where owner_id=v_user and approved=true and is_active=true;
      if v_venue_count=0 then
        perform public.ensure_venue_entity_v14(v_user);
        select count(*)::integer into v_venue_count from public.venues
        where owner_id=v_user and approved=true and is_active=true;
      end if;
      if v_venue_count>1 then raise exception 'VENUE_SELECTION_REQUIRED'; end if;
      select v.id,v.capacity,coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb),v.booking_mode
        into v_venue_id,v_venue_capacity,v_venue_caps,v_venue_booking_mode
      from public.venues v left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
      where v.owner_id=v_user and v.approved=true and v.is_active=true
      order by v.is_primary desc,v.created_at,v.id limit 1;
    else
      select v.id,v.capacity,coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb),v.booking_mode
        into v_venue_id,v_venue_capacity,v_venue_caps,v_venue_booking_mode
      from public.venues v left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
      where v.id=(p_event->>'venue_id')::uuid and v.owner_id=v_user
        and v.approved=true and v.is_active=true;
    end if;
    if v_venue_id is null then raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN'; end if;
    if coalesce((v_venue_caps->>'event_booking')::boolean,true)=false or v_venue_booking_mode='none' then
      raise exception 'VENUE_EVENT_BOOKING_NOT_SUPPORTED';
    end if;

    v_venue_space_id := nullif(trim(coalesce(p_event->>'venue_space_id','')),'')::uuid;
    if v_venue_space_id is not null then
      if coalesce((v_venue_caps->>'spaces')::boolean,true)=false then raise exception 'VENUE_SPACES_NOT_SUPPORTED'; end if;
      select capacity_max,booking_mode into v_space_capacity,v_space_booking_mode from public.venue_spaces
      where id=v_venue_space_id and venue_id=v_venue_id and is_active=true;
      if not found then raise exception 'VENUE_SPACE_NOT_FOUND_OR_FORBIDDEN'; end if;
      if v_space_booking_mode='none' then raise exception 'VENUE_SPACE_NOT_BOOKABLE'; end if;
      if v_space_capacity>0 and v_capacity>v_space_capacity then
        raise exception 'EVENT_CAPACITY_EXCEEDS_SPACE_CAPACITY';
      end if;
    end if;
    if coalesce(v_venue_capacity,0)>0 and v_capacity>v_venue_capacity then
      raise exception 'EVENT_CAPACITY_EXCEEDS_VENUE_CAPACITY';
    end if;
  end if;

  insert into public.patogh_events(
    id,host_id,organizer_id,venue_id,venue_space_id,category_id,title,subtitle,date_label,
    time_label,area,exact_location_note,price,capacity,reserved_count,
    women_only,discounted,discount_percent,description,participants,tags,
    published,lifecycle_status,approval_status,event_mode
  ) values (
    v_event_id,v_user,v_organizer_id,v_venue_id,v_venue_space_id,v_category_id,v_title,
    coalesce(p_event->>'subtitle',''),
    coalesce(p_event->>'date_label',''),
    coalesce(p_event->>'time_label',''),
    v_area,
    coalesce(p_event->>'exact_location_note',''),
    v_price,v_capacity,0,
    coalesce((p_event->>'women_only')::boolean,false),
    coalesce((p_event->>'discounted')::boolean,false),
    coalesce(nullif(p_event->>'discount_percent','')::integer,0),
    v_description,
    array(select jsonb_array_elements_text(coalesce(p_event->'participants','[]'::jsonb))),
    array(select jsonb_array_elements_text(coalesce(p_event->'tags','[]'::jsonb))),
    false,'submitted','pending',v_event_mode
  )
  on conflict(id) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted=0 then
    select * into v_existing from public.patogh_events where id=v_event_id;
    if not found
       or v_existing.host_id is distinct from v_user
       or v_existing.title is distinct from v_title
       or v_existing.category_id is distinct from v_category_id
       or v_existing.subtitle is distinct from coalesce(p_event->>'subtitle','')
       or v_existing.date_label is distinct from coalesce(p_event->>'date_label','')
       or v_existing.time_label is distinct from coalesce(p_event->>'time_label','')
       or v_existing.area is distinct from v_area
       or v_existing.description is distinct from v_description
       or v_existing.exact_location_note is distinct from coalesce(p_event->>'exact_location_note','')
       or v_existing.tags is distinct from array(select jsonb_array_elements_text(coalesce(p_event->'tags','[]'::jsonb)))
       or v_existing.participants is distinct from array(select jsonb_array_elements_text(coalesce(p_event->'participants','[]'::jsonb)))
       or v_existing.women_only is distinct from coalesce((p_event->>'women_only')::boolean,false)
       or v_existing.discounted is distinct from coalesce((p_event->>'discounted')::boolean,false)
       or v_existing.discount_percent is distinct from coalesce(nullif(p_event->>'discount_percent','')::integer,0)
       or v_existing.price is distinct from v_price
       or v_existing.capacity is distinct from v_capacity
       or v_existing.event_mode is distinct from v_event_mode
       or v_existing.organizer_id is distinct from v_organizer_id
       or v_existing.venue_id is distinct from v_venue_id
       or v_existing.venue_space_id is distinct from v_venue_space_id
       or not exists(
         select 1 from public.event_policies_v14 ep
         where ep.event_id=v_event_id
           and ep.geographic_level=v_level
           and ep.geographic_label=coalesce(p_policy->>'geographic_label','')
           and ep.min_age=v_min_age
           and ep.max_age=v_max_age
           and ep.gender_policy=v_gender
           and ep.attendance_mode=v_attendance
           and ep.sponsored=coalesce((p_policy->>'sponsored')::boolean,false)
           and ep.sponsor_name=coalesce(p_policy->>'sponsor_name','')
           and ep.no_show_penalty=v_penalty
       ) then
      raise exception 'EVENT_ID_CONFLICT';
    end if;
    if v_event_mode='conference' then
      insert into public.conference_details(event_id,registration_open,certificate_enabled,sponsor_booths_enabled,agenda_public)
      values(v_event_id,true,false,false,true)
      on conflict(event_id) do nothing;

      insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
      select v_event_id,'بلیت عادی',0,v_capacity,'[]'::jsonb,true
      where not exists (
        select 1 from public.conference_ticket_tiers
        where event_id=v_event_id and active=true
      );
    end if;

    return jsonb_build_object(
      'event_id',v_event_id,'lifecycle_status',v_existing.lifecycle_status,
      'approval_status',v_existing.approval_status,'event_mode',v_existing.event_mode,
      'venue_id',v_existing.venue_id,'venue_space_id',v_existing.venue_space_id,'idempotent',true
    );
  end if;

  insert into public.event_policies_v14(
    event_id,owner_id,geographic_level,geographic_label,min_age,max_age,
    gender_policy,attendance_mode,sponsored,sponsor_name,no_show_penalty,updated_at
  ) values (
    v_event_id,v_user,v_level,
    coalesce(p_policy->>'geographic_label',''),
    v_min_age,v_max_age,v_gender,v_attendance,
    coalesce((p_policy->>'sponsored')::boolean,false),
    coalesce(p_policy->>'sponsor_name',''),
    v_penalty,now()
  );

  if v_event_mode='conference' then
    insert into public.conference_details(event_id,registration_open,certificate_enabled,sponsor_booths_enabled,agenda_public)
    values(v_event_id,true,false,false,true)
    on conflict(event_id) do nothing;

    insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
    select v_event_id,'بلیت عادی',0,v_capacity,'[]'::jsonb,true
    where not exists (
      select 1 from public.conference_ticket_tiers
      where event_id=v_event_id and active=true
    );
  end if;

  insert into public.event_operations_audit_v14(
    actor_id,event_id,action,from_status,to_status,payload
  ) values (
    v_user,v_event_id,'organizer_event_created',null,'submitted',
    jsonb_build_object('role',p_role,'event_mode',v_event_mode,'venue_id',v_venue_id,'venue_space_id',v_venue_space_id)
  );

  insert into public.notifications(user_id,title,body,data)
  select ur.user_id,'رویداد جدید برای بررسی',
    'رویداد «'||v_title||'» برای بررسی ارسال شد.',
    jsonb_build_object('type','event_moderation','event_id',v_event_id)
  from public.user_roles ur
  where ur.role='admin' and ur.status='active';

  return jsonb_build_object(
    'event_id',v_event_id,'lifecycle_status','submitted',
    'approval_status','pending','event_mode',v_event_mode,'venue_id',v_venue_id,'venue_space_id',v_venue_space_id
  );
end;
$$;
revoke all on function public.create_professional_event_v14(jsonb,jsonb,text,text) from public,anon;
grant execute on function public.create_professional_event_v14(jsonb,jsonb,text,text) to authenticated;

commit;
