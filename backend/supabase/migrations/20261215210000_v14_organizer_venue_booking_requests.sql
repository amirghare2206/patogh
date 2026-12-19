-- PATOQ V14: organizer <-> independent venue booking request workflow.
-- Atomic event submission + venue request; host acceptance attaches the venue.
-- Exact venue addresses remain private until the request is accepted.
begin;

alter table public.patogh_events
  add column if not exists duration_minutes integer not null default 120;
alter table public.patogh_events
  drop constraint if exists patogh_events_duration_minutes_v15_check;
alter table public.patogh_events
  add constraint patogh_events_duration_minutes_v15_check
  check (duration_minutes between 15 and 720);

create or replace function public.normalize_venue_booking_date_v15(p_value text)
returns text language plpgsql immutable
set search_path=pg_catalog
as $$
declare v text; a text[]; begin
  v:=translate(coalesce(p_value,''),'۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩','01234567890123456789');
  v:=replace(replace(trim(v),'-','/'),'.','/');
  if v !~ '^[0-9]{4}/[0-9]{1,2}/[0-9]{1,2}$' then return null; end if;
  a:=string_to_array(v,'/');
  if a[2]::int not between 1 and 12 or a[3]::int not between 1 and 31 then return null; end if;
  return a[1]||'/'||lpad(a[2],2,'0')||'/'||lpad(a[3],2,'0');
end $$;

create or replace function public.normalize_venue_booking_time_v15(p_value text)
returns text language plpgsql immutable
set search_path=pg_catalog
as $$
declare v text; a text[]; begin
  v:=translate(coalesce(p_value,''),'۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩','01234567890123456789');
  v:=trim(v);
  if v !~ '^([0-9]{1,2}):([0-9]{2})$' then return null; end if;
  a:=string_to_array(v,':');
  if a[1]::int not between 0 and 23 or a[2]::int not between 0 and 59 then return null; end if;
  return lpad(a[1],2,'0')||':'||lpad(a[2],2,'0');
end $$;

create table if not exists public.venue_booking_requests_v15 (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  venue_id uuid not null references public.venues(id) on delete restrict,
  venue_space_id uuid references public.venue_spaces(id) on delete set null,
  organizer_user_id uuid not null references auth.users(id) on delete cascade,
  venue_owner_id uuid not null references auth.users(id) on delete cascade,
  date_key text not null,
  start_time time not null,
  duration_minutes integer not null default 120 check (duration_minutes between 15 and 720),
  attendee_capacity integer not null check (attendee_capacity between 1 and 100000),
  note text not null default '',
  status text not null default 'pending'
    check (status in ('pending','accepted','rejected','cancelled')),
  host_response_note text not null default '',
  previous_exact_address text not null default '',
  previous_area text not null default '',
  previous_duration_minutes integer not null default 120,
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  updated_at timestamptz not null default now()
);

create unique index if not exists venue_booking_requests_one_active_per_event_v15
  on public.venue_booking_requests_v15(event_id)
  where status in ('pending','accepted');
create index if not exists venue_booking_requests_host_inbox_v15
  on public.venue_booking_requests_v15(venue_owner_id,status,created_at desc);
create index if not exists venue_booking_requests_organizer_outbox_v15
  on public.venue_booking_requests_v15(organizer_user_id,status,created_at desc);
create index if not exists venue_booking_requests_schedule_v15
  on public.venue_booking_requests_v15(venue_id,date_key,start_time)
  where status='accepted';

alter table public.venue_booking_requests_v15 enable row level security;
revoke all on public.venue_booking_requests_v15 from public,anon,authenticated;

create or replace function public.list_public_bookable_venues_v15(
  p_city text default null,
  p_search text default null,
  p_limit integer default 100
) returns jsonb
language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_result jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=auth.uid() and role='organizer' and status='active') then
    raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
  end if;
  select coalesce(jsonb_agg(x.row_data order by x.city,x.name),'[]'::jsonb)
  into v_result
  from (
    select jsonb_build_object(
      'id',v.id,'business_id',v.business_id,'approved',v.approved,'is_active',v.is_active,
      'business_name',coalesce(b.name,''),'name',v.name,
      'city',v.city,'province',v.province,
      'venue_type_id',v.venue_type_id,
      'venue_type_title',coalesce(nullif(v.custom_type_label,''),t.title,'سایر فضاها'),
      'description',v.description,'capacity',v.capacity,
      'amenities',to_jsonb(v.amenities),
      'capabilities',coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb),
      'booking_mode',v.booking_mode,
      'has_spaces',exists(select 1 from public.venue_spaces s where s.venue_id=v.id and s.is_active=true and s.booking_mode<>'none')
    ) as row_data, v.city, v.name
    from public.venues v
    join public.user_roles ur on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active'
    left join public.venue_businesses b on b.id=v.business_id and b.owner_id=v.owner_id
    left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
    where v.approved=true and v.is_active=true
      and v.owner_id<>auth.uid()
      and v.booking_mode='request'
      and exists(select 1 from public.venue_types active_type
        where active_type.id=coalesce(v.venue_type_id,'other') and active_type.is_active=true)
      and coalesce(((coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb))->>'event_booking')::boolean,true)
      and (nullif(trim(coalesce(p_city,'')),'') is null or v.city ilike '%'||trim(p_city)||'%')
      and (nullif(trim(coalesce(p_search,'')),'') is null or
        v.name ilike '%'||trim(p_search)||'%' or v.city ilike '%'||trim(p_search)||'%' or
        v.province ilike '%'||trim(p_search)||'%' or coalesce(b.name,'') ilike '%'||trim(p_search)||'%' or
        coalesce(t.title,'') ilike '%'||trim(p_search)||'%' or coalesce(v.custom_type_label,'') ilike '%'||trim(p_search)||'%')
    order by v.city,v.name
    limit greatest(1,least(coalesce(p_limit,100),200))
  ) x;
  return v_result;
