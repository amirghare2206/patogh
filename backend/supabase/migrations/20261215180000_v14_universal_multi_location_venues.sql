-- PATOQ V14: universal host architecture.
-- A host account can manage multiple businesses, locations and bookable spaces.
-- Venue type capabilities are data-driven; new categories do not require code changes.
-- Apply to Staging only after backup and after migrations through 20261215170000.
begin;

-- ---------------------------------------------------------------------------
-- 1) Business/brand layer, physical locations and bookable spaces.
-- ---------------------------------------------------------------------------
create table if not exists public.venue_businesses (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  legal_name text not null default '',
  description text not null default '',
  website text not null default '',
  contact_phone text not null default '',
  is_primary boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (char_length(trim(name)) between 2 and 160)
);

create unique index if not exists venue_businesses_one_primary_per_owner_v15
  on public.venue_businesses(owner_id) where is_primary=true and is_active=true;
create unique index if not exists venue_businesses_owner_name_active_v15
  on public.venue_businesses(owner_id,lower(name)) where is_active=true;
create index if not exists venue_businesses_owner_active_v15
  on public.venue_businesses(owner_id,is_active,created_at);

alter table public.venues
  add column if not exists business_id uuid references public.venue_businesses(id) on delete set null,
  add column if not exists province text not null default '',
  add column if not exists custom_type_label text not null default '',
  add column if not exists is_primary boolean not null default false,
  add column if not exists is_active boolean not null default true,
  add column if not exists branch_code text not null default '',
  add column if not exists contact_phone text not null default '',
  add column if not exists website text not null default '',
  add column if not exists latitude numeric(10,7),
  add column if not exists longitude numeric(10,7),
  add column if not exists booking_mode text not null default 'request',
  add column if not exists capabilities jsonb not null default '{}'::jsonb,
  add column if not exists operating_hours jsonb not null default '{}'::jsonb,
  add column if not exists public_gallery text[] not null default '{}';

alter table public.venue_types
  add column if not exists description text not null default '',
  add column if not exists capabilities jsonb not null default '{}'::jsonb,
  add column if not exists icon_key text not null default 'storefront';

create table if not exists public.venue_spaces (
  id uuid primary key default gen_random_uuid(),
  venue_id uuid not null references public.venues(id) on delete cascade,
  name text not null,
  space_type text not null default 'general',
  description text not null default '',
  capacity_min integer not null default 1 check (capacity_min>=0),
  capacity_max integer not null default 1 check (capacity_max>=1),
  amenities text[] not null default '{}',
  equipment jsonb not null default '[]'::jsonb,
  seating_layout jsonb not null default '{}'::jsonb,
  booking_mode text not null default 'request',
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (char_length(trim(name)) between 2 and 120),
  check (capacity_max>=capacity_min),
  check (booking_mode in ('request','time_slot','table','seat','ticket','none')),
  check (jsonb_typeof(equipment) in ('array','object')),
  check (jsonb_typeof(seating_layout)='object')
);
alter table public.venues drop constraint if exists venues_booking_mode_v15_check;
alter table public.venues add constraint venues_booking_mode_v15_check
  check (booking_mode in ('request','none'));
alter table public.venue_spaces drop constraint if exists venue_spaces_booking_mode_check;
alter table public.venue_spaces add constraint venue_spaces_booking_mode_check
  check (booking_mode in ('request','none'));

create index if not exists venue_spaces_venue_active_v15
  on public.venue_spaces(venue_id,is_active,sort_order);
create unique index if not exists venue_spaces_unique_name_v15
  on public.venue_spaces(venue_id,lower(name)) where is_active=true;

alter table public.patogh_events
  add column if not exists venue_space_id uuid references public.venue_spaces(id) on delete set null;
create index if not exists patogh_events_venue_space_v15_idx
  on public.patogh_events(venue_space_id,lifecycle_status,created_at desc)
  where venue_space_id is not null;

-- ---------------------------------------------------------------------------
-- 2) Expand the data catalog. Capabilities are JSON data, not hard-coded UI types.
-- ---------------------------------------------------------------------------
update public.venue_types
set capabilities = case
  when id in ('cafe','restaurant') then '{"event_booking":true,"ticketing":false,"seating":true,"food_menu":true,"catering":true,"time_slots":true,"spaces":true,"equipment":false,"age_policy":true,"table_booking":true}'::jsonb
  when id in ('hotel','ecolodge') then '{"event_booking":true,"ticketing":true,"seating":true,"food_menu":true,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}'::jsonb
  when id in ('mosque','historic','education','kindergarten','artworkshop','playhouse') then '{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}'::jsonb
  when id in ('amusement','gameclub','escape','sports') then '{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}'::jsonb
  when id in ('cowork','conference') then '{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}'::jsonb
  else '{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":false,"age_policy":true}'::jsonb
end
where capabilities='{}'::jsonb;

