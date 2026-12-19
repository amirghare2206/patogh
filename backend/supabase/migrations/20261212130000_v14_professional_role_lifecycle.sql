-- Patogh V14 Phase 3: professional-role lifecycle and review history.
-- Apply on Staging only after backup and schema comparison. Never run on Production
-- as part of this source-only delivery.

begin;

alter table public.role_requests
  add column if not exists revision integer not null default 1,
  add column if not exists last_submitted_at timestamptz not null default now();

create table if not exists public.professional_role_review_history (
  id uuid primary key default gen_random_uuid(),
  role_request_id uuid not null references public.role_requests(id) on delete cascade,
  reviewer_id uuid not null references auth.users(id),
  decision text not null check (decision in ('approved','rejected','needs_changes')),
  reviewer_note text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists idx_professional_review_history_request
  on public.professional_role_review_history(role_request_id, created_at desc);

alter table public.professional_role_review_history enable row level security;

drop policy if exists professional_review_history_owner_admin_read
  on public.professional_role_review_history;
create policy professional_review_history_owner_admin_read
  on public.professional_role_review_history
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1
      from public.role_requests rr
      where rr.id = role_request_id and rr.user_id = auth.uid()
    )
  );

-- A user may update only their own request that is explicitly waiting for changes.
-- The profile update and request transition happen in one database transaction.
create or replace function public.resubmit_professional_role_application(
  p_request_id uuid,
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
  v_role text;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_profile is null or jsonb_typeof(p_profile) <> 'object' then
    raise exception 'PROFILE_REQUIRED';
  end if;

  select requested_role into v_role
  from public.role_requests
  where id = p_request_id
    and user_id = v_user
    and status = 'needs_changes'
  for update;

  if v_role is null then raise exception 'RESUBMISSION_NOT_ALLOWED'; end if;

  if exists (
    select 1 from public.user_roles
    where user_id = v_user and role = v_role and status = 'active'
  ) then
    raise exception 'ROLE_ALREADY_ACTIVE';
  end if;

  if v_role = 'venue' then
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
  elsif v_role = 'coordinator' then
    if coalesce(trim(p_profile->>'display_name'),'') = ''
       or jsonb_typeof(coalesce(p_profile->'specialties','[]'::jsonb)) <> 'array'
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
  elsif v_role = 'organizer' then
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
  else
    raise exception 'INVALID_PROFESSIONAL_ROLE';
  end if;

  update public.role_requests
  set status='pending',
      note=coalesce(p_note,note),
      revision=revision+1,
      last_submitted_at=now()
  where id=p_request_id and user_id=v_user;

  return p_request_id;
end;
$$;

revoke all on function public.resubmit_professional_role_application(uuid,text,jsonb) from public;
grant execute on function public.resubmit_professional_role_application(uuid,text,jsonb) to authenticated;

create or replace function public.withdraw_professional_role_application(
  p_request_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_count integer;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.role_requests
  set status='withdrawn'
  where id=p_request_id
    and user_id=v_user
    and status in ('pending','needs_changes');
  get diagnostics v_count = row_count;
  if v_count = 0 then raise exception 'WITHDRAWAL_NOT_ALLOWED'; end if;
end;
$$;

revoke all on function public.withdraw_professional_role_application(uuid) from public;
grant execute on function public.withdraw_professional_role_application(uuid) to authenticated;

-- Replace the Phase-2 reviewer RPC with an audited, single-transition version.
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
  v_status text;
begin
  if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_decision not in ('approved','rejected','needs_changes') then
    raise exception 'INVALID_REVIEW_DECISION';
  end if;

  select user_id,requested_role,status
  into v_user,v_role,v_status
  from public.role_requests
  where id=p_request_id
  for update;

  if v_user is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_status not in ('pending','needs_changes') then
    raise exception 'REQUEST_ALREADY_FINALIZED';
  end if;

  insert into public.professional_role_review_history(
    role_request_id,reviewer_id,decision,reviewer_note
  ) values (
    p_request_id,auth.uid(),p_decision,coalesce(p_reviewer_note,'')
  );

  update public.role_requests set
    status=p_decision,
    reviewer_note=coalesce(p_reviewer_note,''),
    reviewed_by=auth.uid(),
    reviewed_at=now()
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


-- Venue photos are intentionally public presentation media, not verification
-- evidence. The first path segment is always the authenticated owner's UUID.
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values (
  'venue-public-media',
  'venue-public-media',
  true,
  10485760,
  array['image/jpeg','image/png','image/webp']
)
on conflict (id) do update set
  public = true,
  file_size_limit = 10485760,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists venue_public_media_read on storage.objects;
create policy venue_public_media_read on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'venue-public-media');

drop policy if exists venue_public_media_owner_insert on storage.objects;
create policy venue_public_media_owner_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'venue-public-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists venue_public_media_owner_delete on storage.objects;
create policy venue_public_media_owner_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'venue-public-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

commit;