end $$;

create or replace function public.list_public_bookable_venue_spaces_v15(p_venue_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_caps jsonb; v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='organizer' and status='active') then
    raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
  end if;
  select coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb)
  into v_caps
  from public.venues v
  join public.user_roles ur on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active'
  left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
  where v.id=p_venue_id and v.owner_id<>v_uid and v.approved=true and v.is_active=true and v.booking_mode='request'
    and exists(select 1 from public.venue_types active_type
      where active_type.id=coalesce(v.venue_type_id,'other') and active_type.is_active=true);
  if not found then raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN'; end if;
  if coalesce((v_caps->>'event_booking')::boolean,true)=false then raise exception 'VENUE_EVENT_BOOKING_DISABLED'; end if;
  if coalesce((v_caps->>'spaces')::boolean,false)=false then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'venue_id',s.venue_id,'name',s.name,'space_type',s.space_type,'is_active',s.is_active,
    'description',s.description,'capacity_min',s.capacity_min,'capacity_max',s.capacity_max,
    'amenities',to_jsonb(s.amenities),'booking_mode',s.booking_mode
  ) order by s.sort_order,s.created_at),'[]'::jsonb)
  into v_result from public.venue_spaces s
  where s.venue_id=p_venue_id and s.is_active=true and s.booking_mode='request';
  return v_result;
end $$;


create or replace function public.create_venue_event_with_duration_v15(
  p_event jsonb,p_policy jsonb,p_event_mode text,p_venue_id uuid,
  p_venue_space_id uuid default null,p_duration_minutes integer default 120
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_created jsonb; v_payload jsonb; v_event_id text; v_current_duration integer; v_lifecycle text;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=auth.uid() and role='venue' and status='active') then
    raise exception 'ACTIVE_VENUE_ROLE_REQUIRED';
  end if;
  if p_venue_id is null or coalesce(p_duration_minutes,0) not between 15 and 720 then
    raise exception 'INVALID_VENUE_EVENT_BOOKING';
  end if;
  v_payload:=jsonb_set(p_event,'{venue_id}',to_jsonb(p_venue_id::text),true);
  if p_venue_space_id is null then
    v_payload:=v_payload-'venue_space_id';
  else
    v_payload:=jsonb_set(v_payload,'{venue_space_id}',to_jsonb(p_venue_space_id::text),true);
  end if;
  perform set_config('patogh.venue_event_duration_minutes',p_duration_minutes::text,true);
  v_created:=public.create_professional_event_v14(v_payload,p_policy,'venue',p_event_mode);
  perform set_config('patogh.venue_event_duration_minutes','',true);
  v_event_id:=v_created->>'event_id';
  if v_event_id is null then raise exception 'EVENT_CREATE_FAILED'; end if;
  select duration_minutes,lifecycle_status into v_current_duration,v_lifecycle
  from public.patogh_events
  where id=v_event_id and host_id=auth.uid() and venue_id=p_venue_id
  for update;
  if not found then raise exception 'VENUE_EVENT_NOT_FOUND_OR_FORBIDDEN'; end if;
  if v_current_duration is distinct from p_duration_minutes then
    if v_lifecycle not in ('submitted','approved') or exists(
      select 1 from public.reservations r where r.event_id=v_event_id
        and r.status in ('reserved','confirmed','waitlist')
    ) then raise exception 'VENUE_EVENT_DURATION_LOCKED'; end if;
    update public.patogh_events set duration_minutes=p_duration_minutes where id=v_event_id;
  end if;
  return v_created||jsonb_build_object('duration_minutes',p_duration_minutes);
end $$;