insert into public.venue_types(id,title,group_title,family_friendly,child_friendly,is_active,sort_order,description,capabilities,icon_key)
values
 ('cinema','سینما','فرهنگ و هنر',true,true,true,17,'سالن‌های نمایش، اکران و نشست نقد فیلم','{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','clapperboard'),
 ('theater','تئاتر و سالن نمایش','فرهنگ و هنر',true,true,true,18,'سالن نمایش، اجرا و رویدادهای صحنه‌ای','{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','drama'),
 ('gallery','گالری هنری','فرهنگ و هنر',true,true,true,19,'گالری و فضای نمایش آثار هنری','{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','image'),
 ('museum','موزه','فرهنگ و هنر',true,true,true,20,'موزه و فضای فرهنگی و تاریخی','{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','landmark'),
 ('park','پارک و فضای عمومی','فضای باز و طبیعت',true,true,true,21,'پارک و فضای عمومی قابل استفاده برای رویداد','{"event_booking":true,"ticketing":false,"seating":false,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":false,"age_policy":true}','trees'),
 ('garden','باغ و باغ‌تالار','فضای باز و طبیعت',true,true,true,22,'باغ، باغ‌تالار و فضای سبز رویداد','{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','trees'),
 ('wedding_hall','تالار و سالن پذیرایی','رویداد و پذیرایی',true,true,true,23,'تالار، سالن جشن و پذیرایی','{"event_booking":true,"ticketing":false,"seating":true,"food_menu":true,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','party-popper'),
 ('library','کتابخانه','آموزش و اجتماع',true,true,true,24,'کتابخانه و فضای مطالعه و نشست','{"event_booking":true,"ticketing":false,"seating":true,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','book-open'),
 ('studio','استودیو و فضای تولید','کسب‌وکار و خلاقیت',false,false,true,25,'استودیو، فضای تولید و کارگاه تخصصی','{"event_booking":true,"ticketing":false,"seating":false,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','camera'),
 ('university','دانشگاه و مرکز علمی','آموزش و اجتماع',true,true,true,26,'دانشگاه، مرکز علمی و فضای آموزشی','{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','graduation-cap'),
 ('community_center','فرهنگسرا و مرکز اجتماعی','آموزش و اجتماع',true,true,true,27,'فرهنگسرا، خانه فرهنگ و مرکز اجتماعی','{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','users'),
 ('rooftop','روف‌گاردن و فضای بام','فضای باز و طبیعت',true,true,true,28,'روف‌گاردن و فضای باز شهری','{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":false,"age_policy":true}','building-2'),
 ('beach','ساحل و فضای ساحلی','فضای باز و طبیعت',true,true,true,29,'فضای ساحلی و تفریحات کنار آب','{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":false,"age_policy":true}','waves'),
 ('aquarium','آکواریوم و مجموعه حیات‌وحش','فرهنگ و تفریح',true,true,true,30,'آکواریوم و مجموعه‌های بازدید و آموزش','{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','fish'),
 ('shopping_center','مرکز خرید و پاساژ','تجاری و عمومی',true,true,true,31,'مرکز خرید، پاساژ و فضای تجاری رویداد','{"event_booking":true,"ticketing":false,"seating":false,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":false,"age_policy":true}','shopping-bag'),
 ('farm','مزرعه و فضای کشاورزی','فضای باز و طبیعت',true,true,true,32,'مزرعه، باغ کشاورزی و تجربه‌های روستایی','{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','wheat'),
 ('sports_field','زمین و مجموعه ورزشی روباز','ورزش و تفریح',true,true,true,33,'زمین فوتبال، زمین بازی و مجموعه ورزشی روباز','{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','trophy'),
 ('pool','استخر و مجموعه آبی','ورزش و تفریح',true,true,true,34,'استخر، مجموعه آبی و تفریحات آبی','{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','waves'),
 ('camp','کمپ و اقامتگاه طبیعت','فضای باز و طبیعت',true,true,true,35,'کمپ، اردوگاه و اقامتگاه طبیعت‌گردی','{"event_booking":true,"ticketing":true,"seating":false,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','tent'),
 ('cultural_center','مرکز فرهنگی و هنری','فرهنگ و هنر',true,true,true,36,'مرکز فرهنگی، خانه هنرمندان و فضای اجرای برنامه','{"event_booking":true,"ticketing":true,"seating":true,"food_menu":false,"catering":true,"time_slots":true,"spaces":true,"equipment":true,"age_policy":true}','landmark'),
 ('private_residence','خانه و فضای خصوصی','سایر',true,true,true,37,'خانه، ویلا یا فضای خصوصی قابل میزبانی','{"event_booking":true,"ticketing":false,"seating":true,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":false,"age_policy":true}','house'),
 ('other','سایر فضاهای قابل میزبانی','سایر',true,true,true,999,'هر مکان دیگری که امکان میزبانی رویداد دارد','{"event_booking":true,"ticketing":false,"seating":false,"food_menu":false,"catering":false,"time_slots":true,"spaces":true,"equipment":false,"age_policy":true}','map-pin')
on conflict(id) do update set
 title=excluded.title,group_title=excluded.group_title,
 description=excluded.description,capabilities=excluded.capabilities,
 icon_key=excluded.icon_key,is_active=true,sort_order=excluded.sort_order;

-- Backfill one business/brand for each existing host and preserve every existing location.
insert into public.venue_businesses(owner_id,name,description,website,contact_phone,is_primary,is_active)
select vp.user_id,coalesce(nullif(trim(vp.business_name),''),'مجموعه میزبان'),
       coalesce(vp.description,''),coalesce(vp.website,''),coalesce(vp.contact_phone,''),true,true
from public.venue_profiles vp
join public.user_roles ur on ur.user_id=vp.user_id and ur.role='venue' and ur.status='active'
where not exists(select 1 from public.venue_businesses b where b.owner_id=vp.user_id and b.is_primary=true);

insert into public.venue_businesses(owner_id,name,is_primary,is_active)
select v.owner_id,coalesce(min(nullif(trim(v.name),'')),'مجموعه میزبان'),true,true
from public.venues v
where not exists(select 1 from public.venue_businesses b where b.owner_id=v.owner_id and b.is_primary=true)
group by v.owner_id;

with primary_business as (
  select distinct on (owner_id) owner_id,id
  from public.venue_businesses where is_active=true
  order by owner_id,is_primary desc,created_at,id
)
update public.venues v set business_id=pb.id
from primary_business pb
where v.owner_id=pb.owner_id and v.business_id is null;

-- Active venue-role approval applies to all active locations owned by that account.
-- Earlier single-location sync incorrectly marked secondary locations unapproved;
-- normalize those legacy rows before enabling multi-location management.
update public.venues v set approved=true
where v.is_active=true and exists(select 1 from public.user_roles ur
  where ur.user_id=v.owner_id and ur.role='venue' and ur.status='active');

