-- Patogh V14 Batch 3 / Part A: membership clubs and conference operations.
-- Apply after 20261214170000_v14_surprise_payments_golrizon.sql on Staging only.
begin;

alter table public.patogh_events
  add column if not exists event_mode text not null default 'community';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname='patogh_events_event_mode_v14_check'
      and conrelid='public.patogh_events'::regclass
  ) then
    alter table public.patogh_events
      add constraint patogh_events_event_mode_v14_check
      check (event_mode in ('community','private_family','conference','corporate','sponsored'));
  end if;
end $$;

create table if not exists public.membership_clubs (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references auth.users(id) on delete set null,
  title text not null,
  description text not null default '',
  monthly_price bigint not null default 0,
  visibility text not null default 'public',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.club_memberships (
  club_id uuid not null references public.membership_clubs(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'active' check (status in ('pending','active','cancelled','expired')),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  primary key(club_id,user_id)
);

create table if not exists public.conference_details (
  event_id text primary key references public.patogh_events(id) on delete cascade,
  registration_open boolean not null default true,
  certificate_enabled boolean not null default false,
  sponsor_booths_enabled boolean not null default false,
  agenda_public boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.conference_ticket_tiers (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  title text not null,
  price bigint not null default 0,
  capacity integer,
  benefits jsonb not null default '[]'::jsonb,
  active boolean not null default true
);

create table if not exists public.conference_sessions (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  title text not null,
  starts_at timestamptz,
  ends_at timestamptz,
  room_label text,
  description text
);

create table if not exists public.conference_speakers (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  name text not null,
  title text,
  bio text,
  avatar_object_key text,
  social_links jsonb not null default '[]'::jsonb
);

create table if not exists public.conference_registrations (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null,
  ticket_tier_id uuid references public.conference_ticket_tiers(id) on delete set null,
  registration_code text not null unique,
  checked_in_at timestamptz,
  certificate_object_key text,
  created_at timestamptz not null default now()
);

alter table public.membership_clubs
  add column if not exists benefits jsonb not null default '[]'::jsonb,
  add column if not exists max_members integer,
  add column if not exists updated_at timestamptz not null default now();

alter table public.conference_registrations
  add column if not exists registration_status text not null default 'active',
  add column if not exists updated_at timestamptz not null default now();

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'conference_registrations_status_v14_check'
      and conrelid = 'public.conference_registrations'::regclass
  ) then
    alter table public.conference_registrations
      add constraint conference_registrations_status_v14_check
      check (registration_status in ('active','cancelled','waitlisted'));
  end if;
end $$;

create index if not exists membership_clubs_active_created_v14_idx
  on public.membership_clubs(active, created_at desc);
create index if not exists club_memberships_user_status_v14_idx
  on public.club_memberships(user_id, status, ends_at);
create index if not exists conference_registrations_event_status_v14_idx
  on public.conference_registrations(event_id, registration_status, created_at);
create index if not exists conference_ticket_tiers_event_active_v14_idx
  on public.conference_ticket_tiers(event_id, active);

alter table public.membership_clubs enable row level security;
alter table public.club_memberships enable row level security;
alter table public.conference_details enable row level security;
alter table public.conference_ticket_tiers enable row level security;
alter table public.conference_sessions enable row level security;
alter table public.conference_speakers enable row level security;
alter table public.conference_registrations enable row level security;

drop policy if exists clubs_public_read on public.membership_clubs;
drop policy if exists club_members_self on public.club_memberships;
drop policy if exists conference_details_public_read_v14 on public.conference_details;
drop policy if exists conference_tiers_public_read_v14 on public.conference_ticket_tiers;
drop policy if exists conference_sessions_public_read_v14 on public.conference_sessions;
drop policy if exists conference_speakers_public_read_v14 on public.conference_speakers;
drop policy if exists "conference_sessions_public_read" on public.conference_sessions;
drop policy if exists "conference_speakers_public_read" on public.conference_speakers;
drop policy if exists conference_registrations_self_read_v14 on public.conference_registrations;

revoke all on public.membership_clubs, public.club_memberships,
  public.conference_details, public.conference_ticket_tiers,
  public.conference_sessions, public.conference_speakers,
  public.conference_registrations from public, anon, authenticated;

create or replace function public.list_membership_clubs_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'id', c.id,
    'title', c.title,
    'description', c.description,
    'monthly_price', c.monthly_price,
    'visibility', c.visibility,
    'benefits', c.benefits,
    'max_members', c.max_members,
    'member_count', (
      select count(*)::integer from public.club_memberships cm
      where cm.club_id = c.id and cm.status = 'active'
        and (cm.ends_at is null or cm.ends_at > now())
    ),
    'joined', exists (
      select 1 from public.club_memberships cm
      where cm.club_id = c.id and cm.user_id = v_uid
        and cm.status = 'active' and (cm.ends_at is null or cm.ends_at > now())
    ),
    'membership_status', (
      select cm.status from public.club_memberships cm
      where cm.club_id = c.id and cm.user_id = v_uid
      limit 1
    ),
    'is_owner', c.owner_id = v_uid
  )
  from public.membership_clubs c
  where c.active = true
    and (
      c.visibility = 'public'
      or c.owner_id = v_uid
      or exists (
        select 1 from public.club_memberships cm
        where cm.club_id = c.id and cm.user_id = v_uid
      )
      or public.is_admin()
    )
  order by c.created_at desc;
end;
$$;

create or replace function public.create_membership_club_v14(
  p_title text,
  p_description text,
  p_monthly_price bigint default 0,
  p_benefits jsonb default '[]'::jsonb,
  p_max_members integer default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_admin() and not exists (
    select 1 from public.user_roles
    where user_id = v_uid and role = 'organizer' and status = 'active'
  ) then raise exception 'ACTIVE_ORGANIZER_OR_ADMIN_REQUIRED'; end if;
  if length(trim(coalesce(p_title,''))) not between 3 and 100 then raise exception 'INVALID_CLUB_TITLE'; end if;
  if coalesce(p_monthly_price,0) < 0 or coalesce(p_monthly_price,0) > 10000000000 then
    raise exception 'INVALID_CLUB_PRICE';
  end if;
  if coalesce(p_monthly_price,0) > 0 then
    raise exception 'PAID_CLUB_CREATION_DISABLED_UNTIL_PAYMENT_FLOW';
  end if;
  if p_max_members is not null and p_max_members not between 1 and 1000000 then
    raise exception 'INVALID_CLUB_CAPACITY';
  end if;
  if p_benefits is not null and jsonb_typeof(p_benefits) <> 'array' then
    raise exception 'INVALID_CLUB_BENEFITS';
  end if;
  insert into public.membership_clubs(
    owner_id,title,description,monthly_price,visibility,active,benefits,max_members,updated_at
  ) values (
    v_uid,trim(p_title),coalesce(trim(p_description),''),coalesce(p_monthly_price,0),
    'public',true,coalesce(p_benefits,'[]'::jsonb),p_max_members,now()
  ) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.join_membership_club_v14(p_club_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_club public.membership_clubs%rowtype; v_count integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_club from public.membership_clubs
    where id = p_club_id and active = true for update;
  if not found then raise exception 'CLUB_NOT_AVAILABLE'; end if;
  if v_club.monthly_price > 0 then
    return jsonb_build_object(
      'status','payment_required',
      'club_id',v_club.id,
      'amount',v_club.monthly_price,
      'message','PAID_CLUB_PAYMENT_FLOW_NOT_ENABLED'
    );
  end if;
  select count(*)::integer into v_count from public.club_memberships
    where club_id = p_club_id and status = 'active'
      and (ends_at is null or ends_at > now());
  if v_club.max_members is not null and v_count >= v_club.max_members
     and not exists(select 1 from public.club_memberships where club_id=p_club_id and user_id=v_uid and status='active') then
    raise exception 'CLUB_CAPACITY_REACHED';
  end if;
  insert into public.club_memberships(club_id,user_id,status,starts_at,ends_at)
  values(p_club_id,v_uid,'active',now(),null)
  on conflict(club_id,user_id) do update
    set status='active',starts_at=now(),ends_at=null;
  return jsonb_build_object('status','active','club_id',p_club_id);
end;
$$;

create or replace function public.leave_membership_club_v14(p_club_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.club_memberships set status='cancelled',ends_at=now()
    where club_id=p_club_id and user_id=v_uid and status='active';
  if not found then raise exception 'ACTIVE_MEMBERSHIP_NOT_FOUND'; end if;
  return jsonb_build_object('status','cancelled','club_id',p_club_id);
end;
$$;

create or replace function public.list_conferences_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'event_id',e.id,
    'title',e.title,
    'subtitle',e.subtitle,
    'description',e.description,
    'city',e.area,
    'date_label',e.date_label,
    'time_label',e.time_label,
    'capacity',e.capacity,
    'registered',(
      select count(*)::integer from public.conference_registrations r
      where r.event_id=e.id and r.registration_status='active'
    ),
    'registration_open',coalesce(d.registration_open,false),
    'certificate_enabled',coalesce(d.certificate_enabled,false),
    'sponsor_booths_enabled',coalesce(d.sponsor_booths_enabled,false),
    'agenda_public',coalesce(d.agenda_public,true),
    'ticket_tiers',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',t.id,'title',t.title,'price',t.price,'capacity',t.capacity,
        'benefits',t.benefits,'active',t.active
      ) order by t.price,t.title)
      from public.conference_ticket_tiers t
      where t.event_id=e.id and t.active=true
    ),'[]'::jsonb),
    'speakers',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',s.id,'name',s.name,'title',s.title,'bio',s.bio
      ) order by s.name)
      from public.conference_speakers s where s.event_id=e.id
    ),'[]'::jsonb),
    'sessions',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',s.id,'title',s.title,'starts_at',s.starts_at,
        'ends_at',s.ends_at,'room_label',s.room_label,'description',s.description
      ) order by s.starts_at nulls last,s.title)
      from public.conference_sessions s where s.event_id=e.id
    ),'[]'::jsonb),
    'my_registration',(
      select jsonb_build_object(
        'id',r.id,'registration_code',r.registration_code,
        'status',r.registration_status,'checked_in_at',r.checked_in_at,
        'ticket_tier_id',r.ticket_tier_id
      )
      from public.conference_registrations r
      where r.event_id=e.id and r.user_id=v_uid
      order by r.created_at desc limit 1
    ),
    'is_host',e.host_id=v_uid,
    'can_manage',e.host_id=v_uid or public.is_admin(),
    'can_checkin',e.host_id=v_uid or public.is_admin() or exists(
      select 1 from public.event_staff st where st.event_id=e.id and st.user_id=v_uid
    )
  )
  from public.patogh_events e
  left join public.conference_details d on d.event_id=e.id
  where e.event_mode='conference' and e.published=true
    and (coalesce(d.registration_open,false)=true or e.host_id=v_uid or public.is_admin())
  order by e.created_at desc;