create or replace function public.create_venue_booking_request_v15(
  p_event_id text,p_venue_id uuid,p_venue_space_id uuid default null,
  p_duration_minutes integer default 120,p_note text default ''
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_event public.patogh_events%rowtype;
  v_venue public.venues%rowtype;
  v_space public.venue_spaces%rowtype;
  v_caps jsonb;
  v_date text;
  v_time text;
  v_existing public.venue_booking_requests_v15%rowtype;
  v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='organizer' and status='active') then
    raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
  end if;
  if coalesce(p_duration_minutes,0) not between 15 and 720 then raise exception 'INVALID_BOOKING_DURATION'; end if;
  perform pg_advisory_xact_lock(hashtext('event:'||coalesce(p_event_id,''))::bigint);
  select * into v_event from public.patogh_events where id=p_event_id and host_id=v_uid for update;
  if not found or v_event.organizer_id is null then raise exception 'ORGANIZER_EVENT_NOT_FOUND_OR_FORBIDDEN'; end if;
  if v_event.lifecycle_status not in ('submitted','approved','draft') then raise exception 'EVENT_NOT_REQUESTABLE'; end if;
  if v_event.venue_id is not null then raise exception 'EVENT_ALREADY_HAS_CONFIRMED_VENUE'; end if;
  v_date:=public.normalize_venue_booking_date_v15(v_event.date_label);
  v_time:=public.normalize_venue_booking_time_v15(v_event.time_label);
  if v_date is null or v_time is null then raise exception 'EVENT_SCHEDULE_NOT_BOOKABLE'; end if;
  if extract(hour from v_time::time)*60 + extract(minute from v_time::time) + p_duration_minutes > 1440 then
    raise exception 'BOOKING_DURATION_CROSSES_MIDNIGHT';
  end if;

  select v.* into v_venue from public.venues v
  join public.user_roles ur on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active'
  where v.id=p_venue_id and v.owner_id<>v_uid and v.approved=true and v.is_active=true and v.booking_mode='request'
    and exists(select 1 from public.venue_types active_type
      where active_type.id=coalesce(v.venue_type_id,'other') and active_type.is_active=true)
  for update of v;
  if not found then raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN'; end if;
  select coalesce(t.capabilities,'{}'::jsonb)||coalesce(v_venue.capabilities,'{}'::jsonb)
    into v_caps from public.venue_types t where t.id=coalesce(v_venue.venue_type_id,'other');
  if not found then v_caps:=coalesce(v_venue.capabilities,'{}'::jsonb); end if;
  if coalesce((v_caps->>'event_booking')::boolean,true)=false then raise exception 'VENUE_EVENT_BOOKING_DISABLED'; end if;
  if coalesce(v_venue.capacity,0)>0 and v_event.capacity>v_venue.capacity then raise exception 'EVENT_CAPACITY_EXCEEDS_VENUE_CAPACITY'; end if;

  if p_venue_space_id is not null then
    if coalesce((v_caps->>'spaces')::boolean,false)=false then raise exception 'VENUE_SPACES_NOT_SUPPORTED'; end if;
    select * into v_space from public.venue_spaces
    where id=p_venue_space_id and venue_id=p_venue_id and is_active=true and booking_mode='request'
    for update;
    if not found then raise exception 'VENUE_SPACE_NOT_FOUND_OR_FORBIDDEN'; end if;
    if v_event.capacity>v_space.capacity_max then raise exception 'EVENT_CAPACITY_EXCEEDS_SPACE_CAPACITY'; end if;
    if v_event.capacity<v_space.capacity_min then raise exception 'EVENT_CAPACITY_BELOW_SPACE_MINIMUM'; end if;
  elsif coalesce((v_caps->>'spaces')::boolean,false) and exists(
    select 1 from public.venue_spaces where venue_id=p_venue_id and is_active=true and booking_mode='request'
  ) then
    -- Whole-venue reservation is allowed only when no specific space is selected;
    -- it blocks every other space for the requested interval.
    null;
  end if;

  select * into v_existing from public.venue_booking_requests_v15
  where event_id=p_event_id and status in ('pending','accepted') limit 1;
  if found then
    if v_existing.venue_id=p_venue_id and v_existing.venue_space_id is not distinct from p_venue_space_id then
      return jsonb_build_object('request_id',v_existing.id,'status',v_existing.status,'idempotent',true);
    end if;
    raise exception 'EVENT_ALREADY_HAS_ACTIVE_VENUE_REQUEST';
  end if;

  insert into public.venue_booking_requests_v15(
    event_id,venue_id,venue_space_id,organizer_user_id,venue_owner_id,date_key,start_time,
    duration_minutes,attendee_capacity,note,previous_exact_address,previous_area,previous_duration_minutes
  ) values (
    p_event_id,p_venue_id,p_venue_space_id,v_uid,v_venue.owner_id,v_date,v_time::time,
    p_duration_minutes,v_event.capacity,left(coalesce(p_note,''),1000),
    coalesce(v_event.exact_address,''),coalesce(v_event.area,''),coalesce(v_event.duration_minutes,120)
  ) returning id into v_id;


  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_uid,p_event_id,'venue_booking_requested',null,'pending',
    jsonb_build_object('request_id',v_id,'venue_id',p_venue_id,'venue_space_id',p_venue_space_id,'duration_minutes',p_duration_minutes));

  insert into public.notifications(user_id,title,body,data)
  values(v_venue.owner_id,'درخواست میزبانی جدید',
    'برای مکان «'||v_venue.name||'» درخواست میزبانی رویداد «'||v_event.title||'» ارسال شده است.',
    jsonb_build_object('type','venue_booking_request','request_id',v_id,'event_id',p_event_id));

  return jsonb_build_object('request_id',v_id,'event_id',p_event_id,'venue_id',p_venue_id,'status','pending','idempotent',false);
end $$;

create or replace function public.create_organizer_event_with_venue_request_v15(
  p_event jsonb,p_policy jsonb,p_event_mode text,p_venue_id uuid,
  p_venue_space_id uuid default null,p_duration_minutes integer default 120,p_note text default ''
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_created jsonb; v_request jsonb; v_event_id text;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=auth.uid() and role='organizer' and status='active') then
    raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
  end if;
  v_created:=public.create_professional_event_v14(p_event,p_policy,'organizer',p_event_mode);
  v_event_id:=v_created->>'event_id';
  if v_event_id is null then raise exception 'EVENT_CREATE_FAILED'; end if;
  v_request:=public.create_venue_booking_request_v15(v_event_id,p_venue_id,p_venue_space_id,p_duration_minutes,p_note);
  return v_created||jsonb_build_object('venue_booking_request',v_request);
end $$;


create or replace function public.list_my_events_eligible_for_venue_request_v15()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='organizer' and status='active') then
    raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'event_id',e.id,'event_title',e.title,'event_date',e.date_label,
    'event_time',e.time_label,'event_capacity',e.capacity,'event_lifecycle_status',e.lifecycle_status
  ) order by e.created_at desc),'[]'::jsonb)
  into v_result
  from public.patogh_events e
  where e.host_id=v_uid and e.organizer_id is not null and e.venue_id is null
    and e.lifecycle_status in ('submitted','approved')
    and not exists(select 1 from public.venue_booking_requests_v15 r where r.event_id=e.id);
  return v_result;
end $$;

create or replace function public.list_my_incoming_venue_booking_requests_v15()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='venue' and status='active') then
    raise exception 'ACTIVE_VENUE_ROLE_REQUIRED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'event_id',r.event_id,'venue_id',r.venue_id,'venue_space_id',r.venue_space_id,
    'event_title',e.title,'event_description',e.description,'event_date',e.date_label,
    'event_time',e.time_label,'event_lifecycle_status',e.lifecycle_status,'event_capacity',r.attendee_capacity,'duration_minutes',r.duration_minutes,
    'note',r.note,'status',r.status,'created_at',r.created_at,
    'organizer_name',coalesce(p.name,'برگزارکننده پاتوق'),
    'space_name',s.name
  ) order by case when r.status='pending' then 0 else 1 end,r.created_at desc),'[]'::jsonb)
  into v_result
  from public.venue_booking_requests_v15 r
  join public.patogh_events e on e.id=r.event_id
  left join public.profiles p on p.id=r.organizer_user_id
  left join public.venue_spaces s on s.id=r.venue_space_id
  where r.venue_owner_id=v_uid;
  return v_result;
