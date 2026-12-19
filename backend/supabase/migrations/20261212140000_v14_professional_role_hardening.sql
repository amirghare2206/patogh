-- Patogh V14 Phase 3 hardening.
-- This migration closes direct table-write paths and makes request + evidence
-- metadata a single database transaction. Upload the Storage objects first;
-- these RPCs validate their owner-scoped paths before linking them.
-- Apply to Staging only after schema review and backup. Never run on Production
-- from this source-only delivery.

begin;

-- The Staging bootstrap grants admin through user_roles, while the legacy
-- is_admin() checked only profiles.role. Support both the multi-role authority
-- and the legacy field so admin RLS/RPC checks agree with RootShell.
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select
    exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'admin'
    )
    or exists (
      select 1 from public.user_roles ur
      where ur.user_id = auth.uid()
        and ur.role = 'admin'
        and ur.status = 'active'
    );
$$;

-- A user must not create or alter professional requests by writing the legacy
-- table directly. The SECURITY DEFINER RPCs below are the only write path.
drop policy if exists role_requests_self_insert on public.role_requests;
drop policy if exists role_requests_admin_update on public.role_requests;
revoke insert, update, delete on table public.role_requests
  from public, anon, authenticated;

-- Document metadata is inserted only by the transaction RPC after it confirms
-- that the private Storage object exists and belongs to the same user/request.
drop policy if exists professional_documents_owner_insert
  on public.professional_role_documents;
drop policy if exists professional_documents_admin_update
  on public.professional_role_documents;
revoke insert, update, delete on table public.professional_role_documents
  from public, anon, authenticated;

-- Existing duplicate open applications must be reconciled explicitly rather
-- than silently deleted or merged during migration.
do $$
begin
  if exists (
    select 1
    from public.role_requests
    where status in ('pending', 'needs_changes')
    group by user_id, requested_role
    having count(*) > 1
  ) then
    raise exception 'DUPLICATE_OPEN_ROLE_APPLICATIONS: reconcile duplicate user/role requests before applying this migration';
  end if;
end;
$$;

create unique index if not exists uq_role_requests_one_open_per_user_role
  on public.role_requests(user_id, requested_role)
  where status in ('pending', 'needs_changes');

-- Keep the private bucket's allow-list correct even when the bucket already
-- existed with older configuration.
update storage.buckets
set public = false,
    file_size_limit = 15728640,
    allowed_mime_types = array['application/pdf','image/jpeg','image/png','image/webp']
where id = 'professional-verification';

-- A user may clean up an orphaned upload, but cannot delete an evidence object
-- already referenced by a submitted application and thereby break admin review.
drop policy if exists professional_verification_owner_delete on storage.objects;
create policy professional_verification_owner_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'professional-verification'
    and (storage.foldername(name))[1] = auth.uid()::text
    and not exists (
      select 1 from public.professional_role_documents d
      where d.storage_path = name
        and d.user_id = auth.uid()
    )
  );

-- Validate venue public images. The table itself is not made public; only these
-- selected image objects are public presentation media.
create or replace function public._validate_venue_public_images_v14(
  p_user_id uuid,
  p_paths jsonb
)
returns text[]
language plpgsql
security definer
set search_path = pg_catalog, public, storage
as $$
declare
  v_path text;
  v_paths text[] := '{}'::text[];
begin
  if p_paths is null or jsonb_typeof(p_paths) <> 'array'
     or jsonb_array_length(p_paths) = 0 then
    raise exception 'VENUE_PUBLIC_IMAGES_REQUIRED';
  end if;

  for v_path in
    select value from jsonb_array_elements_text(p_paths) as paths(value)
  loop
    if v_path is null
       or left(v_path, length(p_user_id::text || '/')) <> (p_user_id::text || '/')
       or position('..' in v_path) > 0 then
      raise exception 'INVALID_VENUE_PUBLIC_IMAGE_PATH';
    end if;
    if not exists (
      select 1 from storage.objects so
      where so.bucket_id = 'venue-public-media' and so.name = v_path
    ) then
      raise exception 'VENUE_PUBLIC_IMAGE_NOT_FOUND';
    end if;
    v_paths := array_append(v_paths, v_path);
  end loop;

  return v_paths;
end;
$$;

-- Validate and insert document metadata for the request inside the caller's
-- transaction. Existing evidence remains attached across a resubmission.
create or replace function public._attach_professional_role_documents_v14(
  p_user_id uuid,
  p_role text,
  p_request_id uuid,
  p_documents jsonb
)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, storage
as $$
declare
  v_doc jsonb;
  v_path text;
  v_file_name text;
  v_mime text;
  v_type text;
  v_size bigint;
  v_added integer := 0;
  v_total integer;
