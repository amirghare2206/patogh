-- Patogh V14 professional role architecture foundation.
-- Apply to Staging only after inspecting the current schema and taking a backup.
-- This migration does not alter the visual design or public service/community content.

begin;

alter table public.role_requests
  add column if not exists reviewer_note text not null default '';

alter table public.role_requests
  drop constraint if exists role_requests_status_check;
alter table public.role_requests
  add constraint role_requests_status_check
  check (status in ('pending','needs_changes','approved','rejected','withdrawn'));

create table if not exists public.venue_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  business_type text not null,
  business_name text not null,
  description text not null default '',
  province text not null default '',
  city text not null,
  address text not null,
  latitude numeric(10,7),
  longitude numeric(10,7),
  capacity integer not null default 0 check (capacity >= 0),
  amenities text[] not null default '{}',
  service_tags text[] not null default '{}',
  public_image_paths text[] not null default '{}',
  website text not null default '',
  contact_phone text not null default '',
  updated_at timestamptz not null default now()
);

create table if not exists public.coordinator_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  bio text not null default '',
  specialties text[] not null default '{}',
  experience_years integer not null default 0 check (experience_years >= 0),
  certifications jsonb not null default '[]'::jsonb,
  portfolio_urls text[] not null default '{}',
  service_areas text[] not null default '{}',
  languages text[] not null default '{}',
  updated_at timestamptz not null default now()
);

create table if not exists public.organizer_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  entity_type text not null check (entity_type in ('individual','company','agency','nonprofit')),
  display_name text not null,
  legal_name text not null default '',
  registration_number text not null default '',
  description text not null default '',
  license_reference text not null default '',
  experience_years integer not null default 0 check (experience_years >= 0),
  portfolio_urls text[] not null default '{}',
  team_size integer not null default 1 check (team_size >= 1),
  service_areas text[] not null default '{}',
  updated_at timestamptz not null default now()
);

create table if not exists public.professional_role_documents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('venue','coordinator','organizer')),
  role_request_id uuid references public.role_requests(id) on delete set null,
  document_type text not null,
  storage_path text not null unique,
  file_name text not null,
  mime_type text not null,
  byte_size bigint not null check (byte_size > 0 and byte_size <= 15728640),
  sha256 text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id),
  reviewer_note text not null default ''
);

create index if not exists idx_role_requests_user_role_status
  on public.role_requests(user_id, requested_role, status, created_at desc);
create index if not exists idx_professional_documents_user_role
  on public.professional_role_documents(user_id, role, created_at desc);

alter table public.venue_profiles enable row level security;
alter table public.coordinator_profiles enable row level security;
alter table public.organizer_profiles enable row level security;
alter table public.professional_role_documents enable row level security;

-- Owners can maintain their own professional profile. Admins can inspect all.
drop policy if exists venue_profile_owner_admin on public.venue_profiles;
create policy venue_profile_owner_admin on public.venue_profiles
  for all to authenticated
  using (auth.uid() = user_id or public.is_admin())
  with check (auth.uid() = user_id or public.is_admin());

drop policy if exists coordinator_profile_owner_admin on public.coordinator_profiles;
create policy coordinator_profile_owner_admin on public.coordinator_profiles
  for all to authenticated
  using (auth.uid() = user_id or public.is_admin())
  with check (auth.uid() = user_id or public.is_admin());

drop policy if exists organizer_profile_owner_admin on public.organizer_profiles;
create policy organizer_profile_owner_admin on public.organizer_profiles
  for all to authenticated
  using (auth.uid() = user_id or public.is_admin())
  with check (auth.uid() = user_id or public.is_admin());

drop policy if exists professional_documents_owner_admin_read on public.professional_role_documents;
create policy professional_documents_owner_admin_read on public.professional_role_documents
  for select to authenticated
  using (auth.uid() = user_id or public.is_admin());

drop policy if exists professional_documents_owner_insert on public.professional_role_documents;
create policy professional_documents_owner_insert on public.professional_role_documents
  for insert to authenticated
  with check (
    auth.uid() = user_id
    and split_part(storage_path, '/', 1) = auth.uid()::text
  );