end $$;

create or replace function public.list_my_outgoing_venue_booking_requests_v15()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='organizer' and status='active') then
    raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'event_id',r.event_id,'venue_id',r.venue_id,'venue_space_id',r.venue_space_id,
    'event_title',e.title,'event_date',e.date_label,'event_time',e.time_label,
    'duration_minutes',r.duration_minutes,'event_capacity',r.attendee_capacity,
    'venue_name',v.name,'venue_city',v.city,'venue_type_title',coalesce(nullif(v.custom_type_label,''),t.title,'سایر فضاها'),
    'space_name',s.name,'status',r.status,'note',r.note,'host_response_note',r.host_response_note,
    'created_at',r.created_at,
    'exact_address',case when r.status='accepted' then v.address else null end
  ) order by r.created_at desc),'[]'::jsonb)
  into v_result
  from public.venue_booking_requests_v15 r
  join public.patogh_events e on e.id=r.event_id
  join public.venues v on v.id=r.venue_id
  left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
  left join public.venue_spaces s on s.id=r.venue_space_id
  where r.organizer_user_id=v_uid;
  return v_result;
end $$;

create or replace function public.respond_venue_booking_request_v15(
  p_request_id uuid,p_decision text,p_note text default ''
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_req public.venue_booking_requests_v15%rowtype;
  v_event public.patogh_events%rowtype;
  v_venue public.venues%rowtype;
  v_space public.venue_spaces%rowtype;
  v_caps jsonb;
  v_conflict boolean:=false;
  v_start_min integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_decision is null or p_decision not in ('accept','reject') then raise exception 'INVALID_VENUE_REQUEST_DECISION'; end if;
  select * into v_req from public.venue_booking_requests_v15 where id=p_request_id for update;
  if not found or v_req.venue_owner_id<>v_uid then raise exception 'VENUE_REQUEST_NOT_FOUND_OR_FORBIDDEN'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='venue' and status='active') then
    raise exception 'ACTIVE_VENUE_ROLE_REQUIRED';
  end if;
  if v_req.status<>'pending' then raise exception 'VENUE_REQUEST_NOT_PENDING'; end if;
  select * into v_event from public.patogh_events where id=v_req.event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if p_decision='accept' and v_event.lifecycle_status in ('cancelled','completed','archived','rejected') then
    raise exception 'EVENT_NO_LONGER_BOOKABLE';
  end if;
  select v.* into v_venue from public.venues v
    where v.id=v_req.venue_id and v.owner_id=v_uid and v.approved=true and v.is_active=true
      and exists(select 1 from public.venue_types active_type
        where active_type.id=coalesce(v.venue_type_id,'other') and active_type.is_active=true)
    for update of v;
  if not found then raise exception 'VENUE_NOT_AVAILABLE'; end if;

  if p_decision='accept' then
    v_start_min:=extract(hour from v_req.start_time)::integer*60+extract(minute from v_req.start_time)::integer;
    perform pg_advisory_xact_lock(hashtext('venue:'||v_venue.id::text)::bigint);
    select coalesce(t.capabilities,'{}'::jsonb)||coalesce(v_venue.capabilities,'{}'::jsonb)
      into v_caps from public.venue_types t where t.id=coalesce(v_venue.venue_type_id,'other');
    if not found then v_caps:=coalesce(v_venue.capabilities,'{}'::jsonb); end if;
    if v_venue.booking_mode<>'request' or coalesce((v_caps->>'event_booking')::boolean,true)=false then
      raise exception 'VENUE_BOOKING_DISABLED';
    end if;
    if coalesce(v_venue.capacity,0)>0 and v_req.attendee_capacity>v_venue.capacity then raise exception 'EVENT_CAPACITY_EXCEEDS_VENUE_CAPACITY'; end if;
    if v_req.venue_space_id is not null then
      select * into v_space from public.venue_spaces
      where id=v_req.venue_space_id and venue_id=v_venue.id and is_active=true and booking_mode='request' for update;
      if not found then raise exception 'VENUE_SPACE_NO_LONGER_AVAILABLE'; end if;
      if v_req.attendee_capacity>v_space.capacity_max then raise exception 'EVENT_CAPACITY_EXCEEDS_SPACE_CAPACITY'; end if;
      if v_req.attendee_capacity<v_space.capacity_min then raise exception 'EVENT_CAPACITY_BELOW_SPACE_MINIMUM'; end if;
    end if;

    select exists(
      select 1 from public.venue_booking_requests_v15 r
      join public.patogh_events booked_event on booked_event.id=r.event_id
      where r.venue_id=v_req.venue_id and r.id<>v_req.id and r.status='accepted'
        and booked_event.lifecycle_status not in ('completed','archived','cancelled','rejected')
        and r.date_key=v_req.date_key
        and (v_req.venue_space_id is null or r.venue_space_id is null or r.venue_space_id=v_req.venue_space_id)
        and v_start_min < (extract(hour from r.start_time)::integer*60+extract(minute from r.start_time)::integer)+r.duration_minutes
        and (extract(hour from r.start_time)::integer*60+extract(minute from r.start_time)::integer) < v_start_min+v_req.duration_minutes
    ) or exists(
      select 1 from public.patogh_events e
      where e.venue_id=v_req.venue_id and e.id<>v_req.event_id
        and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
        and public.normalize_venue_booking_date_v15(e.date_label)=v_req.date_key
        and public.normalize_venue_booking_time_v15(e.time_label) is not null
        and (v_req.venue_space_id is null or e.venue_space_id is null or e.venue_space_id=v_req.venue_space_id)
        and v_start_min < (extract(hour from public.normalize_venue_booking_time_v15(e.time_label)::time)::integer*60+
          extract(minute from public.normalize_venue_booking_time_v15(e.time_label)::time)::integer)+e.duration_minutes
        and (extract(hour from public.normalize_venue_booking_time_v15(e.time_label)::time)::integer*60+
          extract(minute from public.normalize_venue_booking_time_v15(e.time_label)::time)::integer) < v_start_min+v_req.duration_minutes
    ) into v_conflict;
    if v_conflict then raise exception 'VENUE_SCHEDULE_CONFLICT'; end if;

    update public.venue_booking_requests_v15
    set status='accepted',host_response_note=left(coalesce(p_note,''),1000),responded_at=now(),updated_at=now()
    where id=p_request_id;
    update public.patogh_events
    set venue_id=v_venue.id,venue_space_id=v_req.venue_space_id,
        duration_minutes=v_req.duration_minutes,area=v_venue.city,
        exact_address=v_venue.address
    where id=v_event.id;
  else
    update public.venue_booking_requests_v15
    set status='rejected',host_response_note=left(coalesce(p_note,''),1000),responded_at=now(),updated_at=now()
    where id=p_request_id;
  end if;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_uid,v_req.event_id,'venue_booking_'||p_decision,v_req.status,p_decision,
    jsonb_build_object('request_id',p_request_id,'venue_id',v_req.venue_id,'venue_space_id',v_req.venue_space_id,'note',left(coalesce(p_note,''),1000)));

  insert into public.notifications(user_id,title,body,data)
  values(v_req.organizer_user_id,
    case when p_decision='accept' then 'درخواست مکان تأیید شد' else 'درخواست مکان رد شد' end,
    case when p_decision='accept' then 'میزبان درخواست استفاده از مکان را پذیرفت.'
      else 'میزبان درخواست استفاده از مکان را نپذیرفت.' end,
    jsonb_build_object('type','venue_booking_response','request_id',p_request_id,'event_id',v_req.event_id,'status',case when p_decision='accept' then 'accepted' else 'rejected' end));

  return jsonb_build_object('request_id',p_request_id,'status',case when p_decision='accept' then 'accepted' else 'rejected' end);
