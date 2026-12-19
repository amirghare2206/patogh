-- Patogh V14: organizer workflow, event ownership, staff assignment and resubmission.
-- Apply after 20261215110000_v14_participant_access_and_engagement.sql.
-- Staging only: take a database backup and verify the full migration chain first.

begin;

-- ---------------------------------------------------------------------------
-- Organizer legacy entity bridge.
-- The professional application/profile tables are the source of truth; older
-- B2B/sponsorship tables still require a row in public.organizers.
-- ---------------------------------------------------------------------------

create or replace function public.ensure_organizer_entity_v14(p_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_profile public.organizer_profiles%rowtype;
  v_organizer_id uuid;
begin
  if p_user_id is null then raise exception 'USER_REQUIRED'; end if;
  if not exists (
    select 1 from public.user_roles
    where user_id=p_user_id and role='organizer' and status='active'
  ) then
    raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
  end if;

  select * into v_profile
  from public.organizer_profiles
  where user_id=p_user_id;

  if not found then raise exception 'ORGANIZER_PROFILE_REQUIRED'; end if;

  -- Serialize first-time entity creation for the same owner.
  perform pg_advisory_xact_lock(hashtext(p_user_id::text)::bigint);

  select id into v_organizer_id
  from public.organizers
  where owner_id=p_user_id
  order by created_at asc
  limit 1;

  if v_organizer_id is null then
    insert into public.organizers(owner_id,name,description,approved)
    values (
      p_user_id,
      coalesce(nullif(trim(v_profile.display_name),''),'برگزارکننده پاتوق'),
      coalesce(v_profile.description,''),
      true
    )
    returning id into v_organizer_id;
  else
    update public.organizers
    set name=coalesce(nullif(trim(v_profile.display_name),''),'برگزارکننده پاتوق'),
        description=coalesce(v_profile.description,''),
        approved=true
    where id=v_organizer_id;
  end if;

  -- Keep one active provider entity per owner without deleting historical
  -- entities that may already be referenced by events or proposals.
  update public.organizers
  set approved=false
  where owner_id=p_user_id and id<>v_organizer_id;

  return v_organizer_id;
end;
$$;

revoke all on function public.ensure_organizer_entity_v14(uuid)
  from public, anon, authenticated;

create or replace function public.sync_organizer_entity_from_role_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if new.role='organizer' then
    if new.status='active' then
      perform public.ensure_organizer_entity_v14(new.user_id);
    else
      update public.organizers set approved=false where owner_id=new.user_id;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.sync_organizer_entity_from_role_v14()
  from public, anon, authenticated;

drop trigger if exists trg_sync_organizer_entity_role_v14 on public.user_roles;
create trigger trg_sync_organizer_entity_role_v14
after insert or update of status on public.user_roles
for each row
when (new.role='organizer')
execute function public.sync_organizer_entity_from_role_v14();

create or replace function public.sync_organizer_entity_from_profile_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if exists (
    select 1 from public.user_roles
    where user_id=new.user_id and role='organizer' and status='active'
  ) then
    perform public.ensure_organizer_entity_v14(new.user_id);
  end if;
  return new;
end;
$$;
revoke all on function public.sync_organizer_entity_from_profile_v14()
  from public, anon, authenticated;

drop trigger if exists trg_sync_organizer_entity_profile_v14 on public.organizer_profiles;
create trigger trg_sync_organizer_entity_profile_v14
after insert or update on public.organizer_profiles
for each row
execute function public.sync_organizer_entity_from_profile_v14();

-- Backfill existing active organizer accounts created before this patch.
do $$
declare
  v_user_id uuid;
begin
  for v_user_id in
    select ur.user_id
    from public.user_roles ur
    join public.organizer_profiles op on op.user_id=ur.user_id
    where ur.role='organizer' and ur.status='active'
  loop
    perform public.ensure_organizer_entity_v14(v_user_id);
  end loop;
end;
$$;

-- Link older organizer-owned events to the provider entity so that B2B,
-- sponsorship and provider dashboards can resolve their owner consistently.
update public.patogh_events e
set organizer_id=(
  select o.id from public.organizers o
  where o.owner_id=e.host_id and o.approved=true
  order by o.created_at asc
  limit 1
)
where exists(select 1 from public.organizers o where o.owner_id=e.host_id and o.approved=true)
  and (
    (e.organizer_id is null and e.venue_id is null)
    or exists(
      select 1 from public.organizers old_o
      where old_o.id=e.organizer_id
        and old_o.owner_id=e.host_id
        and old_o.approved=false
    )
  );

-- ---------------------------------------------------------------------------
-- Atomic event creation. Event, audience policy, optional conference setup,
-- moderation state, audit and admin notifications commit or roll back together.
-- ---------------------------------------------------------------------------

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
  if v_gender<>'عمومی' then raise exception 'EVENT_GENDER_VERIFICATION_NOT_SUPPORTED'; end if;
  if v_attendance<>'بزرگسال' then raise exception 'EVENT_DEPENDENT_BOOKING_NOT_SUPPORTED'; end if;
  if v_min_age<18 or v_max_age>120 or v_min_age>v_max_age then raise exception 'INVALID_AGE_RANGE'; end if;
  if v_penalty<>0 then raise exception 'NO_SHOW_PENALTY_DISABLED_UNTIL_CONSENT_FLOW'; end if;

  if p_role='organizer' then
    v_organizer_id := public.ensure_organizer_entity_v14(v_user);
  elsif p_role='venue' then
    select * into v_profile from public.venue_profiles where user_id=v_user;
    if not found then raise exception 'VENUE_PROFILE_REQUIRED'; end if;

    select id into v_venue_id
    from public.venues
    where owner_id=v_user
    order by created_at asc
    limit 1;

    if v_venue_id is null then
      insert into public.venues(owner_id,name,city,address,description,capacity,approved)
      values (
        v_user,
        coalesce(nullif(trim(v_profile.business_name),''),'میزبان پاتوق'),
        coalesce(nullif(trim(v_profile.city),''),''),
        nullif(trim(coalesce(v_profile.address,'')),''),
        coalesce(v_profile.description,''),
        greatest(coalesce(v_profile.capacity,0),0),
        true
      )
      returning id into v_venue_id;
    else
      update public.venues
      set name=coalesce(nullif(trim(v_profile.business_name),''),'میزبان پاتوق'),
          city=coalesce(nullif(trim(v_profile.city),''),''),
          address=nullif(trim(coalesce(v_profile.address,'')),''),
          description=coalesce(v_profile.description,''),
          capacity=greatest(coalesce(v_profile.capacity,0),0),
          approved=true
      where id=v_venue_id;
    end if;
  end if;

  insert into public.patogh_events(
    id,host_id,organizer_id,venue_id,category_id,title,subtitle,date_label,
    time_label,area,exact_location_note,price,capacity,reserved_count,
    women_only,discounted,discount_percent,description,participants,tags,
    published,lifecycle_status,approval_status,event_mode
  ) values (
    v_event_id,v_user,v_organizer_id,v_venue_id,v_category_id,v_title,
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
      'idempotent',true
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
    jsonb_build_object('role',p_role,'event_mode',v_event_mode)
  );

  insert into public.notifications(user_id,title,body,data)
  select ur.user_id,'رویداد جدید برای بررسی',
    'رویداد «'||v_title||'» برای بررسی ارسال شد.',
    jsonb_build_object('type','event_moderation','event_id',v_event_id)
  from public.user_roles ur
  where ur.role='admin' and ur.status='active';

  return jsonb_build_object(
    'event_id',v_event_id,'lifecycle_status','submitted',
    'approval_status','pending','event_mode',v_event_mode
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Rejected event correction and resubmission, kept in one database transaction.
-- ---------------------------------------------------------------------------

create or replace function public.get_rejected_organizer_event_for_edit_v14(p_event_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_policy jsonb;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.user_roles
    where user_id=v_user and role='organizer' and status='active'
  ) then raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED'; end if;

  select * into v_event
  from public.patogh_events e
  where e.id=p_event_id
    and (e.host_id=v_user or exists(
      select 1 from public.organizers o
      where o.id=e.organizer_id and o.owner_id=v_user
    ));

  if not found then raise exception 'EVENT_NOT_FOUND_OR_FORBIDDEN'; end if;
  if v_event.lifecycle_status<>'rejected' and v_event.approval_status<>'rejected' then
    raise exception 'EVENT_NOT_REJECTED';
  end if;

  select to_jsonb(ep) into v_policy
  from public.event_policies_v14 ep
  where ep.event_id=p_event_id;

  return jsonb_build_object(
    'event',to_jsonb(v_event),
    'policy',coalesce(v_policy,'{}'::jsonb)
  );
end;
$$;

create or replace function public.resubmit_rejected_organizer_event_v14(
  p_event_id text,
  p_event jsonb,
  p_policy jsonb,
  p_event_mode text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_title text;
  v_category_id text;
  v_area text;
  v_description text;
  v_capacity integer;
  v_reserved integer;
  v_min_age integer;
  v_max_age integer;
  v_level text;
  v_gender text;
  v_attendance text;
  v_penalty bigint;
  v_event_mode text;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.user_roles
    where user_id=v_user and role='organizer' and status='active'
  ) then raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED'; end if;
  if p_event is null or jsonb_typeof(p_event)<>'object'
     or p_policy is null or jsonb_typeof(p_policy)<>'object' then
    raise exception 'INVALID_EVENT_PAYLOAD';
  end if;
  if jsonb_typeof(coalesce(p_event->'tags','[]'::jsonb))<>'array' then
    raise exception 'INVALID_EVENT_TAGS';
  end if;

  select * into v_event
  from public.patogh_events e
  where e.id=p_event_id
    and (e.host_id=v_user or exists(
      select 1 from public.organizers o
      where o.id=e.organizer_id and o.owner_id=v_user and o.approved=true
    ))
  for update;

  if not found then raise exception 'EVENT_NOT_FOUND_OR_FORBIDDEN'; end if;

  v_event_mode := coalesce(p_event_mode,v_event.event_mode,'community');
  if v_event_mode not in ('community','conference') then raise exception 'INVALID_EVENT_MODE'; end if;

  v_title := trim(coalesce(p_event->>'title',''));
  if v_event.lifecycle_status<>'rejected' and v_event.approval_status<>'rejected' then
    if v_event.title=v_title
       and v_event.category_id=coalesce(nullif(trim(coalesce(p_event->>'category_id','')),''),v_event.category_id)
       and v_event.subtitle=coalesce(p_event->>'subtitle',v_event.subtitle)
       and v_event.area=coalesce(trim(p_event->>'area'),v_event.area)
       and v_event.date_label=coalesce(p_event->>'date_label',v_event.date_label)
       and v_event.time_label=coalesce(p_event->>'time_label',v_event.time_label)
       and v_event.description=coalesce(p_event->>'description',v_event.description)
       and v_event.exact_location_note=coalesce(p_event->>'exact_location_note',v_event.exact_location_note)
       and v_event.tags=array(select jsonb_array_elements_text(coalesce(p_event->'tags','[]'::jsonb)))
       and v_event.price=coalesce(nullif(p_event->>'price','')::bigint,v_event.price)
       and v_event.capacity=coalesce(nullif(p_event->>'capacity','')::integer,v_event.capacity)
       and v_event.event_mode=v_event_mode
       and exists (
         select 1 from public.event_policies_v14 ep
         where ep.event_id=p_event_id
           and ep.geographic_level=coalesce(p_policy->>'geographic_level',ep.geographic_level)
           and ep.geographic_label=coalesce(p_policy->>'geographic_label',ep.geographic_label)
           and ep.min_age=coalesce(nullif(p_policy->>'min_age','')::integer,ep.min_age)
           and ep.max_age=coalesce(nullif(p_policy->>'max_age','')::integer,ep.max_age)
           and ep.gender_policy=coalesce(p_policy->>'gender_policy',ep.gender_policy)
           and ep.attendance_mode=coalesce(p_policy->>'attendance_mode',ep.attendance_mode)
           and ep.sponsored=coalesce((p_policy->>'sponsored')::boolean,ep.sponsored)
           and ep.sponsor_name=coalesce(p_policy->>'sponsor_name',ep.sponsor_name)
           and ep.no_show_penalty=coalesce(nullif(p_policy->>'no_show_penalty','')::bigint,ep.no_show_penalty)
       ) then
      return jsonb_build_object(
        'event_id',p_event_id,'lifecycle_status',v_event.lifecycle_status,
        'approval_status',v_event.approval_status,'idempotent',true
      );
    end if;
    raise exception 'EVENT_NOT_REJECTED';
  end if;

  v_title := trim(coalesce(p_event->>'title',''));
  v_category_id := nullif(trim(coalesce(p_event->>'category_id','')),'');
  v_area := trim(coalesce(p_event->>'area',''));
  v_description := trim(coalesce(p_event->>'description',''));
  v_capacity := coalesce(nullif(p_event->>'capacity','')::integer,0);

  if length(v_title) not between 5 and 120 then raise exception 'INVALID_EVENT_TITLE'; end if;
  if v_category_id is null then raise exception 'EVENT_CATEGORY_REQUIRED'; end if;
  if length(v_area) not between 2 and 120 then raise exception 'INVALID_EVENT_AREA'; end if;
  if length(v_description) not between 20 and 2000 then raise exception 'INVALID_EVENT_DESCRIPTION'; end if;
  if length(trim(coalesce(p_event->>'date_label',''))) not between 4 and 32
     or length(trim(coalesce(p_event->>'time_label',''))) not between 4 and 16 then
    raise exception 'INVALID_EVENT_SCHEDULE';
  end if;
  if v_capacity not between 1 and 100000 then raise exception 'INVALID_EVENT_CAPACITY'; end if;
  select count(*)::integer into v_reserved
  from public.reservations
  where event_id=p_event_id and status in ('reserved','confirmed');
  if v_capacity<v_reserved then raise exception 'CAPACITY_BELOW_EXISTING_RESERVATIONS'; end if;
  if coalesce(nullif(p_event->>'price','')::bigint,0)<>0 then
    raise exception 'PAID_EVENTS_DISABLED_UNTIL_PAYMENT_VERIFICATION';
  end if;
  if jsonb_typeof(coalesce(p_event->'tags','[]'::jsonb))<>'array' then
    raise exception 'INVALID_EVENT_TAGS';
  end if;

  v_level := coalesce(p_policy->>'geographic_level','شهری');
  v_gender := coalesce(p_policy->>'gender_policy','عمومی');
  v_attendance := coalesce(p_policy->>'attendance_mode','بزرگسال');
  v_min_age := coalesce(nullif(p_policy->>'min_age','')::integer,18);
  v_max_age := coalesce(nullif(p_policy->>'max_age','')::integer,65);
  v_penalty := coalesce(nullif(p_policy->>'no_show_penalty','')::bigint,0);

  if v_level not in ('محلی','شهری','منطقه‌ای','کشوری') then raise exception 'INVALID_GEOGRAPHIC_LEVEL'; end if;
  if v_gender<>'عمومی' then raise exception 'EVENT_GENDER_VERIFICATION_NOT_SUPPORTED'; end if;
  if v_attendance<>'بزرگسال' then raise exception 'EVENT_DEPENDENT_BOOKING_NOT_SUPPORTED'; end if;
  if v_min_age<18 or v_max_age>120 or v_min_age>v_max_age then raise exception 'INVALID_AGE_RANGE'; end if;
  if v_penalty<>0 then raise exception 'NO_SHOW_PENALTY_DISABLED_UNTIL_CONSENT_FLOW'; end if;

  update public.patogh_events
  set category_id=v_category_id,
      title=v_title,
      subtitle=coalesce(p_event->>'subtitle',''),
      date_label=coalesce(p_event->>'date_label',''),
      time_label=coalesce(p_event->>'time_label',''),
      area=v_area,
      exact_location_note=coalesce(p_event->>'exact_location_note',exact_location_note),
      price=0,
      capacity=v_capacity,
      women_only=false,
      discounted=false,
      discount_percent=0,
      description=v_description,
      tags=array(select jsonb_array_elements_text(coalesce(p_event->'tags','[]'::jsonb))),
      published=false,
      lifecycle_status='submitted',
      approval_status='pending',
      event_mode=v_event_mode
  where id=p_event_id;

  insert into public.event_policies_v14(
    event_id,owner_id,geographic_level,geographic_label,min_age,max_age,
    gender_policy,attendance_mode,sponsored,sponsor_name,no_show_penalty,updated_at
  ) values (
    p_event_id,v_user,v_level,coalesce(p_policy->>'geographic_label',''),
    v_min_age,v_max_age,v_gender,v_attendance,
    coalesce((p_policy->>'sponsored')::boolean,false),
    coalesce(p_policy->>'sponsor_name',''),v_penalty,now()
  )
  on conflict(event_id) do update set
    owner_id=excluded.owner_id,
    geographic_level=excluded.geographic_level,
    geographic_label=excluded.geographic_label,
    min_age=excluded.min_age,
    max_age=excluded.max_age,
    gender_policy=excluded.gender_policy,
    attendance_mode=excluded.attendance_mode,
    sponsored=excluded.sponsored,
    sponsor_name=excluded.sponsor_name,
    no_show_penalty=excluded.no_show_penalty,
    updated_at=now();

  if v_event_mode='conference' then
    insert into public.conference_details(event_id,registration_open,certificate_enabled,sponsor_booths_enabled,agenda_public)
    values(p_event_id,true,false,false,true)
    on conflict(event_id) do nothing;

    insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
    select p_event_id,'بلیت عادی',0,v_capacity,'[]'::jsonb,true
    where not exists (
      select 1 from public.conference_ticket_tiers
      where event_id=p_event_id and active=true
    );
  end if;

  insert into public.event_operations_audit_v14(
    actor_id,event_id,action,from_status,to_status,payload
  ) values (
    v_user,p_event_id,'organizer_event_resubmitted',v_event.lifecycle_status,'submitted',
    jsonb_build_object('previous_approval_status',v_event.approval_status)
  );

  insert into public.notifications(user_id,title,body,data)
  select ur.user_id,'رویداد اصلاح‌شده برای بررسی',
    'رویداد «'||v_title||'» پس از اصلاح دوباره ارسال شد.',
    jsonb_build_object('type','event_moderation','event_id',p_event_id)
  from public.user_roles ur
  where ur.role='admin' and ur.status='active';

  return jsonb_build_object('event_id',p_event_id,'lifecycle_status','submitted','approval_status','pending');
end;
$$;

-- ---------------------------------------------------------------------------
-- Event staff management. Only an event owner (organizer/venue) or admin can
-- list/search/assign. Staff candidates must have the active coordinator role.
-- Coordinator/leader remains one professional account and no new role is added.
-- ---------------------------------------------------------------------------

create or replace function public.list_event_staff_v14(p_event_id text)
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.patogh_events e
    where e.id=p_event_id and (
      public.is_admin()
      or (e.host_id=v_user and exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role in ('organizer','venue') and ur.status='active'))
      or exists(select 1 from public.organizers o join public.user_roles ur on ur.user_id=o.owner_id
        where o.id=e.organizer_id and o.owner_id=v_user and o.approved=true and ur.role='organizer' and ur.status='active')
      or exists(select 1 from public.venues v join public.user_roles ur on ur.user_id=v.owner_id
        where v.id=e.venue_id and v.owner_id=v_user and v.approved=true and ur.role='venue' and ur.status='active')
    )
  ) then raise exception 'EVENT_STAFF_MANAGEMENT_FORBIDDEN'; end if;

  return query
  select jsonb_build_object(
    'user_id',s.user_id,
    'display_name',coalesce(nullif(cp.display_name,''),nullif(p.name,''),'هماهنگ‌کننده'),
    'city',coalesce(p.city,''),
    'avatar_url',p.avatar_url,
    'specialties',coalesce(to_jsonb(cp.specialties),'[]'::jsonb),
    'staff_role',s.staff_role,
    'created_at',s.created_at
  )
  from public.event_staff s
  left join public.coordinator_profiles cp on cp.user_id=s.user_id
  left join public.profiles p on p.id=s.user_id
  where s.event_id=p_event_id
  order by s.created_at asc, s.staff_role asc;