-- Exactly one active primary location per owner; do not disable other locations.
with ranked as (
  select id,owner_id,row_number() over(partition by owner_id order by created_at,id) as rn
  from public.venues where is_active=true and approved=true
)
update public.venues v set is_primary=(r.rn=1)
from ranked r where v.id=r.id;

-- Map the primary legacy location to the host's old profile category.
update public.venues v set
  venue_type_id=coalesce(t.id,'other'),
  custom_type_label=case when t.id is null then left(trim(vp.business_type),120) else '' end
from public.venue_profiles vp
left join public.venue_types t on t.is_active=true and (t.id=vp.business_type or t.title=vp.business_type)
where v.owner_id=vp.user_id and v.is_primary=true and v.venue_type_id is null;
-- Secondary legacy locations retain their data and receive an explicit generic category until edited.
update public.venues set venue_type_id='other',
  custom_type_label=coalesce(nullif(custom_type_label,''),'نیازمند تعیین نوع')
where venue_type_id is null;

create unique index if not exists venues_one_primary_location_per_owner_v15
  on public.venues(owner_id) where is_primary=true and is_active=true;
create index if not exists venues_owner_active_v15
  on public.venues(owner_id,is_active,approved,created_at);
create index if not exists venues_business_active_v15
  on public.venues(business_id,is_active,created_at);

-- ---------------------------------------------------------------------------
-- 3) RLS: management happens through owner-checked RPCs only.
-- ---------------------------------------------------------------------------
alter table public.venue_businesses enable row level security;
alter table public.venue_spaces enable row level security;
revoke all on public.venue_businesses,public.venue_spaces from public,anon,authenticated;

-- ---------------------------------------------------------------------------
-- 4) Ensure the legacy profile sync only maintains the primary location.
-- It must never deactivate or rewrite a host's additional locations.
-- ---------------------------------------------------------------------------
create or replace function public.ensure_venue_entity_v14(p_user_id uuid)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_profile public.venue_profiles%rowtype;
  v_venue_id uuid;
  v_business_id uuid;
  v_type_id text;
begin
  if p_user_id is null then raise exception 'USER_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles
    where user_id=p_user_id and role='venue' and status='active') then
    update public.venues set approved=false where owner_id=p_user_id;
    return null;
  end if;
  select * into v_profile from public.venue_profiles where user_id=p_user_id;
  if not found then raise exception 'VENUE_PROFILE_REQUIRED'; end if;
  perform pg_advisory_xact_lock(hashtext(p_user_id::text)::bigint);

  select id into v_business_id from public.venue_businesses
  where owner_id=p_user_id and is_primary=true and is_active=true limit 1;
  if v_business_id is null then
    insert into public.venue_businesses(owner_id,name,description,website,contact_phone,is_primary,is_active)
    values(p_user_id,coalesce(nullif(trim(v_profile.business_name),''),'مجموعه میزبان'),
      coalesce(v_profile.description,''),coalesce(v_profile.website,''),coalesce(v_profile.contact_phone,''),true,true)
    returning id into v_business_id;
  else
    update public.venue_businesses set
      name=coalesce(nullif(trim(v_profile.business_name),''),name),
      description=coalesce(v_profile.description,''),website=coalesce(v_profile.website,''),
      contact_phone=coalesce(v_profile.contact_phone,''),updated_at=now()
    where id=v_business_id;
  end if;

  select id into v_type_id from public.venue_types
  where is_active=true and (id=v_profile.business_type or title=v_profile.business_type)
  order by case when id=v_profile.business_type then 0 else 1 end limit 1;

  v_type_id := coalesce(v_type_id,'other');

  select id into v_venue_id from public.venues
  where owner_id=p_user_id and is_primary=true and is_active=true
  order by created_at,id limit 1;
  if v_venue_id is null then
    insert into public.venues(owner_id,business_id,name,city,address,description,capacity,
      approved,venue_type_id,custom_type_label,province,is_primary,is_active,amenities)
    values(p_user_id,v_business_id,trim(v_profile.business_name),trim(v_profile.city),
      nullif(trim(v_profile.address),''),coalesce(v_profile.description,''),
      greatest(coalesce(v_profile.capacity,0),0),true,v_type_id,
      case when v_type_id='other' then left(trim(v_profile.business_type),120) else '' end,
      coalesce(v_profile.province,''),true,true,coalesce(v_profile.amenities,'{}'))
    returning id into v_venue_id;
  else
    update public.venues set business_id=v_business_id,
      name=trim(v_profile.business_name),city=trim(v_profile.city),
      address=nullif(trim(v_profile.address),''),description=coalesce(v_profile.description,''),
      capacity=greatest(coalesce(v_profile.capacity,0),0),province=coalesce(v_profile.province,''),
      venue_type_id=v_type_id,
      custom_type_label=case when v_type_id='other' then left(trim(v_profile.business_type),120) else '' end,
      amenities=coalesce(v_profile.amenities,'{}'),approved=true,is_active=true,is_primary=true
    where id=v_venue_id;
  end if;
  return v_venue_id;
end $$;
revoke all on function public.ensure_venue_entity_v14(uuid) from public,anon,authenticated;

create or replace function public.sync_venue_catalog_type_v14()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_type_id text;
begin
  if exists(select 1 from public.user_roles where user_id=new.user_id and role='venue' and status='active') then
    perform public.ensure_venue_entity_v14(new.user_id);
    select id into v_type_id from public.venue_types
    where is_active=true and (id=new.business_type or title=new.business_type)
    order by case when id=new.business_type then 0 else 1 end limit 1;
    v_type_id := coalesce(v_type_id,'other');
    update public.venues set venue_type_id=v_type_id,
      custom_type_label=case when v_type_id='other' then left(trim(new.business_type),120) else '' end
    where owner_id=new.user_id and is_primary=true and is_active=true;
  end if;
  return new;