begin
  if p_documents is null or jsonb_typeof(p_documents) <> 'array' then
    raise exception 'INVALID_DOCUMENT_LIST';
  end if;

  for v_doc in select value from jsonb_array_elements(p_documents) as docs(value)
  loop
    v_path := coalesce(v_doc->>'storage_path', '');
    v_file_name := coalesce(v_doc->>'file_name', '');
    v_mime := coalesce(v_doc->>'mime_type', '');
    v_type := coalesce(v_doc->>'document_type', '');
    v_size := nullif(v_doc->>'byte_size', '')::bigint;

    if v_path = '' or v_file_name = '' or v_size is null or v_size <= 0
       or v_size > 15728640 then
      raise exception 'INVALID_DOCUMENT_METADATA';
    end if;
    if v_type not in ('license','certificate','portfolio','supporting_evidence') then
      raise exception 'INVALID_DOCUMENT_TYPE';
    end if;
    if v_mime not in ('application/pdf','image/jpeg','image/png','image/webp') then
      raise exception 'INVALID_DOCUMENT_MIME_TYPE';
    end if;
    if left(v_path, length(p_user_id::text || '/' || p_role || '/'))
         <> (p_user_id::text || '/') || p_role || '/'
       or position('..' in v_path) > 0 then
      raise exception 'DOCUMENT_PATH_NOT_OWNED';
    end if;
    if not exists (
      select 1 from storage.objects so
      where so.bucket_id = 'professional-verification' and so.name = v_path
    ) then
      raise exception 'PRIVATE_DOCUMENT_NOT_FOUND';
    end if;

    insert into public.professional_role_documents(
      user_id, role, role_request_id, document_type,
      storage_path, file_name, mime_type, byte_size
    ) values (
      p_user_id, p_role, p_request_id, v_type,
      v_path, v_file_name, v_mime, v_size
    );
    v_added := v_added + 1;
  end loop;

  select count(*)::integer into v_total
  from public.professional_role_documents
  where role_request_id = p_request_id and user_id = p_user_id and role = p_role;

  if v_total = 0 then
    raise exception 'PROFESSIONAL_EVIDENCE_REQUIRED';
  end if;
  return v_added;
end;
$$;