end;
$$;

create or replace function public.search_event_staff_candidates_v14(
  p_event_id text,
  p_search text default '',
  p_limit integer default 30
)
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_user uuid := auth.uid(); v_query text := trim(coalesce(p_search,''));
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.patogh_events e
    where e.id=p_event_id and (
      public.is_admin()
      or (e.host_id=v_user and exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role in ('organizer','venue') and ur.status='active'))
      or exists(select 1 from public.organizers o join public.user_roles ur on ur.user_id=o.owner_id
        where o.id=e.organizer_id and o.owner_id=v_user and o.approved=true and ur.role='organizer' and ur.status='active')
      or exists(select 1 from public.venues v join public.user_roles ur on ur.user_id=v.owner_id
        where v.id=e.venue_id and v.owner_id=v_user and v.approved=true and ur.role='venue' and ur.status='active')
    )
  ) then raise exception 'EVENT_STAFF_MANAGEMENT_FORBIDDEN'; end if;

  return query
  select jsonb_build_object(
    'user_id',cp.user_id,
    'display_name',coalesce(nullif(cp.display_name,''),nullif(p.name,''),'هماهنگ‌کننده'),
    'city',coalesce(p.city,''),
    'avatar_url',p.avatar_url,
    'specialties',to_jsonb(cp.specialties)
  )
  from public.coordinator_profiles cp
  join public.user_roles ur on ur.user_id=cp.user_id
    and ur.role='coordinator' and ur.status='active'
  left join public.profiles p on p.id=cp.user_id
  where (
    v_query=''
    or coalesce(cp.display_name,'') ilike '%'||v_query||'%'
    or coalesce(p.name,'') ilike '%'||v_query||'%'
    or coalesce(p.city,'') ilike '%'||v_query||'%'
    or array_to_string(cp.specialties,' ') ilike '%'||v_query||'%'
  )
  order by coalesce(cp.display_name,p.name) asc
  limit greatest(1,least(coalesce(p_limit,30),100));