end $$;
revoke all on function public.sync_venue_catalog_type_v14() from public,anon,authenticated;

-- ---------------------------------------------------------------------------
-- 5) Business/location/space RPCs.
-- ---------------------------------------------------------------------------
create or replace function public.list_my_venue_locations_v15()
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
    'id',v.id,'business_id',v.business_id,'business_name',coalesce(b.name,''),
    'name',v.name,'city',v.city,'province',v.province,'address',coalesce(v.address,''),
    'description',coalesce(v.description,''),'capacity',v.capacity,'approved',v.approved,
    'is_active',v.is_active,'is_primary',v.is_primary,'venue_type_id',v.venue_type_id,
    'venue_type_title',coalesce(nullif(v.custom_type_label,''),t.title,'سایر فضاها'),'custom_type_label',v.custom_type_label,
    'amenities',to_jsonb(v.amenities),'contact_phone',v.contact_phone,'website',v.website,
    'booking_mode',v.booking_mode,'capabilities',coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb),
    'operating_hours',v.operating_hours,
    'spaces',(select coalesce(jsonb_agg(jsonb_build_object(
      'id',s.id,'name',s.name,'space_type',s.space_type,'capacity_min',s.capacity_min,
      'capacity_max',s.capacity_max,'is_active',s.is_active
    ) order by s.sort_order,s.created_at),'[]'::jsonb) from public.venue_spaces s where s.venue_id=v.id)
  ) order by v.is_active desc,v.is_primary desc,v.created_at),'[]'::jsonb)
  into v_result from public.venues v
  left join public.venue_businesses b on b.id=v.business_id and b.owner_id=v_uid
  left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
  where v.owner_id=v_uid;
  return v_result;
end $$;


create or replace function public.archive_my_venue_location_v15(p_venue_id uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_was_primary boolean;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select is_primary into v_was_primary from public.venues where id=p_venue_id and owner_id=v_uid and is_active=true for update;
  if not found then raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN'; end if;
  if exists(select 1 from public.patogh_events e where e.venue_id=p_venue_id
    and e.lifecycle_status not in ('completed','archived','cancelled','rejected')) then
    raise exception 'VENUE_HAS_ACTIVE_EVENTS';
  end if;
  update public.venues set is_active=false,approved=false,is_primary=false where id=p_venue_id;
  if v_was_primary then
    update public.venues set is_primary=true where id=(
      select id from public.venues where owner_id=v_uid and is_active=true and approved=true
      order by created_at,id limit 1
    );
  end if;
end $$;

create or replace function public.list_my_venue_spaces_v15(p_venue_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.venues where id=p_venue_id and owner_id=v_uid and is_active=true) then
    raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'venue_id',s.venue_id,'name',s.name,'space_type',s.space_type,
    'description',s.description,'capacity_min',s.capacity_min,'capacity_max',s.capacity_max,
    'amenities',to_jsonb(s.amenities),'equipment',s.equipment,'seating_layout',s.seating_layout,
    'booking_mode',s.booking_mode,'is_active',s.is_active,'sort_order',s.sort_order
  ) order by s.sort_order,s.created_at),'[]'::jsonb)
  into v_result from public.venue_spaces s where s.venue_id=p_venue_id;
  return v_result;
end $$;

create or replace function public.save_my_venue_space_v15(
  p_space_id uuid,p_venue_id uuid,p_name text,p_space_type text,p_description text,
  p_capacity_min integer,p_capacity_max integer,p_amenities text[],p_equipment jsonb,
  p_booking_mode text,p_is_active boolean
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_capabilities jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb)
    into v_capabilities from public.venues v left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
    where v.id=p_venue_id and v.owner_id=v_uid and v.is_active=true and v.approved=true;
  if not found then raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN'; end if;
  if coalesce((v_capabilities->>'spaces')::boolean,true)=false then raise exception 'VENUE_SPACES_NOT_SUPPORTED'; end if;
  if length(trim(coalesce(p_name,''))) not between 2 and 120 then raise exception 'INVALID_SPACE_NAME'; end if;
  if coalesce(p_capacity_min,-1)<0 or coalesce(p_capacity_max,0)<1 or p_capacity_max<p_capacity_min then raise exception 'INVALID_SPACE_CAPACITY'; end if;
  if p_booking_mode not in ('request','none') then raise exception 'INVALID_SPACE_BOOKING_MODE'; end if;
  if p_equipment is not null and jsonb_typeof(p_equipment) not in ('array','object') then raise exception 'INVALID_SPACE_EQUIPMENT'; end if;
  if cardinality(coalesce(p_amenities,'{}'))>60 then raise exception 'TOO_MANY_SPACE_AMENITIES'; end if;
  if p_space_id is null then
    insert into public.venue_spaces(venue_id,name,space_type,description,capacity_min,capacity_max,
      amenities,equipment,booking_mode,is_active)
    values(p_venue_id,trim(p_name),coalesce(nullif(trim(p_space_type),''),'general'),
      left(coalesce(p_description,''),2000),p_capacity_min,p_capacity_max,coalesce(p_amenities,'{}'),
      coalesce(p_equipment,'[]'::jsonb),p_booking_mode,coalesce(p_is_active,true)) returning id into v_id;
  else
    update public.venue_spaces set name=trim(p_name),space_type=coalesce(nullif(trim(p_space_type),''),'general'),
      description=left(coalesce(p_description,''),2000),capacity_min=p_capacity_min,capacity_max=p_capacity_max,
      amenities=coalesce(p_amenities,'{}'),equipment=coalesce(p_equipment,'[]'::jsonb),
      booking_mode=p_booking_mode,is_active=coalesce(p_is_active,true),updated_at=now()
    where id=p_space_id and venue_id=p_venue_id returning id into v_id;
    if v_id is null then raise exception 'SPACE_NOT_FOUND_OR_FORBIDDEN'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.archive_my_venue_space_v15(p_space_id uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if exists(select 1 from public.patogh_events e where e.venue_space_id=p_space_id
    and e.lifecycle_status not in ('completed','archived','cancelled','rejected')) then
    raise exception 'SPACE_HAS_ACTIVE_EVENTS';
  end if;
  update public.venue_spaces s set is_active=false,updated_at=now()
  from public.venues v where s.id=p_space_id and s.venue_id=v.id and v.owner_id=v_uid;
  if not found then raise exception 'SPACE_NOT_FOUND_OR_FORBIDDEN'; end if;
end $$;

-- ---------------------------------------------------------------------------
-- 6) Venue-aware menu RPCs; menu is available only when capability says so.
-- ---------------------------------------------------------------------------
create or replace function public.list_my_venue_menu_v15(p_venue_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_caps jsonb; v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb)
    into v_caps from public.venues v left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
    where v.id=p_venue_id and v.owner_id=v_uid and v.approved=true and v.is_active=true;
  if not found then raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN'; end if;
  if coalesce((v_caps->>'food_menu')::boolean,false)=false then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'venue_id',m.venue_id,
    'title',m.title,'description',coalesce(m.description,''),'price',m.price,
    'category_id',m.category_id,'active',m.active,'stock_limit',m.stock_limit,
    'preparation_minutes',m.preparation_minutes) order by m.created_at desc),'[]'::jsonb)
  into v_result from public.venue_menu_items m where m.venue_id=p_venue_id;
  return v_result;