-- Shared profile validation/upsert for both initial submission and resubmission.
create or replace function public._upsert_professional_role_profile_v14(
  p_user_id uuid,
  p_role text,
  p_profile jsonb
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_images text[];
begin
  if p_profile is null or jsonb_typeof(p_profile) <> 'object' then
    raise exception 'PROFILE_REQUIRED';
  end if;

  if p_role = 'venue' then
    if coalesce(trim(p_profile->>'business_name'), '') = ''
       or coalesce(trim(p_profile->>'business_type'), '') = ''
       or coalesce(trim(p_profile->>'city'), '') = ''
       or coalesce(trim(p_profile->>'address'), '') = '' then
      raise exception 'VENUE_REQUIRED_FIELDS_MISSING';
    end if;
    if jsonb_typeof(coalesce(p_profile->'amenities', '[]'::jsonb)) <> 'array'
       or jsonb_typeof(coalesce(p_profile->'service_tags', '[]'::jsonb)) <> 'array' then
      raise exception 'VENUE_FEATURES_INVALID';
    end if;
    if jsonb_array_length(coalesce(p_profile->'amenities', '[]'::jsonb))
       + jsonb_array_length(coalesce(p_profile->'service_tags', '[]'::jsonb)) = 0 then
      raise exception 'VENUE_FEATURES_REQUIRED';
    end if;
    v_images := public._validate_venue_public_images_v14(
      p_user_id, p_profile->'public_image_paths'
    );

    insert into public.venue_profiles(
      user_id,business_type,business_name,description,province,city,address,
      latitude,longitude,capacity,amenities,service_tags,public_image_paths,
      website,contact_phone
    ) values (
      p_user_id,p_profile->>'business_type',p_profile->>'business_name',
      coalesce(p_profile->>'description',''),coalesce(p_profile->>'province',''),
      p_profile->>'city',p_profile->>'address',
      nullif(p_profile->>'latitude','')::numeric,
      nullif(p_profile->>'longitude','')::numeric,
      coalesce(nullif(p_profile->>'capacity','')::integer,0),
      array(select jsonb_array_elements_text(coalesce(p_profile->'amenities','[]'::jsonb))),
      array(select jsonb_array_elements_text(coalesce(p_profile->'service_tags','[]'::jsonb))),
      v_images,
      coalesce(p_profile->>'website',''),coalesce(p_profile->>'contact_phone','')
    ) on conflict(user_id) do update set
      business_type=excluded.business_type,business_name=excluded.business_name,
      description=excluded.description,province=excluded.province,city=excluded.city,
      address=excluded.address,latitude=excluded.latitude,longitude=excluded.longitude,
      capacity=excluded.capacity,amenities=excluded.amenities,
      service_tags=excluded.service_tags,public_image_paths=excluded.public_image_paths,
      website=excluded.website,contact_phone=excluded.contact_phone,updated_at=now();

  elsif p_role = 'coordinator' then
    if coalesce(trim(p_profile->>'display_name'), '') = ''
       or jsonb_typeof(coalesce(p_profile->'specialties','[]'::jsonb)) <> 'array'
       or jsonb_array_length(coalesce(p_profile->'specialties','[]'::jsonb)) = 0 then
      raise exception 'COORDINATOR_REQUIRED_FIELDS_MISSING';
    end if;
    if jsonb_typeof(coalesce(p_profile->'certifications','[]'::jsonb)) <> 'array'
       or jsonb_typeof(coalesce(p_profile->'portfolio_urls','[]'::jsonb)) <> 'array'
       or jsonb_typeof(coalesce(p_profile->'service_areas','[]'::jsonb)) <> 'array'
       or jsonb_typeof(coalesce(p_profile->'languages','[]'::jsonb)) <> 'array' then
      raise exception 'COORDINATOR_PROFILE_ARRAY_INVALID';
    end if;

    insert into public.coordinator_profiles(
      user_id,display_name,bio,specialties,experience_years,certifications,
      portfolio_urls,service_areas,languages
    ) values (
      p_user_id,p_profile->>'display_name',coalesce(p_profile->>'bio',''),
      array(select jsonb_array_elements_text(coalesce(p_profile->'specialties','[]'::jsonb))),
      coalesce(nullif(p_profile->>'experience_years','')::integer,0),
      coalesce(p_profile->'certifications','[]'::jsonb),
      array(select jsonb_array_elements_text(coalesce(p_profile->'portfolio_urls','[]'::jsonb))),
      array(select jsonb_array_elements_text(coalesce(p_profile->'service_areas','[]'::jsonb))),
      array(select jsonb_array_elements_text(coalesce(p_profile->'languages','[]'::jsonb)))
    ) on conflict(user_id) do update set
      display_name=excluded.display_name,bio=excluded.bio,
      specialties=excluded.specialties,experience_years=excluded.experience_years,
      certifications=excluded.certifications,portfolio_urls=excluded.portfolio_urls,
      service_areas=excluded.service_areas,languages=excluded.languages,updated_at=now();

  elsif p_role = 'organizer' then
    if coalesce(trim(p_profile->>'display_name'), '') = ''
       or coalesce(trim(p_profile->>'entity_type'), '') not in ('individual','company','agency','nonprofit') then
      raise exception 'ORGANIZER_REQUIRED_FIELDS_MISSING';
    end if;
    if jsonb_typeof(coalesce(p_profile->'portfolio_urls','[]'::jsonb)) <> 'array'
       or jsonb_typeof(coalesce(p_profile->'service_areas','[]'::jsonb)) <> 'array' then
      raise exception 'ORGANIZER_PROFILE_ARRAY_INVALID';
    end if;

    insert into public.organizer_profiles(
      user_id,entity_type,display_name,legal_name,registration_number,description,
      license_reference,experience_years,portfolio_urls,team_size,service_areas
    ) values (
      p_user_id,p_profile->>'entity_type',p_profile->>'display_name',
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
end;
$$;

-- Initial application: profile, request and document metadata are atomic.
create or replace function public.submit_professional_role_application_v14(
  p_role text,
  p_note text,
  p_profile jsonb,
  p_documents jsonb
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_request uuid;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role is null or p_role not in ('venue','coordinator','organizer') then
    raise exception 'INVALID_PROFESSIONAL_ROLE';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_user::text || ':' || p_role, 0));

  if exists (
    select 1 from public.user_roles
    where user_id=v_user and role=p_role and status='active'
  ) then
    raise exception 'ROLE_ALREADY_ACTIVE';
  end if;
  if exists (
    select 1 from public.role_requests
    where user_id=v_user and requested_role=p_role
      and status in ('pending','needs_changes')
  ) then
    raise exception 'APPLICATION_ALREADY_OPEN';
  end if;

  perform public._upsert_professional_role_profile_v14(v_user,p_role,p_profile);

  insert into public.role_requests(user_id,requested_role,note,status)
  values(v_user,p_role,coalesce(p_note,''),'pending')
  returning id into v_request;

  perform public._attach_professional_role_documents_v14(
    v_user,p_role,v_request,p_documents
  );
  return v_request;
end;
$$;

-- Resubmission updates the same request/revision and preserves prior evidence.
create or replace function public.resubmit_professional_role_application_v14(
  p_request_id uuid,
  p_note text,
  p_profile jsonb,
  p_documents jsonb
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_role text;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;

  select requested_role into v_role
  from public.role_requests
  where id=p_request_id and user_id=v_user and status='needs_changes'
  for update;
  if v_role is null then raise exception 'RESUBMISSION_NOT_ALLOWED'; end if;

  if exists (
    select 1 from public.user_roles
    where user_id=v_user and role=v_role and status='active'
  ) then
    raise exception 'ROLE_ALREADY_ACTIVE';
  end if;

  perform public._upsert_professional_role_profile_v14(v_user,v_role,p_profile);

  update public.role_requests
  set status='pending',
      note=coalesce(p_note,note),
      revision=revision+1,
      last_submitted_at=now(),
      reviewer_note='',
      reviewed_by=null,
      reviewed_at=null
  where id=p_request_id and user_id=v_user;

  perform public._attach_professional_role_documents_v14(
    v_user,v_role,p_request_id,p_documents
  );
  return p_request_id;
end;
$$;

-- Admin-only review: require an existing role profile and at least one valid
-- private evidence record before any request can be approved/rejected/changed.
create or replace function public.review_professional_role_application(
  p_request_id uuid,
  p_decision text,
  p_reviewer_note text default ''
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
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
  if p_decision in ('rejected','needs_changes')
     and coalesce(trim(p_reviewer_note),'') = '' then
    raise exception 'REVIEWER_NOTE_REQUIRED';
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

  if not exists (
    select 1 from public.professional_role_documents d
    join storage.objects so
      on so.bucket_id='professional-verification' and so.name=d.storage_path
    where d.role_request_id=p_request_id and d.user_id=v_user and d.role=v_role
  ) then
    raise exception 'PROFESSIONAL_EVIDENCE_REQUIRED';
  end if;

  if v_role='venue' and not exists (
    select 1 from public.venue_profiles vp
    where vp.user_id=v_user and cardinality(vp.public_image_paths)>0
      and (cardinality(vp.amenities)>0 or cardinality(vp.service_tags)>0)
  ) then
    raise exception 'VENUE_PROFILE_INCOMPLETE';
  elsif v_role='coordinator' and not exists (
    select 1 from public.coordinator_profiles cp
    where cp.user_id=v_user and cardinality(cp.specialties)>0
  ) then
    raise exception 'COORDINATOR_PROFILE_INCOMPLETE';
  elsif v_role='organizer' and not exists (
    select 1 from public.organizer_profiles op where op.user_id=v_user
  ) then
    raise exception 'ORGANIZER_PROFILE_INCOMPLETE';
  end if;

  insert into public.professional_role_review_history(
    role_request_id,reviewer_id,decision,reviewer_note
  ) values (p_request_id,auth.uid(),p_decision,coalesce(p_reviewer_note,''));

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

-- Old client RPCs are disabled so they cannot bypass the evidence-aware path.
revoke all on function public.submit_professional_role_application(text,text,jsonb)
  from public, anon, authenticated;
revoke all on function public.resubmit_professional_role_application(uuid,text,jsonb)
  from public, anon, authenticated;

-- Disable the legacy admin approval RPC so all decisions are audited by the
-- current review_professional_role_application function.
revoke all on function public.approve_role_request(uuid,boolean)
  from public, anon, authenticated;

revoke all on function public._validate_venue_public_images_v14(uuid,jsonb)
  from public, anon, authenticated;
revoke all on function public._attach_professional_role_documents_v14(uuid,text,uuid,jsonb)
  from public, anon, authenticated;
revoke all on function public._upsert_professional_role_profile_v14(uuid,text,jsonb)
  from public, anon, authenticated;

revoke all on function public.submit_professional_role_application_v14(text,text,jsonb,jsonb)
  from public, anon, authenticated;
revoke all on function public.resubmit_professional_role_application_v14(uuid,text,jsonb,jsonb)
  from public, anon, authenticated;
revoke all on function public.review_professional_role_application(uuid,text,text)
  from public, anon, authenticated;

grant execute on function public.submit_professional_role_application_v14(text,text,jsonb,jsonb)
  to authenticated;
grant execute on function public.resubmit_professional_role_application_v14(uuid,text,jsonb,jsonb)
  to authenticated;
grant execute on function public.review_professional_role_application(uuid,text,text)
  to authenticated;

grant execute on function public.withdraw_professional_role_application(uuid)
  to authenticated;

commit;