end $$;


create or replace function public.withdraw_my_venue_booking_request_v15(
  p_request_id uuid,p_note text default ''
) returns void
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_req public.venue_booking_requests_v15%rowtype;
  v_event public.patogh_events%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='venue' and status='active') then
    raise exception 'ACTIVE_VENUE_ROLE_REQUIRED';
  end if;
  select * into v_req from public.venue_booking_requests_v15
  where id=p_request_id and venue_owner_id=v_uid for update;
  if not found or v_req.status<>'accepted' then raise exception 'ACCEPTED_VENUE_REQUEST_NOT_FOUND'; end if;
  select * into v_event from public.patogh_events where id=v_req.event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_event.lifecycle_status not in ('submitted','approved') or exists(
    select 1 from public.reservations r where r.event_id=v_req.event_id
      and r.status in ('reserved','confirmed','waitlist')
  ) then raise exception 'VENUE_WITHDRAWAL_LOCKED_AFTER_PUBLICATION_OR_RESERVATION'; end if;

  update public.patogh_events set venue_id=null,venue_space_id=null,
    exact_address=v_req.previous_exact_address,area=v_req.previous_area,
    duration_minutes=v_req.previous_duration_minutes
  where id=v_req.event_id and venue_id=v_req.venue_id;

  update public.venue_booking_requests_v15 set status='cancelled',
    host_response_note=left(coalesce(p_note,'میزبان پذیرش قبلی را پس گرفت'),1000),
    responded_at=now(),updated_at=now()
  where id=p_request_id;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_uid,v_req.event_id,'venue_booking_withdrawn','accepted','cancelled',
    jsonb_build_object('request_id',p_request_id,'venue_id',v_req.venue_id,'note',left(coalesce(p_note,''),1000)));

  insert into public.notifications(user_id,title,body,data)
  values(v_req.organizer_user_id,'میزبان درخواست پذیرفته‌شده را پس گرفت',
    'پذیرش مکان لغو شده است؛ می‌توانی برای این رویداد میزبان دیگری انتخاب کنی.',
    jsonb_build_object('type','venue_booking_withdrawn','request_id',p_request_id,'event_id',v_req.event_id));
end $$;

create or replace function public.cancel_my_venue_booking_request_v15(
  p_request_id uuid,p_note text default ''
) returns void
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_req public.venue_booking_requests_v15%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_req from public.venue_booking_requests_v15 where id=p_request_id for update;
  if not found or v_req.organizer_user_id<>v_uid then raise exception 'VENUE_REQUEST_NOT_FOUND_OR_FORBIDDEN'; end if;
  if v_req.status not in ('pending','accepted') then raise exception 'VENUE_REQUEST_NOT_CANCELLABLE'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='organizer' and status='active') then
    raise exception 'ACTIVE_ORGANIZER_ROLE_REQUIRED';
  end if;
  if v_req.status='accepted' then
    if exists(select 1 from public.patogh_events e where e.id=v_req.event_id
      and e.lifecycle_status not in ('submitted','approved','rejected')) or
      exists(select 1 from public.reservations r where r.event_id=v_req.event_id
        and r.status in ('reserved','confirmed','waitlist')) then
      raise exception 'ACCEPTED_VENUE_CANNOT_BE_CANCELLED_AFTER_PUBLICATION_OR_RESERVATION';
    end if;
    update public.patogh_events set venue_id=null,venue_space_id=null,
      exact_address=v_req.previous_exact_address,area=v_req.previous_area,duration_minutes=v_req.previous_duration_minutes
    where id=v_req.event_id and host_id=v_uid and venue_id=v_req.venue_id;
  end if;
  update public.venue_booking_requests_v15 set status='cancelled',
    host_response_note=left(coalesce(p_note,''),1000),responded_at=now(),updated_at=now()
  where id=p_request_id;
  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_uid,v_req.event_id,'venue_booking_cancelled',v_req.status,'cancelled',
    jsonb_build_object('request_id',p_request_id,'venue_id',v_req.venue_id,'note',left(coalesce(p_note,''),1000)));
  insert into public.notifications(user_id,title,body,data)
  values(v_req.venue_owner_id,'درخواست میزبانی لغو شد',
    'برگزارکننده درخواست استفاده از مکان را لغو کرد.',
    jsonb_build_object('type','venue_booking_cancelled','request_id',p_request_id,'event_id',v_req.event_id));