end $$;

create or replace function public.save_my_venue_menu_item_v15(
  p_venue_id uuid,p_item_id uuid,p_title text,p_description text,p_price bigint,
  p_active boolean default true,p_stock_limit integer default null,p_preparation_minutes integer default null
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_caps jsonb; v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb)
    into v_caps from public.venues v left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
    where v.id=p_venue_id and v.owner_id=v_uid and v.approved=true and v.is_active=true;
  if not found then raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN'; end if;
  if coalesce((v_caps->>'food_menu')::boolean,false)=false then raise exception 'VENUE_MENU_NOT_SUPPORTED'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 2 and 120 then raise exception 'INVALID_MENU_TITLE'; end if;
  if coalesce(p_price,-1)<0 or p_price>100000000000 then raise exception 'INVALID_MENU_PRICE'; end if;
  if p_stock_limit is not null and p_stock_limit<0 then raise exception 'INVALID_MENU_STOCK'; end if;
  if p_preparation_minutes is not null and p_preparation_minutes not between 0 and 1440 then raise exception 'INVALID_PREPARATION_TIME'; end if;
  if p_item_id is null then
    insert into public.venue_menu_items(venue_id,title,description,price,active,stock_limit,preparation_minutes)
    values(p_venue_id,trim(p_title),left(coalesce(p_description,''),1000),p_price,coalesce(p_active,true),p_stock_limit,p_preparation_minutes)
    returning id into v_id;
  else
    update public.venue_menu_items set title=trim(p_title),description=left(coalesce(p_description,''),1000),
      price=p_price,active=coalesce(p_active,true),stock_limit=p_stock_limit,preparation_minutes=p_preparation_minutes
    where id=p_item_id and venue_id=p_venue_id returning id into v_id;
    if v_id is null then raise exception 'MENU_ITEM_NOT_FOUND_OR_FORBIDDEN'; end if;
  end if;
  return v_id;
end $$;


-- Ensure public menu reads and preorder writes cannot bypass the venue capability.
create or replace function public.list_public_event_venue_menu_v14(p_event_id text)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_venue uuid; v_caps jsonb; v_result jsonb;
begin
  select e.venue_id,coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb)
    into v_venue,v_caps from public.patogh_events e join public.venues v on v.id=e.venue_id
    left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
    where e.id=p_event_id and e.published=true and e.lifecycle_status in ('published','booking_open','full')
      and v.approved=true and v.is_active=true;
  if v_venue is null or coalesce((v_caps->>'food_menu')::boolean,false)=false then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'title',m.title,
    'description',coalesce(m.description,''),'price',m.price,'stock_limit',m.stock_limit,
    'preparation_minutes',m.preparation_minutes) order by m.created_at desc),'[]'::jsonb)
  into v_result from public.venue_menu_items m where m.venue_id=v_venue and m.active=true
    and (m.stock_limit is null or m.stock_limit>0);
  return v_result;
end $$;

-- ---------------------------------------------------------------------------
-- 7) Replace the event-creation RPC with a venue/space-aware version.
-- Existing signature remains compatible; clients may pass venue_id and venue_space_id
-- inside p_event. The complete base implementation is appended below by release tooling.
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
  if v_gender<>'عمومی' then raise exception 'EVENT_GENDER_VERIFICATION_NOT_SUPPORTED'; end if;
  if v_attendance<>'بزرگسال' then raise exception 'EVENT_DEPENDENT_BOOKING_NOT_SUPPORTED'; end if;
  if v_min_age<18 or v_max_age>120 or v_min_age>v_max_age then raise exception 'INVALID_AGE_RANGE'; end if;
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