end;
$$;

create or replace function public.set_event_staff_v14(
  p_event_id text,
  p_user_id uuid,
  p_staff_role text,
  p_assigned boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_inserted integer := 0;
  v_deleted integer := 0;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_user_id is null then raise exception 'STAFF_USER_REQUIRED'; end if;
  if p_assigned is null then raise exception 'ASSIGNMENT_STATE_REQUIRED'; end if;
  if p_staff_role is null then raise exception 'EVENT_STAFF_ROLE_REQUIRED'; end if;
  if (p_assigned and p_staff_role not in ('manager','coordinator','checkin_only'))
     or (not p_assigned and p_staff_role not in ('manager','coordinator','checkin_only','finance','support')) then
    raise exception 'INVALID_EVENT_STAFF_ROLE';
  end if;

  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  if not (
    public.is_admin()
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='organizer' and ur.status='active')
      and (v_event.host_id=v_user or exists(
        select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_user and o.approved=true
      ))
    )
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='venue' and ur.status='active')
      and (v_event.host_id=v_user or exists(
        select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_user and v.approved=true
      ))
    )
  ) then raise exception 'EVENT_STAFF_MANAGEMENT_FORBIDDEN'; end if;

  if p_assigned then
    if v_event.lifecycle_status in ('completed','archived','cancelled') then
      raise exception 'EVENT_STAFF_ASSIGNMENT_CLOSED';
    end if;
    if not exists (
      select 1 from public.user_roles ur
      join public.coordinator_profiles cp on cp.user_id=ur.user_id
      where ur.user_id=p_user_id and ur.role='coordinator' and ur.status='active'
    ) then raise exception 'ACTIVE_COORDINATOR_REQUIRED'; end if;

    insert into public.event_staff(event_id,user_id,staff_role)
    values(p_event_id,p_user_id,p_staff_role)
    on conflict(event_id,user_id,staff_role) do nothing;
    get diagnostics v_inserted = row_count;

    if v_inserted>0 then
      insert into public.notifications(user_id,title,body,data)
      values(
        p_user_id,'مسئولیت اجرایی جدید',
        'برای همکاری در رویداد «'||v_event.title||'» به‌عنوان نیروی اجرایی تخصیص داده شدی.',
        jsonb_build_object('type','event_staff_assignment','event_id',p_event_id,'staff_role',p_staff_role)
      );
    end if;
  else
    delete from public.event_staff
    where event_id=p_event_id and user_id=p_user_id and staff_role=p_staff_role;
    get diagnostics v_deleted = row_count;
    if v_deleted>0 then
      insert into public.notifications(user_id,title,body,data)
      values(
        p_user_id,'مسئولیت اجرایی پایان یافت',
        'تخصیص شما برای رویداد «'||v_event.title||'» برداشته شد.',
        jsonb_build_object('type','event_staff_removed','event_id',p_event_id,'staff_role',p_staff_role)
      );
    end if;
  end if;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,payload)
  values(
    v_user,p_event_id,
    case when p_assigned then 'event_staff_assigned' else 'event_staff_removed' end,
    jsonb_build_object('user_id',p_user_id,'staff_role',p_staff_role)
  );

  return jsonb_build_object(
    'event_id',p_event_id,'user_id',p_user_id,
    'staff_role',p_staff_role,'assigned',p_assigned
  );