end $$;


create or replace function public.guard_event_publication_pending_venue_request_v15()
returns trigger language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if new.lifecycle_status in ('approved','published','booking_open','full','in_progress')
     and old.lifecycle_status is distinct from new.lifecycle_status
     and exists(select 1 from public.venue_booking_requests_v15 r
       where r.event_id=new.id and r.status='pending') then
    raise exception 'VENUE_BOOKING_REQUEST_PENDING';
  end if;
  return new;
end $$;
revoke all on function public.guard_event_publication_pending_venue_request_v15() from public,anon,authenticated;
drop trigger if exists trg_guard_event_publication_pending_venue_request_v15 on public.patogh_events;
create trigger trg_guard_event_publication_pending_venue_request_v15
before update of lifecycle_status on public.patogh_events
for each row execute function public.guard_event_publication_pending_venue_request_v15();





create or replace function public.cancel_pending_venue_requests_on_venue_unavailable_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare r record;
begin
  if (new.is_active=false or new.approved=false or new.booking_mode='none'
      or not exists(select 1 from public.venue_types active_type
        where active_type.id=coalesce(new.venue_type_id,'other') and active_type.is_active=true)
      or coalesce(((coalesce((select t.capabilities from public.venue_types t where t.id=coalesce(new.venue_type_id,'other')),'{}'::jsonb)
        ||coalesce(new.capabilities,'{}'::jsonb))->>'event_booking')::boolean,true)=false)
     and (old.is_active=true and old.approved=true) then
    for r in
      update public.venue_booking_requests_v15
      set status='cancelled',host_response_note='مکان دیگر برای پذیرش درخواست فعال نیست',
          responded_at=now(),updated_at=now()
      where venue_id=new.id and status='pending'
      returning id,organizer_user_id,event_id
    loop
      insert into public.notifications(user_id,title,body,data)
      values(r.organizer_user_id,'درخواست مکان لغو شد',
        'مکان انتخاب‌شده دیگر امکان پذیرش درخواست را ندارد؛ می‌توانی میزبان دیگری انتخاب کنی.',
        jsonb_build_object('type','venue_booking_cancelled','request_id',r.id,'event_id',r.event_id));
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.cancel_pending_venue_requests_on_venue_unavailable_v15() from public,anon,authenticated;
drop trigger if exists trg_cancel_pending_venue_requests_on_venue_unavailable_v15 on public.venues;
create trigger trg_cancel_pending_venue_requests_on_venue_unavailable_v15
after update of is_active,approved,booking_mode,capabilities,venue_type_id on public.venues
for each row execute function public.cancel_pending_venue_requests_on_venue_unavailable_v15();


create or replace function public.cancel_pending_venue_requests_on_type_unavailable_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare r record;
begin
  if (new.is_active=false or coalesce((new.capabilities->>'event_booking')::boolean,true)=false)
     and (old.is_active=true and coalesce((old.capabilities->>'event_booking')::boolean,true)=true) then
    for r in
      update public.venue_booking_requests_v15 req
      set status='cancelled',host_response_note='نوع مکان دیگر پذیرش رویداد ندارد',
          responded_at=now(),updated_at=now()
      from public.venues v
      where req.venue_id=v.id and v.venue_type_id=new.id and req.status='pending'
      returning req.id,req.organizer_user_id,req.event_id
    loop
      insert into public.notifications(user_id,title,body,data)
      values(r.organizer_user_id,'درخواست مکان لغو شد',
        'نوع این مکان دیگر امکان پذیرش رویداد ندارد؛ می‌توانی میزبان دیگری انتخاب کنی.',
        jsonb_build_object('type','venue_booking_cancelled','request_id',r.id,'event_id',r.event_id));
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.cancel_pending_venue_requests_on_type_unavailable_v15() from public,anon,authenticated;
drop trigger if exists trg_cancel_pending_venue_requests_on_type_unavailable_v15 on public.venue_types;
create trigger trg_cancel_pending_venue_requests_on_type_unavailable_v15
after update of is_active,capabilities on public.venue_types
for each row execute function public.cancel_pending_venue_requests_on_type_unavailable_v15();

create or replace function public.guard_booked_venue_capacity_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if new.capacity>0 and exists(
    select 1 from public.patogh_events e
    where e.venue_id=new.id and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
      and e.capacity>new.capacity
  ) then raise exception 'VENUE_CAPACITY_BELOW_ACTIVE_EVENT'; end if;
  if (new.is_active=false or new.approved=false) and exists(
    select 1 from public.patogh_events e
    where e.venue_id=new.id and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
  ) then raise exception 'VENUE_HAS_ACTIVE_EVENTS'; end if;
  return new;
end $$;
revoke all on function public.guard_booked_venue_capacity_v15() from public,anon,authenticated;
drop trigger if exists trg_guard_booked_venue_capacity_v15 on public.venues;
create trigger trg_guard_booked_venue_capacity_v15
before update of capacity,is_active,approved on public.venues
for each row execute function public.guard_booked_venue_capacity_v15();