end;
$$;

create or replace function public.register_conference_v14(
  p_event_id text,
  p_ticket_tier_id uuid default null
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_detail public.conference_details%rowtype;
  v_tier public.conference_ticket_tiers%rowtype;
  v_existing public.conference_registrations%rowtype;
  v_count integer;
  v_code text;
  v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events
    where id=p_event_id and event_mode='conference' and published=true for update;
  if not found then raise exception 'CONFERENCE_NOT_AVAILABLE'; end if;
  if coalesce(v_event.price,0)>0 then
    return jsonb_build_object('status','payment_required','amount',v_event.price,
      'message','CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED');
  end if;
  select * into v_detail from public.conference_details where event_id=p_event_id;
  if not found or v_detail.registration_open is not true then raise exception 'CONFERENCE_REGISTRATION_CLOSED'; end if;
  select * into v_existing from public.conference_registrations
    where event_id=p_event_id and user_id=v_uid and registration_status='active'
    order by created_at desc limit 1;
  if found then
    return jsonb_build_object('status','already_registered','registration_id',v_existing.id,
      'registration_code',v_existing.registration_code,'checked_in_at',v_existing.checked_in_at);
  end if;
  if exists(
    select 1 from public.reservations r
    where r.event_id=p_event_id and r.user_id=v_uid
      and r.status in ('reserved','confirmed')
  ) then raise exception 'CONFERENCE_USE_TICKET_REGISTRATION_ONLY'; end if;
  if p_ticket_tier_id is not null then
    select * into v_tier from public.conference_ticket_tiers
      where id=p_ticket_tier_id and event_id=p_event_id and active=true;
    if not found then raise exception 'CONFERENCE_TICKET_NOT_AVAILABLE'; end if;
  else
    select * into v_tier from public.conference_ticket_tiers
      where event_id=p_event_id and active=true and price=0
      order by title limit 1;
  end if;
  if v_tier.id is not null and v_tier.price > 0 then
    return jsonb_build_object('status','payment_required','amount',v_tier.price,
      'message','CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED');
  end if;
  if v_tier.id is not null and v_tier.capacity is not null then
    select count(*)::integer into v_count from public.conference_registrations
      where event_id=p_event_id and ticket_tier_id=v_tier.id and registration_status='active';
    if v_count>=v_tier.capacity then raise exception 'CONFERENCE_TICKET_CAPACITY_REACHED'; end if;
  end if;
  select count(*)::integer into v_count from public.conference_registrations
    where event_id=p_event_id and registration_status='active';
  v_count := v_count + (
    select count(*)::integer from public.reservations r
    where r.event_id=p_event_id and r.status in ('reserved','confirmed')
  );
  if v_count >= v_event.capacity then raise exception 'CONFERENCE_CAPACITY_REACHED'; end if;
  v_code := 'PTG-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12));
  insert into public.conference_registrations(
    event_id,user_id,ticket_tier_id,registration_code,registration_status,updated_at
  ) values (
    p_event_id,v_uid,v_tier.id,v_code,'active',now()
  ) returning id into v_id;
  return jsonb_build_object('status','registered','registration_id',v_id,'registration_code',v_code);
end;
$$;

create or replace function public.list_my_conference_registrations_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'registration_id',r.id,'event_id',r.event_id,'title',e.title,
    'date_label',e.date_label,'city',e.area,'registration_code',r.registration_code,
    'status',r.registration_status,'checked_in_at',r.checked_in_at,
    'ticket_title',t.title,'ticket_price',coalesce(t.price,0)
  )
  from public.conference_registrations r
  join public.patogh_events e on e.id=r.event_id
  left join public.conference_ticket_tiers t on t.id=r.ticket_tier_id
  where r.user_id=v_uid and r.registration_status='active'
  order by r.created_at desc;