create or replace function public.create_event_preorder_v14(
  p_event_id text,p_reservation_id uuid,p_items jsonb,p_participant_user_id uuid default null,
  p_payment_method text default 'cash_at_venue'
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype;
  v_res public.reservations%rowtype; v_order uuid; v_total bigint:=0;
  v_item jsonb; v_menu public.venue_menu_items%rowtype; v_qty integer;
  v_unit bigint; v_existing uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_payment_method is null or p_payment_method not in ('cash_at_venue','online') then raise exception 'INVALID_PREORDER_PAYMENT_METHOD'; end if;
  -- Online is deliberately blocked until the payment gateway supports venue_order intents.
  if p_payment_method='online' then raise exception 'ONLINE_MENU_PAYMENT_NOT_CONFIGURED'; end if;
  if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 or jsonb_array_length(p_items)>30 then
    raise exception 'INVALID_PREORDER_ITEMS';
  end if;
  select * into v_event from public.patogh_events
    where id=p_event_id and published=true and venue_id is not null;
  if not found then raise exception 'EVENT_OR_VENUE_NOT_FOUND'; end if;
  if not exists(select 1 from public.venues v left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
    where v.id=v_event.venue_id and v.is_active=true and v.approved=true
      and coalesce(((coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb))->>'food_menu')::boolean,false)) then
    raise exception 'VENUE_MENU_NOT_SUPPORTED';
  end if;
  select * into v_res from public.reservations
    where id=p_reservation_id and event_id=p_event_id and user_id=v_uid
      and status in ('reserved','confirmed')
      and payment_status in ('paid','not_required');
  if not found then raise exception 'VALID_PAID_RESERVATION_REQUIRED'; end if;
  if p_participant_user_id is not null and p_participant_user_id<>v_uid then
    raise exception 'PARTICIPANT_MISMATCH';
  end if;
  -- Serialize retries for the same reservation to avoid duplicate orders.
  perform pg_advisory_xact_lock(hashtext(p_reservation_id::text)::bigint);
  -- Idempotency: a buyer may have only one non-cancelled preorder per reservation.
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
end $$;

-- Keep a primary location even when an owner edits/demotes the current primary.
create or replace function public.set_my_primary_venue_location_v15(p_venue_id uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.venues where id=p_venue_id and owner_id=v_uid and is_active=true and approved=true) then
    raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN';
  end if;
  update public.venues set is_primary=(id=p_venue_id) where owner_id=v_uid and is_active=true;
end $$;

-- Filter a host's order queue by the selected physical location.
create or replace function public.list_my_venue_orders_v15(p_venue_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.venues where id=p_venue_id and owner_id=v_uid and approved=true and is_active=true) then
    raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',o.id,'event_id',o.event_id,'venue_id',e.venue_id,'venue_name',v.name,
    'reservation_id',o.reservation_id,'buyer_user_id',o.buyer_user_id,'total_amount',o.total_amount,
    'status',o.status,'payment_status',o.payment_status,'payment_method',o.payment_method,'created_at',o.created_at,
    'items',(select coalesce(jsonb_agg(jsonb_build_object('title',m.title,'quantity',i.quantity,
      'unit_price',i.unit_price,'note',i.note)),'[]'::jsonb)
      from public.event_order_items i join public.venue_menu_items m on m.id=i.menu_item_id where i.order_id=o.id)
  ) order by o.created_at desc),'[]'::jsonb)
  into v_result from public.event_orders o
  join public.patogh_events e on e.id=o.event_id
  join public.venues v on v.id=e.venue_id
  where v.id=p_venue_id and v.owner_id=v_uid;
  return v_result;
end $$;