create or replace function public.guard_booked_space_capacity_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if new.capacity_max < old.capacity_max or new.capacity_min > old.capacity_min
     or new.is_active=false or new.booking_mode='none' then
    if exists(
      select 1 from public.patogh_events e
      where e.venue_space_id=old.id
        and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
        and (e.capacity>new.capacity_max or e.capacity<new.capacity_min or new.is_active=false or new.booking_mode='none')
    ) then raise exception 'SPACE_HAS_ACTIVE_EVENTS'; end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_booked_space_capacity_v15() from public,anon,authenticated;
drop trigger if exists trg_guard_booked_space_capacity_v15 on public.venue_spaces;
create trigger trg_guard_booked_space_capacity_v15
before update of capacity_min,capacity_max,is_active,booking_mode on public.venue_spaces
for each row execute function public.guard_booked_space_capacity_v15();

create or replace function public.guard_venue_event_schedule_conflict_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_date text;
  v_time text;
  v_start integer;
  v_conflict boolean;
  v_venue_capacity integer;
  v_space_min integer;
  v_space_max integer;
  v_caps jsonb;
  v_duration_setting text;
begin
  if tg_op='INSERT' then
    v_duration_setting:=current_setting('patogh.venue_event_duration_minutes',true);
    if coalesce(v_duration_setting,'') ~ '^[0-9]{1,3}$' then
      new.duration_minutes:=v_duration_setting::integer;
    end if;
  end if;
  if tg_op='UPDATE' then
    if old.venue_id is not null and new.venue_id is not null
       and new.venue_id is distinct from old.venue_id then
      raise exception 'VENUE_CHANGE_REQUIRES_NEW_BOOKING_REQUEST';
    end if;
    if old.venue_id is not null and new.venue_id is not null
       and new.venue_space_id is distinct from old.venue_space_id then
      raise exception 'VENUE_SPACE_CHANGE_REQUIRES_HOST_APPROVAL';
    end if;
    if new.venue_id is not distinct from old.venue_id
       and new.venue_space_id is not distinct from old.venue_space_id
       and new.date_label is not distinct from old.date_label
       and new.time_label is not distinct from old.time_label
       and new.duration_minutes is not distinct from old.duration_minutes
       and new.capacity is not distinct from old.capacity then
      return new;
    end if;
  end if;
  if new.venue_id is null and new.venue_space_id is not null then
    raise exception 'VENUE_SPACE_REQUIRES_VENUE';
  end if;
  if new.venue_id is null or new.lifecycle_status in ('completed','archived','cancelled','rejected') then
    return new;
  end if;
  select v.capacity,coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb)
    into v_venue_capacity,v_caps
  from public.venues v
  left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
  where v.id=new.venue_id and v.approved=true and v.is_active=true;
  if not found then raise exception 'VENUE_NOT_AVAILABLE'; end if;
  if not exists(select 1 from public.venue_types active_type
    where active_type.id=coalesce((select v.venue_type_id from public.venues v where v.id=new.venue_id),'other')
      and active_type.is_active=true) then raise exception 'VENUE_TYPE_NOT_AVAILABLE'; end if;
  if coalesce((v_caps->>'event_booking')::boolean,true)=false then raise exception 'VENUE_EVENT_BOOKING_DISABLED'; end if;
  if coalesce(v_venue_capacity,0)>0 and new.capacity>v_venue_capacity then
    raise exception 'EVENT_CAPACITY_EXCEEDS_VENUE_CAPACITY';
  end if;
  if new.venue_space_id is not null then
    if coalesce((v_caps->>'spaces')::boolean,false)=false then raise exception 'VENUE_SPACES_NOT_SUPPORTED'; end if;
    select capacity_min,capacity_max into v_space_min,v_space_max
    from public.venue_spaces
    where id=new.venue_space_id and venue_id=new.venue_id and is_active=true and booking_mode='request';
    if not found then raise exception 'VENUE_SPACE_NOT_AVAILABLE'; end if;
    if new.capacity>v_space_max then raise exception 'EVENT_CAPACITY_EXCEEDS_SPACE_CAPACITY'; end if;
    if new.capacity<v_space_min then raise exception 'EVENT_CAPACITY_BELOW_SPACE_MINIMUM'; end if;
  end if;
  v_date:=public.normalize_venue_booking_date_v15(new.date_label);
  v_time:=public.normalize_venue_booking_time_v15(new.time_label);
  if v_date is null or v_time is null then raise exception 'VENUE_EVENT_SCHEDULE_NOT_BOOKABLE'; end if;
  v_start:=extract(hour from v_time::time)::integer*60+extract(minute from v_time::time)::integer;
  if v_start+coalesce(new.duration_minutes,120)>1440 then raise exception 'BOOKING_DURATION_CROSSES_MIDNIGHT'; end if;

  perform pg_advisory_xact_lock(hashtext('venue:'||new.venue_id::text)::bigint);
  select exists(
    select 1 from public.patogh_events e
    where e.venue_id=new.venue_id and e.id<>new.id
      and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
      and public.normalize_venue_booking_date_v15(e.date_label)=v_date
      and public.normalize_venue_booking_time_v15(e.time_label) is not null
      and (new.venue_space_id is null or e.venue_space_id is null or e.venue_space_id=new.venue_space_id)
      and v_start < (extract(hour from public.normalize_venue_booking_time_v15(e.time_label)::time)::integer*60+
        extract(minute from public.normalize_venue_booking_time_v15(e.time_label)::time)::integer)+coalesce(e.duration_minutes,120)
      and (extract(hour from public.normalize_venue_booking_time_v15(e.time_label)::time)::integer*60+
        extract(minute from public.normalize_venue_booking_time_v15(e.time_label)::time)::integer) < v_start+coalesce(new.duration_minutes,120)
  ) into v_conflict;
  if v_conflict then raise exception 'VENUE_SCHEDULE_CONFLICT'; end if;
  return new;