drop policy if exists professional_documents_admin_update on public.professional_role_documents;
create policy professional_documents_admin_update on public.professional_role_documents
  for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Private bucket: paths must begin with the authenticated user's UUID.
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values (
  'professional-verification',
  'professional-verification',
  false,
  15728640,
  array['application/pdf','image/jpeg','image/png','image/webp']
)
on conflict (id) do update set public = false, file_size_limit = 15728640;

drop policy if exists professional_verification_owner_insert on storage.objects;
create policy professional_verification_owner_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'professional-verification'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists professional_verification_owner_admin_read on storage.objects;
create policy professional_verification_owner_admin_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'professional-verification'
    and (
      (storage.foldername(name))[1] = auth.uid()::text
      or public.is_admin()
    )
  );

drop policy if exists professional_verification_owner_delete on storage.objects;
create policy professional_verification_owner_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'professional-verification'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- Submit role application and role-specific profile in one server transaction.
create or replace function public.submit_professional_role_application(
  p_role text,
  p_note text,
  p_profile jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_request uuid;
  v_pending boolean;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role not in ('venue','coordinator','organizer') then
    raise exception 'INVALID_PROFESSIONAL_ROLE';
  end if;
  if p_profile is null or jsonb_typeof(p_profile) <> 'object' then
    raise exception 'PROFILE_REQUIRED';
  end if;

  if exists (
    select 1 from public.user_roles
    where user_id = v_user and role = p_role and status = 'active'
  ) then
    raise exception 'ROLE_ALREADY_ACTIVE';
  end if;

  select exists(
    select 1 from public.role_requests
    where user_id = v_user and requested_role = p_role
      and status in ('pending','needs_changes')
  ) into v_pending;
  if v_pending then raise exception 'APPLICATION_ALREADY_OPEN'; end if;

  if p_role = 'venue' then
    if coalesce(trim(p_profile->>'business_name'),'') = ''
       or coalesce(trim(p_profile->>'business_type'),'') = ''
       or coalesce(trim(p_profile->>'city'),'') = ''
       or coalesce(trim(p_profile->>'address'),'') = '' then
      raise exception 'VENUE_REQUIRED_FIELDS_MISSING';
    end if;
    insert into public.venue_profiles(
      user_id,business_type,business_name,description,province,city,address,
      latitude,longitude,capacity,amenities,service_tags,public_image_paths,website,contact_phone
    ) values (
      v_user,p_profile->>'business_type',p_profile->>'business_name',
      coalesce(p_profile->>'description',''),coalesce(p_profile->>'province',''),
      p_profile->>'city',p_profile->>'address',
      nullif(p_profile->>'latitude','')::numeric,nullif(p_profile->>'longitude','')::numeric,
      coalesce(nullif(p_profile->>'capacity','')::integer,0),
      coalesce(array(select jsonb_array_elements_text(coalesce(p_profile->'amenities','[]'::jsonb))),'{}'),
      coalesce(array(select jsonb_array_elements_text(coalesce(p_profile->'service_tags','[]'::jsonb))),'{}'),
      coalesce(array(select jsonb_array_elements_text(coalesce(p_profile->'public_image_paths','[]'::jsonb))),'{}'),
      coalesce(p_profile->>'website',''),coalesce(p_profile->>'contact_phone','')
    ) on conflict(user_id) do update set
      business_type=excluded.business_type,business_name=excluded.business_name,
      description=excluded.description,province=excluded.province,city=excluded.city,
      address=excluded.address,latitude=excluded.latitude,longitude=excluded.longitude,
      capacity=excluded.capacity,amenities=excluded.amenities,service_tags=excluded.service_tags,
      public_image_paths=excluded.public_image_paths,website=excluded.website,
      contact_phone=excluded.contact_phone,updated_at=now();
  elsif p_role = 'coordinator' then
    if coalesce(trim(p_profile->>'display_name'),'') = ''
       or jsonb_array_length(coalesce(p_profile->'specialties','[]'::jsonb)) = 0 then
      raise exception 'COORDINATOR_REQUIRED_FIELDS_MISSING';
    end if;
    insert into public.coordinator_profiles(
      user_id,display_name,bio,specialties,experience_years,certifications,
      portfolio_urls,service_areas,languages
    ) values (
      v_user,p_profile->>'display_name',coalesce(p_profile->>'bio',''),
      array(select jsonb_array_elements_text(coalesce(p_profile->'specialties','[]'::jsonb))),
      coalesce(nullif(p_profile->>'experience_years','')::integer,0),
      coalesce(p_profile->'certifications','[]'::jsonb),
      array(select jsonb_array_elements_text(coalesce(p_profile->'portfolio_urls','[]'::jsonb))),
      array(select jsonb_array_elements_text(coalesce(p_profile->'service_areas','[]'::jsonb))),
      array(select jsonb_array_elements_text(coalesce(p_profile->'languages','[]'::jsonb)))
    ) on conflict(user_id) do update set
      display_name=excluded.display_name,bio=excluded.bio,specialties=excluded.specialties,
      experience_years=excluded.experience_years,certifications=excluded.certifications,
      portfolio_urls=excluded.portfolio_urls,service_areas=excluded.service_areas,
      languages=excluded.languages,updated_at=now();
  else
    if coalesce(trim(p_profile->>'display_name'),'') = ''
       or coalesce(trim(p_profile->>'entity_type'),'') not in ('individual','company','agency','nonprofit') then
      raise exception 'ORGANIZER_REQUIRED_FIELDS_MISSING';
    end if;
    insert into public.organizer_profiles(
      user_id,entity_type,display_name,legal_name,registration_number,description,
      license_reference,experience_years,portfolio_urls,team_size,service_areas
    ) values (
      v_user,p_profile->>'entity_type',p_profile->>'display_name',
      coalesce(p_profile->>'legal_name',''),coalesce(p_profile->>'registration_number',''),
      coalesce(p_profile->>'description',''),coalesce(p_profile->>'license_reference',''),
      coalesce(nullif(p_profile->>'experience_years','')::integer,0),
      array(select jsonb_array_elements_text(coalesce(p_profile->'portfolio_urls','[]'::jsonb))),
      coalesce(nullif(p_profile->>'team_size','')::integer,1),
      array(select jsonb_array_elements_text(coalesce(p_profile->'service_areas','[]'::jsonb)))
    ) on conflict(user_id) do update set
      entity_type=excluded.entity_type,display_name=excluded.display_name,
      legal_name=excluded.legal_name,registration_number=excluded.registration_number,
      description=excluded.description,license_reference=excluded.license_reference,
      experience_years=excluded.experience_years,portfolio_urls=excluded.portfolio_urls,
      team_size=excluded.team_size,service_areas=excluded.service_areas,updated_at=now();
  end if;

  insert into public.role_requests(user_id,requested_role,note,status)
  values(v_user,p_role,coalesce(p_note,''),'pending')
  returning id into v_request;
  return v_request;
end;
$$;

revoke all on function public.submit_professional_role_application(text,text,jsonb) from public;
grant execute on function public.submit_professional_role_application(text,text,jsonb) to authenticated;

-- Admin-only review with an explicit request-changes state. Do not write to
-- profiles.role: that legacy single-role field cannot represent multi-role accounts.
create or replace function public.review_professional_role_application(
  p_request_id uuid,
  p_decision text,
  p_reviewer_note text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_role text;
begin
  if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_decision not in ('approved','rejected','needs_changes') then
    raise exception 'INVALID_REVIEW_DECISION';
  end if;
  select user_id,requested_role into v_user,v_role
  from public.role_requests where id=p_request_id for update;
  if v_user is null then raise exception 'REQUEST_NOT_FOUND'; end if;

  update public.role_requests set
    status=p_decision,
    reviewer_note=coalesce(p_reviewer_note,''),
    reviewed_by=auth.uid(),reviewed_at=now()
  where id=p_request_id;

  if p_decision='approved' then
    insert into public.user_roles(user_id,role,status,approved_by,approved_at)
    values(v_user,v_role,'active',auth.uid(),now())
    on conflict(user_id,role) do update set
      status='active',approved_by=excluded.approved_by,approved_at=excluded.approved_at;
  elsif p_decision='rejected' then
    insert into public.user_roles(user_id,role,status,approved_by,approved_at)
    values(v_user,v_role,'rejected',auth.uid(),now())
    on conflict(user_id,role) do update set
      status='rejected',approved_by=excluded.approved_by,approved_at=excluded.approved_at;
  end if;
end;
$$;

revoke all on function public.review_professional_role_application(uuid,text,text) from public;
grant execute on function public.review_professional_role_application(uuid,text,text) to authenticated;

commit;