-- Keep primary-location selection stable after edits and ensure it is not cleared.
create or replace function public.save_my_venue_location_v15(
  p_venue_id uuid,p_business_id uuid,p_business_name text,p_name text,p_type_id text,
  p_custom_type_label text,p_province text,p_city text,p_address text,p_description text,
  p_capacity integer,p_amenities text[],p_capabilities jsonb,p_is_primary boolean,
  p_contact_phone text,p_website text,p_booking_mode text
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_business_id uuid; v_id uuid;
  v_custom text:=left(trim(coalesce(p_custom_type_label,'')),120);
  v_allowed constant text[]:=array['event_booking','ticketing','seating','food_menu','catering','time_slots','spaces','equipment','age_policy','table_booking','online_booking','accessibility','private_events'];
  v_mode text:=coalesce(p_booking_mode,'request');
  v_type_caps jsonb:='{}'::jsonb;
  v_effective_caps jsonb:='{}'::jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_uid and role='venue' and status='active') then raise exception 'ACTIVE_VENUE_ROLE_REQUIRED'; end if;
  if length(trim(coalesce(p_business_name,''))) not between 2 and 160 then raise exception 'INVALID_BUSINESS_NAME'; end if;
  if length(trim(coalesce(p_name,''))) not between 2 and 160 then raise exception 'INVALID_VENUE_NAME'; end if;
  if length(trim(coalesce(p_city,''))) not between 2 and 80 then raise exception 'INVALID_VENUE_CITY'; end if;
  if length(trim(coalesce(p_address,''))) not between 5 and 500 then raise exception 'INVALID_VENUE_ADDRESS'; end if;
  if coalesce(p_capacity,-1) not between 0 and 100000 then raise exception 'INVALID_VENUE_CAPACITY'; end if;
  if v_mode not in ('request','none') then raise exception 'INVALID_VENUE_BOOKING_MODE'; end if;
  if p_type_id is null and v_custom='' then raise exception 'VENUE_TYPE_OR_CUSTOM_LABEL_REQUIRED'; end if;
  if p_type_id is not null or v_custom<>'' then
    select capabilities into v_type_caps from public.venue_types where id=coalesce(p_type_id,'other') and is_active=true;
    if not found then raise exception 'VENUE_TYPE_NOT_AVAILABLE'; end if;
  end if;
  if p_capabilities is not null and jsonb_typeof(p_capabilities)<>'object' then raise exception 'INVALID_VENUE_CAPABILITIES'; end if;
  if exists(select 1 from jsonb_each(coalesce(p_capabilities,'{}'::jsonb)) e where not (e.key=any(v_allowed)) or jsonb_typeof(e.value)<>'boolean') then raise exception 'INVALID_VENUE_CAPABILITY_KEY_OR_VALUE'; end if;
  v_effective_caps:=coalesce(v_type_caps,'{}'::jsonb)||coalesce(p_capabilities,'{}'::jsonb);
  if v_mode<>'none' and coalesce((v_effective_caps->>'event_booking')::boolean,true)=false then raise exception 'VENUE_EVENT_BOOKING_DISABLED'; end if;
  if cardinality(coalesce(p_amenities,'{}'))>60 then raise exception 'TOO_MANY_VENUE_AMENITIES'; end if;
  if p_website is not null and trim(p_website)<>'' and trim(p_website)!~* '^https?://' then raise exception 'INVALID_VENUE_WEBSITE'; end if;

  if p_business_id is not null then
    select id into v_business_id from public.venue_businesses where id=p_business_id and owner_id=v_uid and is_active=true;
    if v_business_id is null then raise exception 'BUSINESS_NOT_FOUND_OR_FORBIDDEN'; end if;
    update public.venue_businesses set name=trim(p_business_name),updated_at=now() where id=v_business_id;
  else
    select id into v_business_id from public.venue_businesses
    where owner_id=v_uid and lower(name)=lower(trim(p_business_name)) and is_active=true
    order by is_primary desc,created_at limit 1;
    if v_business_id is null then
      insert into public.venue_businesses(owner_id,name,is_primary,is_active)
      values(v_uid,trim(p_business_name),not exists(select 1 from public.venue_businesses where owner_id=v_uid and is_primary=true and is_active=true),true)
      on conflict do nothing returning id into v_business_id;
      if v_business_id is null then
        select id into v_business_id from public.venue_businesses
        where owner_id=v_uid and lower(name)=lower(trim(p_business_name)) and is_active=true limit 1;
      end if;
    end if;
  end if;

  if coalesce(p_is_primary,false) then update public.venues set is_primary=false where owner_id=v_uid and is_active=true; end if;
  if p_venue_id is null then
    insert into public.venues(owner_id,business_id,name,city,address,description,capacity,approved,
      venue_type_id,custom_type_label,province,amenities,is_primary,is_active,contact_phone,website,
      booking_mode,capabilities,min_capacity,max_capacity)
    values(v_uid,v_business_id,trim(p_name),trim(p_city),trim(p_address),left(coalesce(p_description,''),3000),
      p_capacity,true,p_type_id,v_custom,coalesce(p_province,''),coalesce(p_amenities,'{}'),
      coalesce(p_is_primary,false) or not exists(select 1 from public.venues where owner_id=v_uid and is_primary=true and is_active=true),
      true,coalesce(p_contact_phone,''),coalesce(p_website,''),v_mode,coalesce(p_capabilities,'{}'::jsonb),1,greatest(p_capacity,1))
    returning id into v_id;
  else
    update public.venues set business_id=v_business_id,name=trim(p_name),city=trim(p_city),address=trim(p_address),
      description=left(coalesce(p_description,''),3000),capacity=p_capacity,venue_type_id=p_type_id,
      custom_type_label=v_custom,province=coalesce(p_province,''),amenities=coalesce(p_amenities,'{}'),
      is_primary=coalesce(p_is_primary,false),is_active=true,approved=true,
      contact_phone=coalesce(p_contact_phone,''),website=coalesce(p_website,''),booking_mode=v_mode,
      capabilities=coalesce(p_capabilities,'{}'::jsonb),max_capacity=greatest(p_capacity,1)
    where id=p_venue_id and owner_id=v_uid returning id into v_id;
    if v_id is null then raise exception 'VENUE_NOT_FOUND_OR_FORBIDDEN'; end if;
  end if;
  if not exists(select 1 from public.venues where owner_id=v_uid and is_active=true and is_primary=true) then
    update public.venues set is_primary=true where id=v_id;
  end if;
  return v_id;
end $$;

-- Realtime pulses signal clients to refresh their own owner-scoped RPC views.
drop trigger if exists trg_sync_pulse_venue_businesses_v15 on public.venue_businesses;
create trigger trg_sync_pulse_venue_businesses_v15 after insert or update or delete on public.venue_businesses
for each statement execute function public.touch_module_sync_pulse_v14('event_operations');
drop trigger if exists trg_sync_pulse_venues_v15 on public.venues;
create trigger trg_sync_pulse_venues_v15 after insert or update or delete on public.venues
for each statement execute function public.touch_module_sync_pulse_v14('event_operations');
drop trigger if exists trg_sync_pulse_venue_spaces_v15 on public.venue_spaces;
create trigger trg_sync_pulse_venue_spaces_v15 after insert or update or delete on public.venue_spaces
for each statement execute function public.touch_module_sync_pulse_v14('event_operations');
drop trigger if exists trg_sync_pulse_venue_types_v15 on public.venue_types;
create trigger trg_sync_pulse_venue_types_v15 after insert or update or delete on public.venue_types
for each statement execute function public.touch_module_sync_pulse_v14('discovery');

-- RPC execution is explicitly scoped to authenticated users; public catalogue reads remain public.
revoke all on function public.list_my_venue_locations_v15() from public,anon;
revoke all on function public.save_my_venue_location_v15(uuid,uuid,text,text,text,text,text,text,text,text,integer,text[],jsonb,boolean,text,text,text) from public,anon;
revoke all on function public.archive_my_venue_location_v15(uuid) from public,anon;
revoke all on function public.set_my_primary_venue_location_v15(uuid) from public,anon;
revoke all on function public.list_my_venue_spaces_v15(uuid) from public,anon;
revoke all on function public.save_my_venue_space_v15(uuid,uuid,text,text,text,integer,integer,text[],jsonb,text,boolean) from public,anon;
revoke all on function public.archive_my_venue_space_v15(uuid) from public,anon;
revoke all on function public.list_my_venue_menu_v15(uuid) from public,anon;
revoke all on function public.save_my_venue_menu_item_v15(uuid,uuid,text,text,bigint,boolean,integer,integer) from public,anon;
revoke all on function public.list_my_venue_orders_v15(uuid) from public,anon;
revoke all on function public.create_professional_event_v14(jsonb,jsonb,text,text) from public,anon;
revoke all on function public.create_event_preorder_v14(text,uuid,jsonb,uuid,text) from public,anon;