end;
$$;

create or replace function public.checkin_conference_registration_v14(p_registration_code text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_reg public.conference_registrations%rowtype; v_event public.patogh_events%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_reg from public.conference_registrations
    where upper(registration_code)=upper(trim(p_registration_code))
      and registration_status='active' for update;
  if not found then raise exception 'CONFERENCE_REGISTRATION_NOT_FOUND'; end if;
  select * into v_event from public.patogh_events where id=v_reg.event_id;
  if not (
    public.is_admin()
    or v_event.host_id=v_uid
    or exists(select 1 from public.event_staff s where s.event_id=v_event.id and s.user_id=v_uid)
  ) then raise exception 'CONFERENCE_CHECKIN_FORBIDDEN'; end if;
  if v_reg.checked_in_at is not null then
    return jsonb_build_object('status','already_checked_in','event_id',v_event.id,
      'registration_code',v_reg.registration_code,'checked_in_at',v_reg.checked_in_at);
  end if;
  update public.conference_registrations set checked_in_at=now(),updated_at=now()
    where id=v_reg.id;
  return jsonb_build_object('status','checked_in','event_id',v_event.id,
    'registration_code',v_reg.registration_code,'checked_in_at',now());
end;
$$;

create or replace function public.configure_conference_event_v14(p_event_id text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_event public.patogh_events%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found or not (v_event.host_id=v_uid or public.is_admin()) then
    raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED';
  end if;
  if coalesce(v_event.price,0)>0 then
    raise exception 'CONFERENCE_EVENT_PRICE_NOT_SUPPORTED_UNTIL_PAYMENT_FLOW';
  end if;
  if not public.is_admin() and not exists(
    select 1 from public.user_roles
    where user_id=v_uid and role in ('venue','organizer') and status='active'
  ) then raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED'; end if;
  update public.patogh_events set event_mode='conference' where id=p_event_id;
  insert into public.conference_details(event_id,registration_open,certificate_enabled,sponsor_booths_enabled,agenda_public)
    values(p_event_id,true,false,false,true)
    on conflict(event_id) do nothing;
  if not exists(select 1 from public.conference_ticket_tiers where event_id=p_event_id and active=true) then
    insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
      values(p_event_id,'بلیت عادی',0,v_event.capacity,'[]'::jsonb,true);
  end if;
  return jsonb_build_object('event_id',p_event_id,'event_mode','conference','registration_open',true);
end;
$$;

create or replace function public.add_conference_ticket_tier_v14(
  p_event_id text,
  p_title text,
  p_capacity integer,
  p_benefits jsonb default '[]'::jsonb
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid; v_capacity integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select capacity into v_capacity from public.patogh_events
    where id=p_event_id and host_id=v_uid and event_mode='conference' for update;
  if not found and not public.is_admin() then raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED'; end if;
  if length(trim(coalesce(p_title,''))) not between 2 and 80 then raise exception 'INVALID_TICKET_TITLE'; end if;
  if p_capacity is not null and p_capacity not between 1 and 100000 then raise exception 'INVALID_TICKET_CAPACITY'; end if;
  if p_benefits is not null and jsonb_typeof(p_benefits)<>'array' then raise exception 'INVALID_TICKET_BENEFITS'; end if;
  insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
    values(p_event_id,trim(p_title),0,p_capacity,coalesce(p_benefits,'[]'::jsonb),true)
    returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.add_conference_speaker_v14(
  p_event_id text,
  p_name text,
  p_title text,
  p_bio text
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_events e where e.id=p_event_id and e.event_mode='conference'
    and (e.host_id=v_uid or public.is_admin())) then raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED'; end if;
  if length(trim(coalesce(p_name,''))) not between 2 and 120 then raise exception 'INVALID_SPEAKER_NAME'; end if;
  insert into public.conference_speakers(event_id,name,title,bio)
    values(p_event_id,trim(p_name),nullif(trim(coalesce(p_title,'')),''),nullif(trim(coalesce(p_bio,'')),''))
    returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.add_conference_session_v14(
  p_event_id text,
  p_title text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_room_label text,
  p_description text
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_events e where e.id=p_event_id and e.event_mode='conference'
    and (e.host_id=v_uid or public.is_admin())) then raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED'; end if;
  if length(trim(coalesce(p_title,''))) not between 2 and 160 then raise exception 'INVALID_SESSION_TITLE'; end if;
  if p_starts_at is not null and p_ends_at is not null and p_ends_at<=p_starts_at then
    raise exception 'INVALID_SESSION_TIME_RANGE';
  end if;
  insert into public.conference_sessions(event_id,title,starts_at,ends_at,room_label,description)
    values(p_event_id,trim(p_title),p_starts_at,p_ends_at,
      nullif(trim(coalesce(p_room_label,'')),''),nullif(trim(coalesce(p_description,'')),''))
    returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.set_conference_registration_open_v14(
  p_event_id text,
  p_open boolean
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_events e where e.id=p_event_id and e.event_mode='conference'
    and (e.host_id=v_uid or public.is_admin())) then raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED'; end if;
  update public.conference_details set registration_open=coalesce(p_open,false)
    where event_id=p_event_id;
  if not found then raise exception 'CONFERENCE_DETAILS_NOT_FOUND'; end if;
end;
$$;

revoke all on function public.list_membership_clubs_v14() from public, anon;
revoke all on function public.configure_conference_event_v14(text) from public, anon;
revoke all on function public.add_conference_ticket_tier_v14(text,text,integer,jsonb) from public, anon;
revoke all on function public.add_conference_speaker_v14(text,text,text,text) from public, anon;
revoke all on function public.add_conference_session_v14(text,text,timestamptz,timestamptz,text,text) from public, anon;
revoke all on function public.set_conference_registration_open_v14(text,boolean) from public, anon;
revoke all on function public.create_membership_club_v14(text,text,bigint,jsonb,integer) from public, anon;
revoke all on function public.join_membership_club_v14(uuid) from public, anon;
revoke all on function public.leave_membership_club_v14(uuid) from public, anon;
revoke all on function public.list_conferences_v14() from public, anon;
revoke all on function public.register_conference_v14(text,uuid) from public, anon;
revoke all on function public.list_my_conference_registrations_v14() from public, anon;
revoke all on function public.checkin_conference_registration_v14(text) from public, anon;
grant execute on function public.list_membership_clubs_v14() to authenticated;
grant execute on function public.configure_conference_event_v14(text) to authenticated;
grant execute on function public.add_conference_ticket_tier_v14(text,text,integer,jsonb) to authenticated;
grant execute on function public.add_conference_speaker_v14(text,text,text,text) to authenticated;
grant execute on function public.add_conference_session_v14(text,text,timestamptz,timestamptz,text,text) to authenticated;
grant execute on function public.set_conference_registration_open_v14(text,boolean) to authenticated;
grant execute on function public.create_membership_club_v14(text,text,bigint,jsonb,integer) to authenticated;
grant execute on function public.join_membership_club_v14(uuid) to authenticated;
grant execute on function public.leave_membership_club_v14(uuid) to authenticated;
grant execute on function public.list_conferences_v14() to authenticated;
grant execute on function public.register_conference_v14(text,uuid) to authenticated;
grant execute on function public.list_my_conference_registrations_v14() to authenticated;
grant execute on function public.checkin_conference_registration_v14(text) to authenticated;

commit;