end;
$$;

-- Realtime pulses for staff assignments and provider entity changes.
drop trigger if exists trg_sync_pulse_event_staff on public.event_staff;
create trigger trg_sync_pulse_event_staff
after insert or update or delete on public.event_staff
for each statement
execute function public.touch_module_sync_pulse_v14('event_operations');

drop trigger if exists trg_sync_pulse_organizers on public.organizers;
create trigger trg_sync_pulse_organizers
after insert or update or delete on public.organizers
for each statement
execute function public.touch_module_sync_pulse_v14('enterprise');

-- RPC-only: no direct table access is granted to the client.
revoke all on function public.create_professional_event_v14(jsonb,jsonb,text,text)
  from public, anon;
revoke all on function public.get_rejected_organizer_event_for_edit_v14(text)
  from public, anon;
revoke all on function public.resubmit_rejected_organizer_event_v14(text,jsonb,jsonb,text)
  from public, anon;
revoke all on function public.list_event_staff_v14(text)
  from public, anon;
revoke all on function public.search_event_staff_candidates_v14(text,text,integer)
  from public, anon;
revoke all on function public.set_event_staff_v14(text,uuid,text,boolean)
  from public, anon;

grant execute on function public.create_professional_event_v14(jsonb,jsonb,text,text)
  to authenticated;
grant execute on function public.get_rejected_organizer_event_for_edit_v14(text)
  to authenticated;
grant execute on function public.resubmit_rejected_organizer_event_v14(text,jsonb,jsonb,text)
  to authenticated;
grant execute on function public.list_event_staff_v14(text)
  to authenticated;
grant execute on function public.search_event_staff_candidates_v14(text,text,integer)
  to authenticated;
grant execute on function public.set_event_staff_v14(text,uuid,text,boolean)
  to authenticated;

commit;