grant execute on function public.list_my_venue_locations_v15() to authenticated;
grant execute on function public.save_my_venue_location_v15(uuid,uuid,text,text,text,text,text,text,text,text,integer,text[],jsonb,boolean,text,text,text) to authenticated;
grant execute on function public.archive_my_venue_location_v15(uuid) to authenticated;
grant execute on function public.set_my_primary_venue_location_v15(uuid) to authenticated;
grant execute on function public.list_my_venue_spaces_v15(uuid) to authenticated;
grant execute on function public.save_my_venue_space_v15(uuid,uuid,text,text,text,integer,integer,text[],jsonb,text,boolean) to authenticated;
grant execute on function public.archive_my_venue_space_v15(uuid) to authenticated;
grant execute on function public.list_my_venue_menu_v15(uuid) to authenticated;
grant execute on function public.save_my_venue_menu_item_v15(uuid,uuid,text,text,bigint,boolean,integer,integer) to authenticated;
grant execute on function public.list_my_venue_orders_v15(uuid) to authenticated;
grant execute on function public.create_professional_event_v14(jsonb,jsonb,text,text) to authenticated;
grant execute on function public.create_event_preorder_v14(text,uuid,jsonb,uuid,text) to authenticated;

create or replace function public.get_public_professional_profile_v14(
  p_user_id uuid,
  p_role text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_profile jsonb;
begin
  if p_user_id is null or p_role not in ('venue','coordinator','organizer') then
    return null;
  end if;

  if not exists (
    select 1
    from public.user_roles ur
    where ur.user_id = p_user_id
      and ur.role = p_role
      and ur.status = 'active'
  ) then
    return null;
  end if;

  if p_role = 'venue' then
    select jsonb_build_object(
      'role', 'venue',
      'business_type', vp.business_type,
      'business_name', vp.business_name,
      'description', vp.description,
      'province', vp.province,
      'city', vp.city,
      'capacity', vp.capacity,
      'amenities', to_jsonb(vp.amenities),
      'service_tags', to_jsonb(vp.service_tags),
      'public_image_paths', to_jsonb(vp.public_image_paths),
      'website', vp.website,
      'locations', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id',v.id,'business_name',coalesce(b.name,vp.business_name),
          'name',v.name,'venue_type_title',coalesce(nullif(v.custom_type_label,''),t.title,'فضای میزبان'),
          'city',v.city,'province',v.province,'description',coalesce(v.description,''),
          'capacity',v.capacity,'amenities',to_jsonb(v.amenities),
          'public_gallery',to_jsonb(v.public_gallery),
          'capabilities',coalesce(t.capabilities,'{}'::jsonb)||coalesce(v.capabilities,'{}'::jsonb),
          'spaces',(select coalesce(jsonb_agg(jsonb_build_object('name',s.name,'space_type',s.space_type,'capacity_max',s.capacity_max) order by s.sort_order), '[]'::jsonb)
            from public.venue_spaces s where s.venue_id=v.id and s.is_active=true)
        ) order by v.is_primary desc,v.created_at)
        from public.venues v
        left join public.venue_businesses b on b.id=v.business_id
        left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
        where v.owner_id=p_user_id and v.approved=true and v.is_active=true
      ),'[]'::jsonb)
    ) into v_profile
    from public.venue_profiles vp
    where vp.user_id = p_user_id;
  elsif p_role = 'coordinator' then
    select jsonb_build_object(
      'role', 'coordinator',
      'display_name', cp.display_name,
      'bio', cp.bio,
      'specialties', to_jsonb(cp.specialties),
      'experience_years', cp.experience_years,
      'portfolio_urls', to_jsonb(cp.portfolio_urls),
      'service_areas', to_jsonb(cp.service_areas),
      'languages', to_jsonb(cp.languages)
    ) into v_profile
    from public.coordinator_profiles cp
    where cp.user_id = p_user_id;
  else
    select jsonb_build_object(
      'role', 'organizer',
      'entity_type', op.entity_type,
      'display_name', op.display_name,
      'description', op.description,
      'experience_years', op.experience_years,
      'portfolio_urls', to_jsonb(op.portfolio_urls),
      'team_size', op.team_size,
      'service_areas', to_jsonb(op.service_areas)
    ) into v_profile
    from public.organizer_profiles op
    where op.user_id = p_user_id;
  end if;

  return v_profile;
end;
$$;


create or replace function public.get_public_event_venue_info_v15(p_event_id text)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_result jsonb;
begin
  select jsonb_build_object(
    'venue_id',v.id,
    'venue_name',v.name,
    'venue_type_title',coalesce(nullif(v.custom_type_label,''),t.title,'فضای میزبان'),
    'province',v.province,
    'city',v.city,
    'venue_capacity',v.capacity,
    'amenities',to_jsonb(v.amenities),
    'space_id',s.id,
    'space_name',s.name,
    'space_capacity',s.capacity_max,
    'space_amenities',to_jsonb(s.amenities)
  ) into v_result
  from public.patogh_events e
  join public.venues v on v.id=e.venue_id
  left join public.venue_types t on t.id=coalesce(v.venue_type_id,'other')
  left join public.venue_spaces s on s.id=e.venue_space_id and s.venue_id=v.id
  where e.id=p_event_id and e.published=true
    and e.lifecycle_status in ('published','booking_open','full')
    and v.approved=true and v.is_active=true;
  return v_result;
end $$;
revoke all on function public.get_public_event_venue_info_v15(text) from public;
grant execute on function public.get_public_event_venue_info_v15(text) to anon,authenticated;


commit;