end $$;
revoke all on function public.guard_venue_event_schedule_conflict_v15() from public,anon,authenticated;
drop trigger if exists trg_guard_venue_event_schedule_conflict_v15 on public.patogh_events;
create trigger trg_guard_venue_event_schedule_conflict_v15
before insert or update of venue_id,venue_space_id,date_label,time_label,duration_minutes,capacity,lifecycle_status
on public.patogh_events
for each row execute function public.guard_venue_event_schedule_conflict_v15();


create or replace function public.sync_accepted_venue_request_schedule_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_owner uuid;
begin
  if old.venue_id is not null and new.venue_id=old.venue_id
     and (
       new.date_label is distinct from old.date_label
       or new.time_label is distinct from old.time_label
       or new.duration_minutes is distinct from old.duration_minutes
       or new.capacity is distinct from old.capacity
     ) then
    update public.venue_booking_requests_v15
    set date_key=public.normalize_venue_booking_date_v15(new.date_label),
        start_time=public.normalize_venue_booking_time_v15(new.time_label)::time,
        duration_minutes=new.duration_minutes,attendee_capacity=new.capacity,updated_at=now()
    where event_id=new.id and status='accepted'
    returning venue_owner_id into v_owner;
    if v_owner is not null then
      insert into public.notifications(user_id,title,body,data)
      values(v_owner,'زمان یا ظرفیت رویداد تغییر کرد',
        'برگزارکننده زمان، مدت یا ظرفیت رویداد دارای مکان تأییدشده را تغییر داده است.',
        jsonb_build_object('type','venue_booking_schedule_updated','event_id',new.id));
    end if;
  end if;
  return new;
end $$;
revoke all on function public.sync_accepted_venue_request_schedule_v15() from public,anon,authenticated;
drop trigger if exists trg_sync_accepted_venue_request_schedule_v15 on public.patogh_events;
create trigger trg_sync_accepted_venue_request_schedule_v15
after update of date_label,time_label,duration_minutes,capacity on public.patogh_events
for each row execute function public.sync_accepted_venue_request_schedule_v15();

create or replace function public.cancel_pending_venue_requests_on_event_cancel_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare r record;
begin
  if new.lifecycle_status in ('cancelled','rejected') and old.lifecycle_status is distinct from new.lifecycle_status then
    for r in
      update public.venue_booking_requests_v15
      set status='cancelled',host_response_note=case when new.lifecycle_status='rejected' then 'رویداد توسط ادمین رد شد' else 'رویداد لغو شد' end,
          responded_at=now(),updated_at=now()
      where event_id=new.id and status='pending'
      returning id,venue_owner_id,organizer_user_id,event_id
    loop
      insert into public.notifications(user_id,title,body,data)
      values(r.venue_owner_id,'درخواست میزبانی لغو شد',
        'رویداد مرتبط با درخواست میزبانی لغو یا رد شده است.',
        jsonb_build_object('type','venue_booking_cancelled','request_id',r.id,'event_id',r.event_id));
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.cancel_pending_venue_requests_on_event_cancel_v15() from public,anon,authenticated;
drop trigger if exists trg_cancel_pending_venue_requests_on_event_cancel_v15 on public.patogh_events;
create trigger trg_cancel_pending_venue_requests_on_event_cancel_v15
after update of lifecycle_status on public.patogh_events
for each row execute function public.cancel_pending_venue_requests_on_event_cancel_v15();

revoke all on function public.normalize_venue_booking_date_v15(text) from public,anon,authenticated;
revoke all on function public.normalize_venue_booking_time_v15(text) from public,anon,authenticated;
revoke all on function public.list_public_bookable_venues_v15(text,text,integer) from public,anon;
revoke all on function public.list_public_bookable_venue_spaces_v15(uuid) from public,anon;
revoke all on function public.create_venue_event_with_duration_v15(jsonb,jsonb,text,uuid,uuid,integer) from public,anon;
revoke all on function public.create_venue_booking_request_v15(text,uuid,uuid,integer,text) from public,anon;
revoke all on function public.create_organizer_event_with_venue_request_v15(jsonb,jsonb,text,uuid,uuid,integer,text) from public,anon;
revoke all on function public.list_my_events_eligible_for_venue_request_v15() from public,anon;
revoke all on function public.list_my_incoming_venue_booking_requests_v15() from public,anon;
revoke all on function public.list_my_outgoing_venue_booking_requests_v15() from public,anon;
revoke all on function public.respond_venue_booking_request_v15(uuid,text,text) from public,anon;
revoke all on function public.cancel_my_venue_booking_request_v15(uuid,text) from public,anon;
revoke all on function public.withdraw_my_venue_booking_request_v15(uuid,text) from public,anon;

grant execute on function public.list_public_bookable_venues_v15(text,text,integer) to authenticated;
grant execute on function public.list_public_bookable_venue_spaces_v15(uuid) to authenticated;
grant execute on function public.create_venue_event_with_duration_v15(jsonb,jsonb,text,uuid,uuid,integer) to authenticated;
grant execute on function public.create_venue_booking_request_v15(text,uuid,uuid,integer,text) to authenticated;
grant execute on function public.create_organizer_event_with_venue_request_v15(jsonb,jsonb,text,uuid,uuid,integer,text) to authenticated;
grant execute on function public.list_my_events_eligible_for_venue_request_v15() to authenticated;
grant execute on function public.list_my_incoming_venue_booking_requests_v15() to authenticated;
grant execute on function public.list_my_outgoing_venue_booking_requests_v15() to authenticated;
grant execute on function public.respond_venue_booking_request_v15(uuid,text,text) to authenticated;
grant execute on function public.cancel_my_venue_booking_request_v15(uuid,text) to authenticated;
grant execute on function public.withdraw_my_venue_booking_request_v15(uuid,text) to authenticated;

drop trigger if exists trg_sync_pulse_venue_booking_requests_v15 on public.venue_booking_requests_v15;
create trigger trg_sync_pulse_venue_booking_requests_v15
after insert or update or delete on public.venue_booking_requests_v15
for each statement execute function public.touch_module_sync_pulse_v14('event_operations');

commit;
