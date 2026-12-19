-- PATOQ V14: transparent multi-role pricing, market benchmarking and
-- coordinator cash / in-kind compensation governance.
-- Apply to Staging only after the complete R9 migration chain and backup.
begin;

alter table public.module_sync_pulses_v14
  drop constraint if exists module_sync_pulses_v14_module_key_check;
alter table public.module_sync_pulses_v14
  drop constraint if exists module_sync_pulses_v14_key_check;
alter table public.module_sync_pulses_v14
  add constraint module_sync_pulses_v14_module_key_check check (module_key in (
    'event_requests','event_operations','circles','memorials','calendar','memories',
    'private_events','clubs','conferences','enterprise','sponsorship','surprises',
    'golrizon','discovery','roles','event_feed','event_engagement','pricing'
  ));

create or replace function public.touch_module_sync_pulse_v14()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_module_key text:=coalesce(tg_argv[0],'');
begin
  if v_module_key not in (
    'event_requests','event_operations','circles','memorials','calendar','memories',
    'private_events','clubs','conferences','enterprise','sponsorship','surprises',
    'golrizon','discovery','roles','event_feed','event_engagement','pricing'
  ) then raise exception 'INVALID_SYNC_MODULE'; end if;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values(v_module_key,1,now())
  on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return null;
end;
$$;
revoke all on function public.touch_module_sync_pulse_v14() from public,anon,authenticated;

create table if not exists public.pricing_offers_v15 (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  owner_role text not null check (owner_role in ('venue','organizer','coordinator')),
  subject_type text not null check (subject_type in (
    'event','venue_booking','conference_ticket','club_membership',
    'venue_menu_item','organizer_service','venue_service','coordinator_service'
  )),
  subject_id text not null,
  service_category text not null,
  title text not null,
  price_basis text not null check (price_basis in (
    'official_tariff','self_set','free','sponsored','cost_recovery','negotiable','in_kind'
  )),
  price_unit text not null check (price_unit in (
    'per_person','per_event','per_hour','per_session','per_month','per_item','per_order','per_group'
  )),
  currency_code text not null default 'IRT' check (currency_code='IRT'),
  amount_currency_unit text not null default 'toman' check (amount_currency_unit='toman'),
  price_amount bigint not null default 0 check (price_amount>=0),
  min_price bigint check (min_price is null or min_price>=0),
  max_price bigint check (max_price is null or max_price>=0),
  official_tariff_issuer text not null default '',
  official_tariff_reference text not null default '',
  official_tariff_effective_at date,
  in_kind_description text not null default '',
  included_items jsonb not null default '[]'::jsonb check (jsonb_typeof(included_items)='array'),
  mandatory_fees jsonb not null default '[]'::jsonb check (jsonb_typeof(mandatory_fees)='array'),
  public_note text not null default '',
  participant_visible boolean not null default true,
  status text not null default 'draft' check (status in ('draft','active','paused')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(owner_user_id,owner_role,subject_type,subject_id),
  check (min_price is null or max_price is null or min_price<=max_price),
  check (price_basis<>'official_tariff' or (length(trim(official_tariff_issuer))>0 and length(trim(official_tariff_reference))>0)),
  check (price_basis<>'in_kind' or length(trim(in_kind_description))>0),
  check (price_basis<>'free' or price_amount=0)
);

create table if not exists public.pricing_discount_rules_v15 (
  id uuid primary key default gen_random_uuid(),
  offer_id uuid not null references public.pricing_offers_v15(id) on delete cascade,
  code text,
  discount_type text not null check (discount_type in ('percent','fixed')),
  discount_value bigint not null check (discount_value>0),
  max_discount bigint check (max_discount is null or max_discount>=0),
  min_purchase bigint not null default 0 check (min_purchase>=0),
  min_quantity integer not null default 1 check (min_quantity between 1 and 10000),
  starts_at timestamptz,
  ends_at timestamptz,
  max_redemptions integer check (max_redemptions is null or max_redemptions>0),
  per_user_limit integer not null default 1 check (per_user_limit between 1 and 1000),
  used_count integer not null default 0 check (used_count>=0),
  audience_rules jsonb not null default '{}'::jsonb check (jsonb_typeof(audience_rules)='object'),
  public_code boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check (discount_type<>'percent' or discount_value<=100),
  check (ends_at is null or starts_at is null or ends_at>starts_at)
);
create unique index if not exists pricing_discount_code_unique_v15
  on public.pricing_discount_rules_v15(upper(code)) where code is not null;
create unique index if not exists pricing_one_public_event_offer_v15_idx
  on public.pricing_offers_v15(subject_type,subject_id)
  where subject_type='event' and status='active' and participant_visible=true;
create index if not exists pricing_discount_offer_active_v15_idx
  on public.pricing_discount_rules_v15(offer_id,active,starts_at,ends_at);

create table if not exists public.pricing_market_samples_v15 (
  id uuid primary key default gen_random_uuid(),
  owner_role text not null check (owner_role in ('venue','organizer','coordinator')),
  service_category text not null,
  price_unit text not null check (price_unit in (
    'per_person','per_event','per_hour','per_session','per_month','per_item','per_order','per_group'
  )),
  province text not null default '',
  city text not null default '',
  capacity_min integer,
  capacity_max integer,
  duration_minutes integer,
  amount bigint not null check (amount>0),
  currency_code text not null default 'IRT' check (currency_code='IRT'),
  amount_currency_unit text not null default 'toman' check (amount_currency_unit='toman'),
  source_name text not null,
  source_url text not null default '',
  sampled_at date not null default current_date,
  verified boolean not null default false,
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  admin_note text not null default '',
  created_at timestamptz not null default now(),
  check (capacity_min is null or capacity_min>=0),
  check (capacity_max is null or capacity_max>=0),
  check (capacity_min is null or capacity_max is null or capacity_min<=capacity_max),
  check (duration_minutes is null or duration_minutes>0)
);
create unique index if not exists pricing_market_source_dedupe_v15_idx
  on public.pricing_market_samples_v15(owner_role,lower(service_category),price_unit,lower(province),lower(city),lower(source_name),sampled_at);
create index if not exists pricing_market_lookup_v15_idx
  on public.pricing_market_samples_v15(owner_role,service_category,price_unit,province,city,sampled_at desc)
  where verified=true;

create table if not exists public.pricing_assessments_v15 (
  id uuid primary key default gen_random_uuid(),
  offer_id uuid not null unique references public.pricing_offers_v15(id) on delete cascade,
  market_position text not null check (market_position in (
    'below_market_range','within_market_range','above_market_range',
    'insufficient_data','official_tariff_documented','free_or_sponsored'
  )),
  sample_count integer not null default 0,
  benchmark_scope text not null default '',
  p25 bigint,
  median_amount bigint,
  p75 bigint,
  compared_amount bigint,
  delta_percent numeric(9,2),
  confidence text not null default 'none' check (confidence in ('none','low','medium','high')),
  admin_decision text not null default 'unreviewed' check (admin_decision in (
    'unreviewed','accepted','request_revision','flagged','not_applicable'
  )),
  public_note text not null default '',
  internal_note text not null default '',
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  snapshot jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.pricing_offers_v15 enable row level security;
alter table public.pricing_discount_rules_v15 enable row level security;
alter table public.pricing_market_samples_v15 enable row level security;
alter table public.pricing_assessments_v15 enable row level security;
revoke all on public.pricing_offers_v15,public.pricing_discount_rules_v15,
  public.pricing_market_samples_v15,public.pricing_assessments_v15
  from public,anon,authenticated;

create or replace function public.can_manage_pricing_subject_v15(
  p_uid uuid,p_role text,p_subject_type text,p_subject_id text
) returns boolean
language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_ok boolean:=false;
begin
  if p_uid is null then return false; end if;
  if p_role='organizer' and not exists(select 1 from public.user_roles where user_id=p_uid and role='organizer' and status='active') then return false; end if;
  if p_role='venue' and not exists(select 1 from public.user_roles where user_id=p_uid and role='venue' and status='active') then return false; end if;
  if p_role='coordinator' and not exists(select 1 from public.user_roles where user_id=p_uid and role='coordinator' and status='active') then return false; end if;

  if p_subject_type='event' then
    select exists(select 1 from public.patogh_events e where e.id=p_subject_id and (
      (p_role='organizer' and (e.host_id=p_uid or exists(select 1 from public.organizers o where o.id=e.organizer_id and o.owner_id=p_uid)))
      or (p_role='venue' and e.host_id=p_uid)
    )) into v_ok;
  elsif p_subject_type='venue_booking' then
    select exists(select 1 from public.patogh_events e join public.venues v on v.id=e.venue_id
      where e.id=p_subject_id and v.owner_id=p_uid and p_role='venue') into v_ok;
  elsif p_subject_type='conference_ticket' then
    select exists(select 1 from public.conference_ticket_tiers t join public.patogh_events e on e.id=t.event_id where t.id::text=p_subject_id and (
      (p_role='organizer' and (e.host_id=p_uid or exists(select 1 from public.organizers o where o.id=e.organizer_id and o.owner_id=p_uid)))
      or (p_role='venue' and e.host_id=p_uid)
    )) into v_ok;
  elsif p_subject_type='club_membership' then
    select exists(select 1 from public.membership_clubs c where c.id::text=p_subject_id and c.owner_id=p_uid and p_role='organizer') into v_ok;
  elsif p_subject_type='venue_menu_item' then
    select exists(select 1 from public.venue_menu_items m join public.venues v on v.id=m.venue_id where m.id::text=p_subject_id and v.owner_id=p_uid and p_role='venue') into v_ok;
  elsif p_subject_type='organizer_service' then
    v_ok:=p_role='organizer' and p_subject_id=p_uid::text;
  elsif p_subject_type='venue_service' then
    select exists(select 1 from public.venues v where v.id::text=p_subject_id and v.owner_id=p_uid and p_role='venue') into v_ok;
  elsif p_subject_type='coordinator_service' then
    select exists(select 1 from public.patogh_events e where e.id=p_subject_id and (
      exists(select 1 from public.coordinators c where c.id=e.coordinator_id and c.user_id=p_uid)
      or exists(select 1 from public.event_staff s where s.event_id=e.id and s.user_id=p_uid and s.staff_role in ('manager','coordinator'))
    )) into v_ok;
  end if;
  return coalesce(v_ok,false);
end;
$$;
revoke all on function public.can_manage_pricing_subject_v15(uuid,text,text,text) from public,anon,authenticated;

create or replace function public.upsert_pricing_offer_v15(p_offer jsonb)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_id uuid; v_role text; v_subject text; v_subject_id text;
  v_basis text; v_unit text; v_amount bigint; v_min bigint; v_max bigint;
  v_status text; v_visible boolean; v_title text; v_category text; v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_offer is null or jsonb_typeof(p_offer)<>'object' then raise exception 'INVALID_PRICING_OFFER'; end if;
  v_role:=coalesce(p_offer->>'owner_role',''); v_subject:=coalesce(p_offer->>'subject_type','');
  v_subject_id:=nullif(trim(coalesce(p_offer->>'subject_id','')),'');
  v_basis:=coalesce(p_offer->>'price_basis','self_set'); v_unit:=coalesce(p_offer->>'price_unit','per_event');
  v_amount:=coalesce(nullif(p_offer->>'price_amount','')::bigint,0);
  v_min:=nullif(p_offer->>'min_price','')::bigint; v_max:=nullif(p_offer->>'max_price','')::bigint;
  v_status:=coalesce(p_offer->>'status','draft'); v_visible:=coalesce((p_offer->>'participant_visible')::boolean,true);
  v_title:=trim(coalesce(p_offer->>'title','')); v_category:=trim(coalesce(p_offer->>'service_category',''));
  if v_role not in ('venue','organizer','coordinator') or v_subject_id is null then raise exception 'INVALID_PRICING_SUBJECT'; end if;
  if v_role='organizer' and v_subject not in ('event','conference_ticket','club_membership','organizer_service') then raise exception 'ORGANIZER_PRICING_SUBJECT_FORBIDDEN'; end if;
  if v_role='venue' and v_subject not in ('event','venue_booking','conference_ticket','venue_menu_item','venue_service') then raise exception 'VENUE_PRICING_SUBJECT_FORBIDDEN'; end if;
  if v_role='coordinator' and v_subject<>'coordinator_service' then raise exception 'COORDINATOR_PRICING_SUBJECT_FORBIDDEN'; end if;
  if v_subject in ('venue_menu_item','conference_ticket') then raise exception 'PRICING_SUBJECT_MANAGED_BY_SOURCE_RECORD'; end if;
  if v_subject='club_membership' and v_amount>0 and v_status='active' then raise exception 'PAID_CLUB_CHECKOUT_NOT_ENABLED'; end if;
  if v_basis not in ('official_tariff','self_set','free','sponsored','cost_recovery','negotiable','in_kind') then raise exception 'INVALID_PRICE_BASIS'; end if;
  if v_unit not in ('per_person','per_event','per_hour','per_session','per_month','per_item','per_order','per_group') then raise exception 'INVALID_PRICE_UNIT'; end if;
  if v_amount<0 or v_amount>1000000000000 then raise exception 'INVALID_PRICE_AMOUNT'; end if;
  if v_min is not null and v_min<0 or v_max is not null and v_max<0 or v_min is not null and v_max is not null and v_min>v_max then raise exception 'INVALID_PRICE_RANGE'; end if;
  if v_basis='negotiable' and (v_min is null or v_max is null or v_amount=0 or v_amount<v_min or v_amount>v_max) then raise exception 'NEGOTIABLE_PRICE_REQUIRES_REFERENCE_AMOUNT_WITHIN_MIN_MAX'; end if;
  if v_status not in ('draft','active','paused') then raise exception 'INVALID_PRICING_STATUS'; end if;
  if v_subject='event' and v_status<>'active' then raise exception 'EVENT_PRICING_OFFER_MUST_BE_ACTIVE'; end if;
  if v_subject='event' and exists(select 1 from public.patogh_events e where e.id=v_subject_id and e.event_mode='conference') then raise exception 'CONFERENCE_USE_TICKET_TIER_PRICING'; end if;
  if length(v_title) not between 2 and 120 or length(v_category) not between 2 and 100 then raise exception 'PRICING_TITLE_AND_CATEGORY_REQUIRED'; end if;
  if not public.is_admin() and not public.can_manage_pricing_subject_v15(v_uid,v_role,v_subject,v_subject_id) then raise exception 'PRICING_SUBJECT_ACCESS_DENIED'; end if;
  if v_basis='official_tariff' and (length(trim(coalesce(p_offer->>'official_tariff_issuer','')))=0 or length(trim(coalesce(p_offer->>'official_tariff_reference','')))=0) then raise exception 'OFFICIAL_TARIFF_REFERENCE_REQUIRED'; end if;
  if v_basis='in_kind' and (v_role<>'coordinator' or length(trim(coalesce(p_offer->>'in_kind_description','')))=0) then raise exception 'IN_KIND_DESCRIPTION_REQUIRED_FOR_COORDINATOR_ONLY'; end if;
  if v_basis='free' and v_amount<>0 then raise exception 'FREE_PRICE_MUST_BE_ZERO'; end if;
  if v_basis='sponsored' and v_amount<>0 then raise exception 'SPONSORED_PARTICIPANT_PRICE_MUST_BE_ZERO'; end if;
  if v_subject='event' and not v_visible then raise exception 'EVENT_PRICE_MUST_BE_DISCLOSED_TO_PARTICIPANT'; end if;
  if v_role='coordinator' and (v_subject<>'coordinator_service' or v_visible) then
    raise exception 'COORDINATOR_COMPENSATION_MUST_REMAIN_NON_PUBLIC';
  end if;
  if v_subject in ('venue_booking','venue_service') and v_visible then
    raise exception 'VENUE_RENTAL_IS_NOT_PARTICIPANT_TICKET_PRICE';
  end if;
  if jsonb_typeof(coalesce(p_offer->'included_items','[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_offer->'mandatory_fees','[]'::jsonb))<>'array' then raise exception 'INVALID_PRICING_DISCLOSURE'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_offer->'mandatory_fees','[]'::jsonb)) f(value)
    where jsonb_typeof(f.value)<>'object' or length(trim(coalesce(f.value->>'title','')))=0
      or length(trim(coalesce(f.value->>'amount','')))=0) then raise exception 'INVALID_MANDATORY_FEE_ITEM'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_offer->'mandatory_fees','[]'::jsonb)) f(value)
    where coalesce(f.value->>'amount','')<>'متغیر' and coalesce(f.value->>'amount','') !~ '^[0-9]+$') then raise exception 'INVALID_MANDATORY_FEE_AMOUNT'; end if;

  v_id:=nullif(p_offer->>'id','')::uuid;
  if v_id is null then
    insert into public.pricing_offers_v15(
      owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
      price_amount,min_price,max_price,official_tariff_issuer,official_tariff_reference,official_tariff_effective_at,
      in_kind_description,included_items,mandatory_fees,public_note,participant_visible,status,updated_at
    ) values (
      v_uid,v_role,v_subject,v_subject_id,v_category,v_title,v_basis,v_unit,v_amount,v_min,v_max,
      coalesce(p_offer->>'official_tariff_issuer',''),coalesce(p_offer->>'official_tariff_reference',''),
      nullif(p_offer->>'official_tariff_effective_at','')::date,coalesce(p_offer->>'in_kind_description',''),
      coalesce(p_offer->'included_items','[]'::jsonb),coalesce(p_offer->'mandatory_fees','[]'::jsonb),
      left(coalesce(p_offer->>'public_note',''),1200),v_visible,v_status,now()
    ) returning id into v_id;
  else
    update public.pricing_offers_v15 set
      service_category=v_category,title=v_title,price_basis=v_basis,price_unit=v_unit,price_amount=v_amount,
      min_price=v_min,max_price=v_max,official_tariff_issuer=coalesce(p_offer->>'official_tariff_issuer',''),
      official_tariff_reference=coalesce(p_offer->>'official_tariff_reference',''),
      official_tariff_effective_at=nullif(p_offer->>'official_tariff_effective_at','')::date,
      in_kind_description=coalesce(p_offer->>'in_kind_description',''),included_items=coalesce(p_offer->'included_items','[]'::jsonb),
      mandatory_fees=coalesce(p_offer->'mandatory_fees','[]'::jsonb),public_note=left(coalesce(p_offer->>'public_note',''),1200),
      participant_visible=v_visible,status=v_status,updated_at=now()
    where id=v_id and (owner_user_id=v_uid or public.is_admin()) and owner_role=v_role and subject_type=v_subject and subject_id=v_subject_id
    returning id into v_id;
    if v_id is null then raise exception 'PRICING_OFFER_NOT_FOUND_OR_FORBIDDEN'; end if;
  end if;
  if v_subject='event' then
    update public.patogh_events set price=0,discounted=false,discount_percent=0 where id=v_subject_id;
  end if;
  update public.pricing_assessments_v15 set admin_decision='unreviewed',public_note='',internal_note='',reviewed_by=null,reviewed_at=null,updated_at=now() where offer_id=v_id;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values('pricing',1,now()) on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  select jsonb_build_object('id',id,'status',status,'subject_type',subject_type,'subject_id',subject_id)
    into v_result from public.pricing_offers_v15 where id=v_id;
  return v_result;
end;
$$;

create or replace function public.upsert_pricing_discount_v15(p_offer_id uuid,p_rule jsonb)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_offer public.pricing_offers_v15%rowtype; v_id uuid; v_code text; v_type text; v_value bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_offer from public.pricing_offers_v15 where id=p_offer_id for update;
  if not found then raise exception 'PRICING_OFFER_NOT_FOUND'; end if;
  if v_offer.owner_user_id<>v_uid and not public.is_admin() then raise exception 'PRICING_OFFER_ACCESS_DENIED'; end if;
  v_code:=nullif(upper(regexp_replace(trim(coalesce(p_rule->>'code','')),'[^A-Z0-9_-]','','g')),'');
  v_type:=coalesce(p_rule->>'discount_type','percent'); v_value:=coalesce(nullif(p_rule->>'discount_value','')::bigint,0);
  if v_type not in ('percent','fixed') or v_value<=0 or (v_type='percent' and v_value>100) then raise exception 'INVALID_DISCOUNT'; end if;
  if v_offer.price_amount=0 then raise exception 'DISCOUNT_REQUIRES_NONZERO_BASE_PRICE'; end if;
  v_id:=nullif(p_rule->>'id','')::uuid;
  if v_id is null then
    insert into public.pricing_discount_rules_v15(
      offer_id,code,discount_type,discount_value,max_discount,min_purchase,min_quantity,starts_at,ends_at,
      max_redemptions,per_user_limit,audience_rules,public_code,active
    ) values (
      p_offer_id,v_code,v_type,v_value,nullif(p_rule->>'max_discount','')::bigint,
      coalesce(nullif(p_rule->>'min_purchase','')::bigint,0),greatest(1,coalesce(nullif(p_rule->>'min_quantity','')::integer,1)),
      nullif(p_rule->>'starts_at','')::timestamptz,nullif(p_rule->>'ends_at','')::timestamptz,
      nullif(p_rule->>'max_redemptions','')::integer,greatest(1,coalesce(nullif(p_rule->>'per_user_limit','')::integer,1)),
      coalesce(p_rule->'audience_rules','{}'::jsonb),coalesce((p_rule->>'public_code')::boolean,false),coalesce((p_rule->>'active')::boolean,true)
    ) returning id into v_id;
  else
    update public.pricing_discount_rules_v15 set code=v_code,discount_type=v_type,discount_value=v_value,
      max_discount=nullif(p_rule->>'max_discount','')::bigint,min_purchase=coalesce(nullif(p_rule->>'min_purchase','')::bigint,0),
      min_quantity=greatest(1,coalesce(nullif(p_rule->>'min_quantity','')::integer,1)),
      starts_at=nullif(p_rule->>'starts_at','')::timestamptz,ends_at=nullif(p_rule->>'ends_at','')::timestamptz,
      max_redemptions=nullif(p_rule->>'max_redemptions','')::integer,
      per_user_limit=greatest(1,coalesce(nullif(p_rule->>'per_user_limit','')::integer,1)),
      audience_rules=coalesce(p_rule->'audience_rules','{}'::jsonb),
      public_code=coalesce((p_rule->>'public_code')::boolean,false),active=coalesce((p_rule->>'active')::boolean,true)
    where id=v_id and offer_id=p_offer_id returning id into v_id;
    if v_id is null then raise exception 'DISCOUNT_RULE_NOT_FOUND'; end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.add_pricing_market_sample_v15(p_sample jsonb)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_verified boolean;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_sample is null or jsonb_typeof(p_sample)<>'object' then raise exception 'INVALID_MARKET_SAMPLE'; end if;
  if coalesce(p_sample->>'owner_role','') not in ('venue','organizer','coordinator')
     or length(trim(coalesce(p_sample->>'service_category',''))) not between 2 and 100
     or length(trim(coalesce(p_sample->>'source_name',''))) not between 2 and 160
     or (length(trim(coalesce(p_sample->>'source_url','')))=0 and length(trim(coalesce(p_sample->>'admin_note','')))<5)
     or coalesce(nullif(p_sample->>'amount','')::bigint,0)<=0
     or coalesce(p_sample->>'price_unit','') not in ('per_person','per_event','per_hour','per_session','per_month','per_item','per_order','per_group') then
    raise exception 'INVALID_MARKET_SAMPLE_FIELDS';
  end if;
  v_verified:=coalesce((p_sample->>'verified')::boolean,false);
  insert into public.pricing_market_samples_v15(
    owner_role,service_category,price_unit,province,city,capacity_min,capacity_max,duration_minutes,
    amount,currency_code,source_name,source_url,sampled_at,verified,verified_by,verified_at,admin_note
  ) values (
    p_sample->>'owner_role',trim(p_sample->>'service_category'),p_sample->>'price_unit',
    trim(coalesce(p_sample->>'province','')),trim(coalesce(p_sample->>'city','')),
    nullif(p_sample->>'capacity_min','')::integer,nullif(p_sample->>'capacity_max','')::integer,
    nullif(p_sample->>'duration_minutes','')::integer,(p_sample->>'amount')::bigint,'IRT',
    trim(p_sample->>'source_name'),trim(coalesce(p_sample->>'source_url','')),
    coalesce(nullif(p_sample->>'sampled_at','')::date,current_date),v_verified,
    case when v_verified then v_uid else null end,case when v_verified then now() else null end,
    left(coalesce(p_sample->>'admin_note',''),1000)
  ) returning id into v_id;
  update public.pricing_assessments_v15 a set admin_decision='unreviewed',public_note='',internal_note='',reviewed_by=null,reviewed_at=null,updated_at=now()
  from public.pricing_offers_v15 o where a.offer_id=o.id and o.owner_role=(p_sample->>'owner_role')
    and lower(o.service_category)=lower(p_sample->>'service_category') and o.price_unit=(p_sample->>'price_unit');
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values('pricing',1,now()) on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return v_id;
end;
$$;

create or replace function public.verify_pricing_market_sample_v15(
  p_sample_id uuid,p_verified boolean,p_admin_note text default ''
) returns void language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_sample public.pricing_market_samples_v15%rowtype;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select * into v_sample from public.pricing_market_samples_v15 where id=p_sample_id for update;
  if not found then raise exception 'MARKET_SAMPLE_NOT_FOUND'; end if;
  update public.pricing_market_samples_v15 set verified=p_verified,
    verified_by=case when p_verified then v_uid else null end,
    verified_at=case when p_verified then now() else null end,
    admin_note=left(coalesce(nullif(p_admin_note,''),admin_note),1000)
  where id=p_sample_id;
  update public.pricing_assessments_v15 a set admin_decision='unreviewed',public_note='',internal_note='',reviewed_by=null,reviewed_at=null,updated_at=now()
  from public.pricing_offers_v15 o where a.offer_id=o.id and o.owner_role=v_sample.owner_role
    and lower(o.service_category)=lower(v_sample.service_category) and o.price_unit=v_sample.price_unit;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at) values('pricing',1,now())
    on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
end;
$$;

create or replace function public.pricing_market_snapshot_v15(p_offer_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare
  v_offer public.pricing_offers_v15%rowtype; v_n integer:=0; v_p25 numeric; v_med numeric; v_p75 numeric;
  v_scope text:=''; v_province text:=''; v_capacity integer; v_duration integer; v_amount bigint; v_position text; v_confidence text:='none'; v_delta numeric;
begin
  select * into v_offer from public.pricing_offers_v15 where id=p_offer_id;
  if not found then raise exception 'PRICING_OFFER_NOT_FOUND'; end if;
  v_amount:=case when v_offer.price_basis='negotiable' and v_offer.min_price is not null and v_offer.max_price is not null
    then ((v_offer.min_price+v_offer.max_price)/2)::bigint else v_offer.price_amount end;
  if v_offer.price_basis='official_tariff' then
    return jsonb_build_object('market_position','official_tariff_documented','sample_count',0,'confidence','none','benchmark_scope','مبنای تعرفه رسمی ثبت شده','compared_amount',v_amount);
  elsif v_offer.price_basis in ('free','sponsored') then
    return jsonb_build_object('market_position','free_or_sponsored','sample_count',0,'confidence','none','benchmark_scope','بدون هزینه مستقیم برای شرکت‌کننده','compared_amount',0);
  end if;

  if v_offer.subject_type='event' then
    select coalesce(nullif(vn.city,''),v.area,''),coalesce(vp.province,''),v.capacity,v.duration_minutes into v_scope,v_province,v_capacity,v_duration from public.patogh_events v left join public.venues vn on vn.id=v.venue_id left join public.venue_profiles vp on vp.user_id=vn.owner_id where v.id=v_offer.subject_id;
  elsif v_offer.subject_type='venue_booking' then
    select coalesce(v.city,''),coalesce(vp.province,''),e.capacity,e.duration_minutes into v_scope,v_province,v_capacity,v_duration from public.patogh_events e join public.venues v on v.id=e.venue_id left join public.venue_profiles vp on vp.user_id=v.owner_id where e.id=v_offer.subject_id;
  elsif v_offer.subject_type='coordinator_service' then
    select coalesce(nullif(vn.city,''),e.area,''),coalesce(vp.province,''),e.capacity,e.duration_minutes into v_scope,v_province,v_capacity,v_duration from public.patogh_events e left join public.venues vn on vn.id=e.venue_id left join public.venue_profiles vp on vp.user_id=vn.owner_id where e.id=v_offer.subject_id;
  elsif v_offer.subject_type='venue_menu_item' then
    select coalesce(v.city,''),coalesce(vp.province,'') into v_scope,v_province from public.venue_menu_items m join public.venues v on v.id=m.venue_id left join public.venue_profiles vp on vp.user_id=v.owner_id where m.id::text=v_offer.subject_id;
  elsif v_offer.subject_type='venue_service' then
    select coalesce(v.city,''),coalesce(vp.province,'') into v_scope,v_province from public.venues v left join public.venue_profiles vp on vp.user_id=v.owner_id where v.id::text=v_offer.subject_id;
  elsif v_offer.subject_type='conference_ticket' then
    select coalesce(nullif(vn.city,''),e.area,''),coalesce(vp.province,''),e.capacity,e.duration_minutes into v_scope,v_province,v_capacity,v_duration
      from public.conference_ticket_tiers t join public.patogh_events e on e.id=t.event_id
      left join public.venues vn on vn.id=e.venue_id left join public.venue_profiles vp on vp.user_id=vn.owner_id
      where t.id::text=v_offer.subject_id;
  else
    v_scope:='';
  end if;

  if v_scope<>'' then
    select count(*)::integer,percentile_cont(0.25) within group(order by s.amount),
      percentile_cont(0.50) within group(order by s.amount),percentile_cont(0.75) within group(order by s.amount)
    into v_n,v_p25,v_med,v_p75
    from (
      select distinct on (lower(source_name),lower(city),lower(province),capacity_min,capacity_max,duration_minutes) *
      from public.pricing_market_samples_v15
      where verified=true and sampled_at>=current_date-180
        and owner_role=v_offer.owner_role and lower(service_category)=lower(v_offer.service_category)
        and price_unit=v_offer.price_unit
      order by lower(source_name),lower(city),lower(province),capacity_min,capacity_max,duration_minutes,sampled_at desc
    ) s
    where s.verified=true and s.sampled_at>=current_date-180
      and s.owner_role=v_offer.owner_role and lower(s.service_category)=lower(v_offer.service_category)
      and s.price_unit=v_offer.price_unit and lower(s.city)=lower(v_scope)
      and ((s.capacity_min is null and s.capacity_max is null) or (v_capacity is not null and (s.capacity_min is null or v_capacity>=s.capacity_min) and (s.capacity_max is null or v_capacity<=s.capacity_max)))
      and (s.duration_minutes is null or (v_duration is not null and abs(s.duration_minutes-v_duration)<=greatest(15,ceil(v_duration*0.20)::integer)));
  end if;
  if v_n<3 then
    select count(*)::integer,percentile_cont(0.25) within group(order by s.amount),
      percentile_cont(0.50) within group(order by s.amount),percentile_cont(0.75) within group(order by s.amount)
    into v_n,v_p25,v_med,v_p75
    from (
      select distinct on (lower(source_name),case when v_scope='' then '' else lower(province) end,capacity_min,capacity_max,duration_minutes) *
      from public.pricing_market_samples_v15
      where verified=true and sampled_at>=current_date-180
        and owner_role=v_offer.owner_role and lower(service_category)=lower(v_offer.service_category)
        and price_unit=v_offer.price_unit
      order by lower(source_name),case when v_scope='' then '' else lower(province) end,capacity_min,capacity_max,duration_minutes,sampled_at desc
    ) s
    where s.verified=true and s.sampled_at>=current_date-180
      and s.owner_role=v_offer.owner_role and lower(s.service_category)=lower(v_offer.service_category)
      and s.price_unit=v_offer.price_unit
      and (v_scope='' or lower(s.city)=lower(v_scope) or (v_province<>'' and lower(s.province)=lower(v_province)))
      and ((s.capacity_min is null and s.capacity_max is null) or (v_capacity is not null and (s.capacity_min is null or v_capacity>=s.capacity_min) and (s.capacity_max is null or v_capacity<=s.capacity_max)))
      and (s.duration_minutes is null or (v_duration is not null and abs(s.duration_minutes-v_duration)<=greatest(15,ceil(v_duration*0.20)::integer)));
    if v_n>=3 then v_scope:=case when v_scope='' then 'نمونه‌های کشوری' else 'نمونه‌های استانی/گسترده‌تر از شهر' end; end if;
  end if;
  if v_n<3 and v_scope<>'' then
    select count(*)::integer,percentile_cont(0.25) within group(order by s.amount),
      percentile_cont(0.50) within group(order by s.amount),percentile_cont(0.75) within group(order by s.amount)
    into v_n,v_p25,v_med,v_p75
    from (
      select distinct on (lower(source_name),capacity_min,capacity_max,duration_minutes) *
      from public.pricing_market_samples_v15
      where verified=true and sampled_at>=current_date-180
        and owner_role=v_offer.owner_role and lower(service_category)=lower(v_offer.service_category)
        and price_unit=v_offer.price_unit
      order by lower(source_name),capacity_min,capacity_max,duration_minutes,sampled_at desc
    ) s
    where s.verified=true and s.sampled_at>=current_date-180
      and s.owner_role=v_offer.owner_role and lower(s.service_category)=lower(v_offer.service_category)
      and s.price_unit=v_offer.price_unit
      and ((s.capacity_min is null and s.capacity_max is null) or (v_capacity is not null and (s.capacity_min is null or v_capacity>=s.capacity_min) and (s.capacity_max is null or v_capacity<=s.capacity_max)))
      and (s.duration_minutes is null or (v_duration is not null and abs(s.duration_minutes-v_duration)<=greatest(15,ceil(v_duration*0.20)::integer)));
    if v_n>=3 then v_scope:='نمونه‌های کشوری'; end if;
  end if;
  if v_n<3 or v_med is null then
    v_position:='insufficient_data'; v_confidence:='none';
  else
    if v_amount<v_p25 then v_position:='below_market_range';
    elsif v_amount>v_p75 then v_position:='above_market_range';
    else v_position:='within_market_range'; end if;
    v_confidence:=case when v_n>=8 then 'high' when v_n>=5 then 'medium' else 'low' end;
    if v_med<>0 then v_delta:=round(((v_amount-v_med)/v_med)*100,2); end if;
  end if;
  return jsonb_build_object(
    'market_position',v_position,'sample_count',v_n,'confidence',v_confidence,
    'benchmark_scope',case when v_scope='' then 'محدوده نامشخص' else v_scope end,
    'p25',case when v_p25 is null then null else round(v_p25)::bigint end,
    'median_amount',case when v_med is null then null else round(v_med)::bigint end,
    'p75',case when v_p75 is null then null else round(v_p75)::bigint end,
    'compared_amount',v_amount,'delta_percent',v_delta
  );
end;
$$;
revoke all on function public.pricing_market_snapshot_v15(uuid) from public,anon,authenticated;

create or replace function public.review_pricing_offer_v15(
  p_offer_id uuid,p_decision text,p_public_note text default '',p_internal_note text default ''
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_snapshot jsonb; v_position text; v_count integer; v_id uuid;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_decision not in ('accepted','request_revision','flagged','not_applicable') then raise exception 'INVALID_PRICING_DECISION'; end if;
  v_snapshot:=public.pricing_market_snapshot_v15(p_offer_id);
  v_position:=v_snapshot->>'market_position'; v_count:=coalesce((v_snapshot->>'sample_count')::integer,0);
  if p_decision='accepted' and v_position='above_market_range' and length(trim(coalesce(p_public_note,'')))<15 then
    raise exception 'ABOVE_MARKET_ACCEPTANCE_REQUIRES_PUBLIC_JUSTIFICATION';
  end if;
  if p_decision='accepted' and v_position='insufficient_data' and length(trim(coalesce(p_public_note,'')))<15 then
    raise exception 'INSUFFICIENT_MARKET_DATA_REQUIRES_PUBLIC_NOTE';
  end if;
  if p_decision in ('request_revision','flagged','not_applicable') and length(trim(coalesce(p_public_note,'')))<15 then
    raise exception 'PUBLIC_DECISION_NOTE_REQUIRED';
  end if;
  insert into public.pricing_assessments_v15(
    offer_id,market_position,sample_count,benchmark_scope,p25,median_amount,p75,compared_amount,
    delta_percent,confidence,admin_decision,public_note,internal_note,reviewed_by,reviewed_at,snapshot,updated_at
  ) values (
    p_offer_id,v_position,v_count,coalesce(v_snapshot->>'benchmark_scope',''),
    nullif(v_snapshot->>'p25','')::bigint,nullif(v_snapshot->>'median_amount','')::bigint,
    nullif(v_snapshot->>'p75','')::bigint,nullif(v_snapshot->>'compared_amount','')::bigint,
    nullif(v_snapshot->>'delta_percent','')::numeric,coalesce(v_snapshot->>'confidence','none'),p_decision,
    left(coalesce(p_public_note,''),1000),left(coalesce(p_internal_note,''),2000),v_uid,now(),v_snapshot,now()
  ) on conflict(offer_id) do update set
    market_position=excluded.market_position,sample_count=excluded.sample_count,benchmark_scope=excluded.benchmark_scope,
    p25=excluded.p25,median_amount=excluded.median_amount,p75=excluded.p75,compared_amount=excluded.compared_amount,
    delta_percent=excluded.delta_percent,confidence=excluded.confidence,admin_decision=excluded.admin_decision,
    public_note=excluded.public_note,internal_note=excluded.internal_note,reviewed_by=v_uid,reviewed_at=now(),
    snapshot=excluded.snapshot,updated_at=now()
  returning id into v_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'review_pricing_offer','pricing_offer',p_offer_id::text,
    jsonb_build_object('decision',p_decision,'market_position',v_position,'sample_count',v_count));
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values('pricing',1,now()) on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return jsonb_build_object('assessment_id',v_id,'snapshot',v_snapshot,'decision',p_decision);
end;
$$;

create or replace function public.get_admin_pricing_dashboard_v15()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb; v_samples jsonb; v_summary jsonb;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select coalesce(jsonb_agg(x.row_data order by x.updated_at desc),'[]'::jsonb) into v_rows
  from (
    select jsonb_build_object(
      'id',o.id,'owner_user_id',o.owner_user_id,'owner_role',o.owner_role,'subject_type',o.subject_type,
      'subject_id',o.subject_id,'service_category',o.service_category,'title',o.title,'price_basis',o.price_basis,
      'price_unit',o.price_unit,'price_amount',o.price_amount,'min_price',o.min_price,'max_price',o.max_price,
      'currency_code',o.currency_code,'amount_currency_unit',o.amount_currency_unit,'official_tariff_issuer',o.official_tariff_issuer,
      'official_tariff_reference',o.official_tariff_reference,'official_tariff_effective_at',o.official_tariff_effective_at,'in_kind_description',o.in_kind_description,
      'participant_visible',o.participant_visible,'status',o.status,'public_note',o.public_note,
      'market',public.pricing_market_snapshot_v15(o.id),
      'assessment',case when a.id is null then null else jsonb_build_object(
        'market_position',a.market_position,'admin_decision',a.admin_decision,'public_note',a.public_note,
        'internal_note',a.internal_note,'reviewed_at',a.reviewed_at,'sample_count',a.sample_count
      ) end,
      'created_at',o.created_at,'updated_at',o.updated_at
    ) as row_data,o.updated_at
    from public.pricing_offers_v15 o left join public.pricing_assessments_v15 a on a.offer_id=o.id
  ) x;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'owner_role',s.owner_role,'service_category',s.service_category,'price_unit',s.price_unit,
    'province',s.province,'city',s.city,'amount',s.amount,'source_name',s.source_name,'source_url',s.source_url,
    'sampled_at',s.sampled_at,'verified',s.verified,'admin_note',s.admin_note
  ) order by s.sampled_at desc),'[]'::jsonb) into v_samples
  from public.pricing_market_samples_v15 s;
  select jsonb_build_object(
    'offers',(select count(*)::integer from public.pricing_offers_v15),
    'pending_review',(select count(*)::integer from public.pricing_offers_v15 o left join public.pricing_assessments_v15 a on a.offer_id=o.id where a.id is null or a.admin_decision='unreviewed'),
    'market_samples',(select count(*)::integer from public.pricing_market_samples_v15 where verified=true and sampled_at>=current_date-180),
    'above_market',(select count(*)::integer from public.pricing_assessments_v15 where market_position='above_market_range'),
    'insufficient_data',(select count(*)::integer from public.pricing_assessments_v15 where market_position='insufficient_data')
  ) into v_summary;
  return jsonb_build_object('offers',v_rows,'market_samples',v_samples,
    'compensations',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'event_id',c.event_id,'event_title',e.title,
      'coordinator_user_id',c.coordinator_user_id,'compensation_type',c.compensation_type,'cash_amount',c.cash_amount,
      'in_kind_description',c.in_kind_description,'estimated_in_kind_value',c.estimated_in_kind_value,
      'status',c.status,'created_at',c.created_at) order by c.created_at desc),'[]'::jsonb)
      from public.coordinator_compensations_v15 c join public.patogh_events e on e.id=c.event_id),
    'summary',v_summary,'generated_at',now());
end;
$$;

create or replace function public.list_my_pricing_offers_v15()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',o.id,'owner_role',o.owner_role,'subject_type',o.subject_type,'subject_id',o.subject_id,
    'service_category',o.service_category,'title',o.title,'price_basis',o.price_basis,'price_unit',o.price_unit,
    'price_amount',o.price_amount,'min_price',o.min_price,'max_price',o.max_price,'in_kind_description',o.in_kind_description,
    'included_items',o.included_items,'mandatory_fees',o.mandatory_fees,'public_note',o.public_note,
    'participant_visible',o.participant_visible,'status',o.status,
    'market',public.pricing_market_snapshot_v15(o.id),
    'assessment',case when a.id is null then null else jsonb_build_object('admin_decision',a.admin_decision,'public_note',a.public_note,'reviewed_at',a.reviewed_at) end
  ) order by o.updated_at desc),'[]'::jsonb) into v_rows
  from public.pricing_offers_v15 o left join public.pricing_assessments_v15 a on a.offer_id=o.id
  where o.owner_user_id=v_uid or public.is_admin();
  return v_rows;
end;
$$;

create or replace function public.list_public_event_pricing_v15(p_event_id text)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_event public.patogh_events%rowtype; v_offer public.pricing_offers_v15%rowtype; v_assessment public.pricing_assessments_v15%rowtype; v_discounts jsonb;
begin
  select * into v_event from public.patogh_events e where e.id=p_event_id and e.published=true
    and e.lifecycle_status in ('published','booking_open','full');
  if not found then raise exception 'PUBLIC_EVENT_NOT_FOUND'; end if;
  select * into v_offer from public.pricing_offers_v15 o where o.subject_type='event' and o.subject_id=p_event_id
    and o.participant_visible=true and o.status='active' order by o.updated_at desc limit 1;
  if found then
    select * into v_assessment from public.pricing_assessments_v15 a where a.offer_id=v_offer.id and a.admin_decision<>'unreviewed';
    select coalesce(jsonb_agg(jsonb_build_object(
      'code',d.code,'discount_type',d.discount_type,'discount_value',d.discount_value,
      'min_purchase',d.min_purchase,'min_quantity',d.min_quantity,'starts_at',d.starts_at,'ends_at',d.ends_at
    ) order by d.created_at desc),'[]'::jsonb) into v_discounts
    from public.pricing_discount_rules_v15 d where d.offer_id=v_offer.id and d.active=true and (d.public_code=true or d.code is null)
      and (d.starts_at is null or d.starts_at<=now()) and (d.ends_at is null or d.ends_at>now());
    return jsonb_build_object(
      'event_id',p_event_id,'title',v_offer.title,'price_basis',v_offer.price_basis,'price_unit',v_offer.price_unit,
      'price_amount',v_offer.price_amount,'min_price',v_offer.min_price,'max_price',v_offer.max_price,
      'currency_code',v_offer.currency_code,'amount_currency_unit',v_offer.amount_currency_unit,'included_items',v_offer.included_items,'mandatory_fees',v_offer.mandatory_fees,
      'official_tariff_issuer',v_offer.official_tariff_issuer,'official_tariff_reference',v_offer.official_tariff_reference,
    'official_tariff_effective_at',v_offer.official_tariff_effective_at,
      'official_tariff_effective_at',v_offer.official_tariff_effective_at,'public_note',v_offer.public_note,
      'market_assessment',case when v_assessment.id is null then null else jsonb_build_object(
        'market_position',v_assessment.market_position,'sample_count',v_assessment.sample_count,
        'benchmark_scope',v_assessment.benchmark_scope,'p25',v_assessment.p25,'median_amount',v_assessment.median_amount,
        'p75',v_assessment.p75,'delta_percent',v_assessment.delta_percent,'confidence',v_assessment.confidence,
        'admin_decision',v_assessment.admin_decision,'public_note',v_assessment.public_note,'reviewed_at',v_assessment.reviewed_at
      ) end,'public_discounts',v_discounts,'checkout_enabled',(v_offer.price_amount=0 and jsonb_array_length(v_offer.mandatory_fees)=0),
      'payment_note',case when v_offer.price_amount>0 then 'نمایش تعرفه؛ پرداخت این نوع خدمت هنوز فعال نشده است.' when jsonb_array_length(v_offer.mandatory_fees)>0 then 'هزینه‌های الزامی ثبت شده‌اند؛ رزرو تا فعال‌شدن تسویه غیرفعال است.' else '' end
    );
  end if;
  return jsonb_build_object(
    'event_id',p_event_id,'title',v_event.title,'price_basis',case when coalesce(v_event.price,0)=0 then 'free' else 'self_set' end,
    'price_unit','per_person','price_amount',coalesce(v_event.price,0),
    'legacy_discount_percent',case when v_event.discounted then coalesce(v_event.discount_percent,0) else 0 end,
    'included_items','[]'::jsonb,'mandatory_fees','[]'::jsonb,'market_assessment',null,
    'public_discounts','[]'::jsonb,'checkout_enabled',coalesce(v_event.price,0)=0,
    'coordination_disclosure',(select c.participant_disclosure from public.coordinator_compensations_v15 c where c.event_id=p_event_id and c.status='accepted' order by c.updated_at desc limit 1),
    'payment_note',case when coalesce(v_event.price,0)>0 then 'پرداخت این رویداد تا تأیید درگاه فعال نیست.' else '' end
  );
end;
$$;

create or replace function public.quote_public_event_pricing_v15(
  p_event_id text,p_quantity integer default 1,p_coupon_code text default null
) returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare
  v_public jsonb; v_offer_id uuid; v_base bigint; v_discount bigint:=0; v_total bigint;
  v_rule public.pricing_discount_rules_v15%rowtype; v_code text:=nullif(upper(trim(coalesce(p_coupon_code,''))),'');
  v_qty integer:=greatest(1,least(coalesce(p_quantity,1),100)); v_status text:='none';
  v_legacy_percent integer:=0;
begin
  if v_qty<1 then raise exception 'INVALID_QUANTITY'; end if;
  v_public:=public.list_public_event_pricing_v15(p_event_id);
  v_base:=coalesce((v_public->>'price_amount')::bigint,0);
  if v_code is not null then
    select o.id into v_offer_id from public.pricing_offers_v15 o
      where o.subject_type='event' and o.subject_id=p_event_id and o.status='active' and o.participant_visible=true limit 1;
    if v_offer_id is not null then
      select * into v_rule from public.pricing_discount_rules_v15 d
      where d.offer_id=v_offer_id and upper(coalesce(d.code,''))=v_code and d.active=true
        and (d.starts_at is null or d.starts_at<=now()) and (d.ends_at is null or d.ends_at>now())
        and (d.max_redemptions is null or d.used_count<d.max_redemptions)
        and d.min_quantity<=v_qty
      limit 1;
      if not found then raise exception 'COUPON_INVALID_OR_EXPIRED'; end if;
      if v_base*v_qty<v_rule.min_purchase then raise exception 'COUPON_MINIMUM_PURCHASE_NOT_MET'; end if;
      if v_rule.discount_type='percent' then v_discount:=(v_base*v_qty*v_rule.discount_value)/100;
      else v_discount:=v_rule.discount_value; end if;
      if v_rule.max_discount is not null then v_discount:=least(v_discount,v_rule.max_discount); end if;
      v_discount:=least(v_discount,v_base*v_qty); v_status:='preview_only';
    else
      raise exception 'COUPON_NOT_SUPPORTED_FOR_THIS_EVENT';
    end if;
  else
    select o.id into v_offer_id from public.pricing_offers_v15 o
      where o.subject_type='event' and o.subject_id=p_event_id and o.status='active' and o.participant_visible=true limit 1;
    if v_offer_id is not null then
      select * into v_rule from public.pricing_discount_rules_v15 d
      where d.offer_id=v_offer_id and d.code is null and d.active=true
        and (d.starts_at is null or d.starts_at<=now()) and (d.ends_at is null or d.ends_at>now())
        and (d.max_redemptions is null or d.used_count<d.max_redemptions)
        and d.min_quantity<=v_qty and v_base*v_qty>=d.min_purchase
      order by least(case when d.discount_type='percent' then (v_base*v_qty*d.discount_value)/100 else d.discount_value end,coalesce(d.max_discount,v_base*v_qty),v_base*v_qty) desc limit 1;
      if found then
        if v_rule.discount_type='percent' then v_discount:=(v_base*v_qty*v_rule.discount_value)/100;
        else v_discount:=v_rule.discount_value; end if;
        if v_rule.max_discount is not null then v_discount:=least(v_discount,v_rule.max_discount); end if;
        v_discount:=least(v_discount,v_base*v_qty); v_status:='automatic_discount_preview';
      end if;
    end if;
    if v_status='none' then
      v_legacy_percent:=coalesce((v_public->>'legacy_discount_percent')::integer,0);
      if v_legacy_percent>0 then v_discount:=(v_base*v_qty*v_legacy_percent)/100; v_status:='legacy_discount'; end if;
    end if;
  end if;
  v_total:=greatest(0,v_base*v_qty-v_discount);
  return jsonb_build_object(
    'event_id',p_event_id,'quantity',v_qty,'unit_price',v_base,'subtotal',v_base*v_qty,
    'discount_amount',v_discount,'total',v_total,'coupon_status',v_status,
    'checkout_enabled',coalesce((v_public->>'checkout_enabled')::boolean,false) and v_total=0,
    'mandatory_fees',coalesce(v_public->'mandatory_fees','[]'::jsonb),
    'total_excludes_mandatory_fees',jsonb_array_length(coalesce(v_public->'mandatory_fees','[]'::jsonb))>0,
    'payment_note',coalesce(v_public->>'payment_note',''),
    'market_assessment',v_public->'market_assessment'
  );
end;
$$;

-- Coordinator remuneration is an agreement between the event owner and the
-- assigned coordinator. It is not a participant charge and never appears in
-- the participant-facing ticket total.
create table if not exists public.coordinator_compensations_v15 (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  coordinator_user_id uuid not null references auth.users(id) on delete cascade,
  proposer_user_id uuid not null references auth.users(id) on delete restrict,
  compensation_type text not null check (compensation_type in ('cash','in_kind','mixed','volunteer')),
  cash_amount bigint not null default 0 check (cash_amount>=0),
  in_kind_description text not null default '',
  estimated_in_kind_value bigint not null default 0 check (estimated_in_kind_value>=0),
  participant_disclosure text not null default 'هزینه هماهنگی جداگانه‌ای از شرکت‌کننده دریافت نمی‌شود.',
  status text not null default 'proposed' check (status in ('proposed','accepted','declined','cancelled')),
  coordinator_response_note text not null default '',
  responded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (compensation_type<>'cash' or cash_amount>0),
  check (compensation_type<>'in_kind' or length(trim(in_kind_description))>0),
  check (compensation_type<>'mixed' or (cash_amount>0 and length(trim(in_kind_description))>0)),
  check (compensation_type<>'volunteer' or (cash_amount=0 and estimated_in_kind_value=0))
);
create unique index if not exists coordinator_compensation_one_open_v15_idx
  on public.coordinator_compensations_v15(event_id,coordinator_user_id)
  where status in ('proposed','accepted');
alter table public.coordinator_compensations_v15 enable row level security;
revoke all on public.coordinator_compensations_v15 from public,anon,authenticated;

create or replace function public.list_event_compensation_candidates_v15(p_event_id text)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_events e where e.id=p_event_id and (
    public.is_admin() or e.host_id=v_uid
    or exists(select 1 from public.organizers o where o.id=e.organizer_id and o.owner_id=v_uid)
    or exists(select 1 from public.venues v where v.id=e.venue_id and v.owner_id=v_uid)
  )) then raise exception 'EVENT_OWNER_REQUIRED'; end if;
  with candidates as (
    select c.user_id,'coordinator'::text as staff_role,
      coalesce(nullif(cp.display_name,''),nullif(p.name,''),'هماهنگ‌کننده') as display_name,
      coalesce(p.city,'') as city,p.avatar_url
    from public.patogh_events e join public.coordinators c on c.id=e.coordinator_id
    join public.user_roles ur on ur.user_id=c.user_id and ur.role='coordinator' and ur.status='active'
    left join public.coordinator_profiles cp on cp.user_id=c.user_id
    left join public.profiles p on p.id=c.user_id
    where e.id=p_event_id
    union
    select s.user_id,s.staff_role,
      coalesce(nullif(cp.display_name,''),nullif(p.name,''),'هماهنگ‌کننده'),
      coalesce(p.city,''),p.avatar_url
    from public.event_staff s
    join public.user_roles ur on ur.user_id=s.user_id and ur.role='coordinator' and ur.status='active'
    left join public.coordinator_profiles cp on cp.user_id=s.user_id
    left join public.profiles p on p.id=s.user_id
    where s.event_id=p_event_id and s.staff_role in ('manager','coordinator')
  )
  select coalesce(jsonb_agg(jsonb_build_object('user_id',user_id,'staff_role',staff_role,'display_name',display_name,'city',city,'avatar_url',avatar_url) order by display_name),'[]'::jsonb)
  into v_rows from (select distinct on (user_id) * from candidates order by user_id,staff_role) x;
  return v_rows;
end;
$$;

create or replace function public.propose_coordinator_compensation_v15(
  p_event_id text,p_coordinator_user_id uuid,p_terms jsonb
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype; v_type text; v_cash bigint; v_value bigint; v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_terms is null or jsonb_typeof(p_terms)<>'object' then raise exception 'INVALID_COMPENSATION_TERMS'; end if;
  select * into v_event from public.patogh_events e where e.id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if not public.is_admin() and not (
    v_event.host_id=v_uid
    or exists(select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_uid)
    or exists(select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_uid)
  ) then raise exception 'EVENT_OWNER_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=p_coordinator_user_id and ur.role='coordinator' and ur.status='active') then
    raise exception 'ACTIVE_COORDINATOR_REQUIRED';
  end if;
  if not (
    exists(select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=p_coordinator_user_id)
    or exists(select 1 from public.event_staff s where s.event_id=p_event_id and s.user_id=p_coordinator_user_id and s.staff_role in ('manager','coordinator'))
  ) then raise exception 'COORDINATOR_NOT_ASSIGNED_TO_EVENT'; end if;
  v_type:=coalesce(p_terms->>'compensation_type','');
  v_cash:=coalesce(nullif(p_terms->>'cash_amount','')::bigint,0);
  v_value:=coalesce(nullif(p_terms->>'estimated_in_kind_value','')::bigint,0);
  if v_type not in ('cash','in_kind','mixed','volunteer') or v_cash<0 or v_value<0 then raise exception 'INVALID_COMPENSATION_VALUES'; end if;
  if v_type='cash' and v_cash=0 then raise exception 'CASH_COMPENSATION_AMOUNT_REQUIRED'; end if;
  if v_type='in_kind' and (length(trim(coalesce(p_terms->>'in_kind_description','')))=0 or v_value<=0 or v_cash<>0) then raise exception 'IN_KIND_COMPENSATION_DETAILS_REQUIRED'; end if;
  if v_type='mixed' and (v_cash=0 or v_value<=0 or length(trim(coalesce(p_terms->>'in_kind_description','')))=0) then raise exception 'MIXED_COMPENSATION_DETAILS_REQUIRED'; end if;
  if v_type='cash' and v_value<>0 then raise exception 'CASH_COMPENSATION_CANNOT_INCLUDE_IN_KIND_VALUE'; end if;
  if v_type='volunteer' and (v_cash<>0 or v_value<>0) then raise exception 'VOLUNTEER_COMPENSATION_MUST_BE_ZERO'; end if;
  insert into public.coordinator_compensations_v15(
    event_id,coordinator_user_id,proposer_user_id,compensation_type,cash_amount,
    in_kind_description,estimated_in_kind_value,participant_disclosure,status,updated_at
  ) values (
    p_event_id,p_coordinator_user_id,v_uid,v_type,v_cash,
    left(coalesce(p_terms->>'in_kind_description',''),1000),v_value,
    left(coalesce(p_terms->>'participant_disclosure','هزینه هماهنگی جداگانه‌ای از شرکت‌کننده دریافت نمی‌شود.'),500),'proposed',now()
  ) returning id into v_id;
  insert into public.notifications(user_id,title,body,data)
  values(p_coordinator_user_id,'پیشنهاد شرایط همکاری','برای هماهنگی یک رویداد، پیشنهاد مالی یا غیرنقدی دریافت کرده‌ای.',
    jsonb_build_object('type','coordinator_compensation_proposed','compensation_id',v_id,'event_id',p_event_id));
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'propose_coordinator_compensation','coordinator_compensation',v_id::text,
    jsonb_build_object('event_id',p_event_id,'coordinator_user_id',p_coordinator_user_id,'compensation_type',v_type));
  return v_id;
end;
$$;

create or replace function public.respond_coordinator_compensation_v15(
  p_compensation_id uuid,p_accept boolean,p_note text default ''
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_comp public.coordinator_compensations_v15%rowtype; v_offer_id uuid; v_total bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_comp from public.coordinator_compensations_v15 where id=p_compensation_id for update;
  if not found then raise exception 'COMPENSATION_NOT_FOUND'; end if;
  if v_comp.coordinator_user_id<>v_uid then raise exception 'COORDINATOR_RESPONSE_FORBIDDEN'; end if;
  if v_comp.status<>'proposed' then raise exception 'COMPENSATION_NOT_PENDING'; end if;
  update public.coordinator_compensations_v15 set status=case when p_accept then 'accepted' else 'declined' end,
    coordinator_response_note=left(coalesce(p_note,''),1000),responded_at=now(),updated_at=now()
  where id=p_compensation_id;
  if p_accept then
    v_total:=v_comp.cash_amount+v_comp.estimated_in_kind_value;
    insert into public.pricing_offers_v15(
      owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
      price_amount,in_kind_description,participant_visible,status,public_note,updated_at
    ) values (
      v_uid,'coordinator','coordinator_service',v_comp.event_id,'هماهنگی رویداد','حق‌الزحمه هماهنگی',
      case when v_comp.compensation_type='in_kind' then 'in_kind' else 'self_set' end,
      'per_event',v_total,v_comp.in_kind_description,false,'active',v_comp.participant_disclosure,now()
    ) on conflict(owner_user_id,owner_role,subject_type,subject_id) do update set
      price_basis=excluded.price_basis,price_amount=excluded.price_amount,in_kind_description=excluded.in_kind_description,
      participant_visible=false,status='active',public_note=excluded.public_note,updated_at=now()
    returning id into v_offer_id;
  end if;
  insert into public.notifications(user_id,title,body,data)
  select v_comp.proposer_user_id,'پاسخ پیشنهاد همکاری',
    case when p_accept then 'هماهنگ‌کننده شرایط همکاری را پذیرفت.' else 'هماهنگ‌کننده پیشنهاد همکاری را نپذیرفت.' end,
    jsonb_build_object('type','coordinator_compensation_response','compensation_id',p_compensation_id,'status',case when p_accept then 'accepted' else 'declined' end);
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'respond_coordinator_compensation','coordinator_compensation',p_compensation_id::text,
    jsonb_build_object('accepted',p_accept,'pricing_offer_id',v_offer_id));
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values('pricing',1,now()) on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return jsonb_build_object('status',case when p_accept then 'accepted' else 'declined' end,'pricing_offer_id',v_offer_id);
end;
$$;

create or replace function public.cancel_coordinator_compensation_on_event_close_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if new.lifecycle_status in ('cancelled','rejected') and old.lifecycle_status is distinct from new.lifecycle_status then
    update public.coordinator_compensations_v15 set status='cancelled',updated_at=now()
      where event_id=new.id and status in ('proposed','accepted');
    update public.pricing_offers_v15 set status='paused',updated_at=now()
      where (subject_type in ('event','venue_booking') and subject_id=new.id)
         or (subject_type='coordinator_service' and subject_id=new.id and owner_role='coordinator')
         or (subject_type='conference_ticket' and subject_id in (select t.id::text from public.conference_ticket_tiers t where t.event_id=new.id));
    insert into public.module_sync_pulses_v14(module_key,revision,updated_at) values('pricing',1,now())
      on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  end if;
  return new;
end;
$$;
revoke all on function public.cancel_coordinator_compensation_on_event_close_v15() from public,anon,authenticated;
drop trigger if exists trg_cancel_coordinator_compensation_on_event_close_v15 on public.patogh_events;
create trigger trg_cancel_coordinator_compensation_on_event_close_v15
after update of lifecycle_status on public.patogh_events
for each row execute function public.cancel_coordinator_compensation_on_event_close_v15();

create or replace function public.list_my_coordinator_compensations_v15()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',c.id,'event_id',c.event_id,'event_title',e.title,'coordinator_user_id',c.coordinator_user_id,
    'proposer_user_id',c.proposer_user_id,'compensation_type',c.compensation_type,'cash_amount',c.cash_amount,
    'in_kind_description',c.in_kind_description,'estimated_in_kind_value',c.estimated_in_kind_value,
    'participant_disclosure',c.participant_disclosure,'status',c.status,'coordinator_response_note',c.coordinator_response_note,
    'created_at',c.created_at
  ) order by c.created_at desc),'[]'::jsonb) into v_rows
  from public.coordinator_compensations_v15 c join public.patogh_events e on e.id=c.event_id
  where c.coordinator_user_id=v_uid or c.proposer_user_id=v_uid or public.is_admin();
  return v_rows;
end;
$$;

create or replace function public.sync_venue_menu_pricing_offer_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_owner uuid; v_category text;
begin
  select owner_id into v_owner from public.venues where id=new.venue_id;
  if v_owner is null or not exists(select 1 from public.user_roles where user_id=v_owner and role='venue' and status='active') then
    return new;
  end if;
  select coalesce(c.title,'خوراک و نوشیدنی') into v_category
  from public.venue_menu_categories c where c.id=new.category_id;
  v_category:=coalesce(v_category,'خوراک و نوشیدنی');
  insert into public.pricing_offers_v15(
    owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
    price_amount,participant_visible,status,public_note,updated_at
  ) values (
    v_owner,'venue','venue_menu_item',new.id::text,v_category,new.title,
    case when new.price=0 then 'free' else 'self_set' end,'per_item',new.price,true,
    case when new.active then 'active' else 'paused' end,'قیمت منوی میزبان؛ مبلغ سفارش در محل دریافت می‌شود.',now()
  ) on conflict(owner_user_id,owner_role,subject_type,subject_id) do update set
    service_category=excluded.service_category,title=excluded.title,price_basis=excluded.price_basis,
    price_unit=excluded.price_unit,price_amount=excluded.price_amount,participant_visible=true,
    status=excluded.status,public_note=excluded.public_note,updated_at=now();
  update public.pricing_assessments_v15 a set admin_decision='unreviewed',public_note='',internal_note='',reviewed_by=null,reviewed_at=null,updated_at=now()
    from public.pricing_offers_v15 o where a.offer_id=o.id and o.owner_user_id=v_owner and o.owner_role='venue'
      and o.subject_type='venue_menu_item' and o.subject_id=new.id::text;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at) values('pricing',1,now())
    on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return new;
end;
$$;
revoke all on function public.sync_venue_menu_pricing_offer_v15() from public,anon,authenticated;
drop trigger if exists trg_sync_venue_menu_pricing_offer_v15 on public.venue_menu_items;
create trigger trg_sync_venue_menu_pricing_offer_v15
after insert or update of title,category_id,price,active on public.venue_menu_items
for each row execute function public.sync_venue_menu_pricing_offer_v15();

create or replace function public.delete_venue_menu_pricing_offer_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  delete from public.pricing_offers_v15 where subject_type='venue_menu_item' and subject_id=old.id::text;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at) values('pricing',1,now())
    on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return old;
end;
$$;
revoke all on function public.delete_venue_menu_pricing_offer_v15() from public,anon,authenticated;
drop trigger if exists trg_delete_venue_menu_pricing_offer_v15 on public.venue_menu_items;
create trigger trg_delete_venue_menu_pricing_offer_v15
after delete on public.venue_menu_items for each row execute function public.delete_venue_menu_pricing_offer_v15();

insert into public.pricing_offers_v15(
  owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
  price_amount,participant_visible,status,public_note
)
select v.owner_id,'venue','venue_menu_item',m.id::text,coalesce(c.title,'خوراک و نوشیدنی'),m.title,
  case when m.price=0 then 'free' else 'self_set' end,'per_item',m.price,true,
  case when m.active then 'active' else 'paused' end,'قیمت منوی میزبان؛ مبلغ سفارش در محل دریافت می‌شود.'
from public.venue_menu_items m join public.venues v on v.id=m.venue_id
left join public.venue_menu_categories c on c.id=m.category_id
where exists(select 1 from public.user_roles ur where ur.user_id=v.owner_id and ur.role='venue' and ur.status='active')
on conflict(owner_user_id,owner_role,subject_type,subject_id) do nothing;

create or replace function public.list_public_event_venue_menu_pricing_v15(p_event_id text)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_venue uuid; v_rows jsonb;
begin
  select venue_id into v_venue from public.patogh_events
  where id=p_event_id and published=true and lifecycle_status in ('published','booking_open','full');
  if v_venue is null then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,'title',m.title,'description',coalesce(m.description,''),'price',m.price,
    'stock_limit',m.stock_limit,'preparation_minutes',m.preparation_minutes,
    'market_assessment',case when a.id is null then null else jsonb_build_object(
      'market_position',a.market_position,'sample_count',a.sample_count,'median_amount',a.median_amount,
      'p25',a.p25,'p75',a.p75,'confidence',a.confidence,'admin_decision',a.admin_decision,'public_note',a.public_note,'reviewed_at',a.reviewed_at
    ) end
  ) order by m.created_at desc),'[]'::jsonb) into v_rows
  from public.venue_menu_items m
  left join public.pricing_offers_v15 o on o.subject_type='venue_menu_item' and o.subject_id=m.id::text and o.status='active' and o.participant_visible=true
  left join public.pricing_assessments_v15 a on a.offer_id=o.id and a.admin_decision<>'unreviewed'
  where m.venue_id=v_venue and m.active=true and (m.stock_limit is null or m.stock_limit>0);
  return v_rows;
end;
$$;

alter function public.register_conference_v14(text,uuid)
  rename to register_conference_v14_legacy_r10;
revoke all on function public.register_conference_v14_legacy_r10(text,uuid) from public,anon,authenticated;

create or replace function public.register_conference_v14(
  p_event_id text,p_ticket_tier_id uuid default null
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype; v_tier public.conference_ticket_tiers%rowtype; v_paid_amount bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events e where e.id=p_event_id and e.event_mode='conference' and e.published=true;
  if not found then raise exception 'CONFERENCE_NOT_AVAILABLE'; end if;
  if coalesce(v_event.price,0)>0 then
    return jsonb_build_object('status','payment_required','amount',v_event.price,'message','CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED');
  end if;
  if p_ticket_tier_id is not null then
    select * into v_tier from public.conference_ticket_tiers t where t.id=p_ticket_tier_id and t.event_id=p_event_id and t.active=true;
    if not found then raise exception 'CONFERENCE_TICKET_NOT_AVAILABLE'; end if;
    if v_tier.price>0 then
      return jsonb_build_object('status','payment_required','amount',v_tier.price,'message','CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED');
    end if;
  else
    select * into v_tier from public.conference_ticket_tiers t
      where t.event_id=p_event_id and t.active=true and t.price=0 order by t.title limit 1;
    if not found then
      select min(t.price) into v_paid_amount from public.conference_ticket_tiers t
        where t.event_id=p_event_id and t.active=true and t.price>0;
      if v_paid_amount is not null then
        return jsonb_build_object('status','payment_required','amount',v_paid_amount,'message','CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED');
      end if;
    end if;
  end if;
  return public.register_conference_v14_legacy_r10(p_event_id,p_ticket_tier_id);
end;
$$;
revoke all on function public.register_conference_v14(text,uuid) from public,anon;
grant execute on function public.register_conference_v14(text,uuid) to authenticated;

create or replace function public.add_conference_ticket_tier_priced_v15(
  p_event_id text,p_title text,p_price bigint default 0,p_capacity integer default null,p_benefits jsonb default '[]'::jsonb
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype; v_id uuid; v_role text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events e where e.id=p_event_id and e.event_mode='conference' for update;
  if not found then raise exception 'CONFERENCE_EVENT_NOT_FOUND'; end if;
  if not public.is_admin() and v_event.host_id<>v_uid then raise exception 'CONFERENCE_EVENT_OWNER_REQUIRED'; end if;
  if not public.is_admin() and not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role in ('venue','organizer') and ur.status='active') then raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED'; end if;
  if length(trim(coalesce(p_title,''))) not between 2 and 80 then raise exception 'INVALID_TICKET_TITLE'; end if;
  if coalesce(p_price,-1)<0 or p_price>1000000000000 then raise exception 'INVALID_TICKET_PRICE'; end if;
  if p_capacity is not null and p_capacity not between 1 and 100000 then raise exception 'INVALID_TICKET_CAPACITY'; end if;
  if p_benefits is not null and jsonb_typeof(p_benefits)<>'array' then raise exception 'INVALID_TICKET_BENEFITS'; end if;
  insert into public.conference_ticket_tiers(event_id,title,price,capacity,benefits,active)
  values(p_event_id,trim(p_title),p_price,p_capacity,coalesce(p_benefits,'[]'::jsonb),true) returning id into v_id;
  select role into v_role from public.user_roles where user_id=v_event.host_id and role in ('organizer','venue') and status='active'
    order by case role when 'organizer' then 1 else 2 end limit 1;
  if v_role is not null then
    insert into public.pricing_offers_v15(
      owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
      price_amount,participant_visible,status,public_note
    ) values (
      v_event.host_id,v_role,'conference_ticket',v_id::text,'بلیت همایش',trim(p_title),
      case when p_price=0 then 'free' else 'self_set' end,'per_person',p_price,true,'active',
      case when p_price>0 then 'قیمت بلیت اعلام شده است؛ پرداخت تا اتصال درگاه غیرفعال است.' else 'بلیت رایگان' end
    ) on conflict(owner_user_id,owner_role,subject_type,subject_id) do update set
      title=excluded.title,price_basis=excluded.price_basis,price_amount=excluded.price_amount,
      status='active',participant_visible=true,updated_at=now();
  end if;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values('pricing',1,now()) on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return v_id;
end;
$$;

create or replace function public.list_venue_service_pricing_for_organizer_v15(p_venue_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_offer public.pricing_offers_v15%rowtype; v_assessment public.pricing_assessments_v15%rowtype;
begin
  if v_uid is null or (not public.is_admin() and not exists(
    select 1 from public.user_roles where user_id=v_uid and role='organizer' and status='active'
  )) then raise exception 'ACTIVE_ORGANIZER_REQUIRED'; end if;
  if not exists(select 1 from public.venues v where v.id=p_venue_id and v.approved=true and v.is_active=true
    and exists(select 1 from public.user_roles ur where ur.user_id=v.owner_id and ur.role='venue' and ur.status='active')) then
    raise exception 'VENUE_NOT_PUBLIC_OR_BOOKABLE';
  end if;
  select * into v_offer from public.pricing_offers_v15 o
    where o.subject_type='venue_service' and o.subject_id=p_venue_id::text
      and o.owner_role='venue' and o.status='active' limit 1;
  if not found then return jsonb_build_object('available',false,'message','میزبان هنوز تعرفه عمومی استفاده از مکان را ثبت نکرده است.'); end if;
  select * into v_assessment from public.pricing_assessments_v15 a where a.offer_id=v_offer.id and a.admin_decision<>'unreviewed';
  return jsonb_build_object(
    'available',true,'title',v_offer.title,'service_category',v_offer.service_category,
    'price_basis',v_offer.price_basis,'price_unit',v_offer.price_unit,'price_amount',v_offer.price_amount,
    'amount_currency_unit',v_offer.amount_currency_unit,'min_price',v_offer.min_price,'max_price',v_offer.max_price,
    'official_tariff_issuer',v_offer.official_tariff_issuer,'official_tariff_reference',v_offer.official_tariff_reference,
    'official_tariff_effective_at',v_offer.official_tariff_effective_at,
    'included_items',v_offer.included_items,
    'mandatory_fees',v_offer.mandatory_fees,'public_note',v_offer.public_note,
    'market_assessment',case when v_assessment.id is null then null else jsonb_build_object(
      'market_position',v_assessment.market_position,'sample_count',v_assessment.sample_count,
      'median_amount',v_assessment.median_amount,'p25',v_assessment.p25,'p75',v_assessment.p75,
      'confidence',v_assessment.confidence,'admin_decision',v_assessment.admin_decision,'public_note',v_assessment.public_note,'reviewed_at',v_assessment.reviewed_at
    ) end
  );
end;
$$;

create or replace function public.sync_club_membership_pricing_offer_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if not exists(select 1 from public.user_roles where user_id=new.owner_id and role='organizer' and status='active') then return new; end if;
  insert into public.pricing_offers_v15(
    owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
    price_amount,participant_visible,status,public_note
  ) values (
    new.owner_id,'organizer','club_membership',new.id::text,'عضویت باشگاه','حق عضویت ماهانه',
    case when new.monthly_price=0 then 'free' else 'self_set' end,'per_month',new.monthly_price,true,
    case when new.active and new.visibility='public' then 'active' else 'paused' end,
    case when new.monthly_price>0 then 'پرداخت اشتراک تا اتصال درگاه غیرفعال است.' else 'عضویت رایگان' end
  ) on conflict(owner_user_id,owner_role,subject_type,subject_id) do update set
    price_basis=excluded.price_basis,price_unit=excluded.price_unit,price_amount=excluded.price_amount,
    participant_visible=true,status=case when new.active and new.visibility='public' then 'active' else 'paused' end,public_note=excluded.public_note,updated_at=now();
  update public.pricing_assessments_v15 a set admin_decision='unreviewed',public_note='',internal_note='',reviewed_by=null,reviewed_at=null,updated_at=now()
    from public.pricing_offers_v15 o where a.offer_id=o.id and o.owner_user_id=new.owner_id and o.owner_role='organizer'
      and o.subject_type='club_membership' and o.subject_id=new.id::text;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at) values('pricing',1,now())
    on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return new;
end;
$$;
revoke all on function public.sync_club_membership_pricing_offer_v15() from public,anon,authenticated;
drop trigger if exists trg_sync_club_membership_pricing_offer_v15 on public.membership_clubs;
create trigger trg_sync_club_membership_pricing_offer_v15
after insert or update of title,monthly_price,active,visibility on public.membership_clubs
for each row execute function public.sync_club_membership_pricing_offer_v15();

create or replace function public.delete_club_membership_pricing_offer_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  delete from public.pricing_offers_v15 where subject_type='club_membership' and subject_id=old.id::text;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at) values('pricing',1,now())
    on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return old;
end;
$$;
revoke all on function public.delete_club_membership_pricing_offer_v15() from public,anon,authenticated;
drop trigger if exists trg_delete_club_membership_pricing_offer_v15 on public.membership_clubs;
create trigger trg_delete_club_membership_pricing_offer_v15
after delete on public.membership_clubs for each row execute function public.delete_club_membership_pricing_offer_v15();

create or replace function public.delete_venue_service_pricing_offer_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  delete from public.pricing_offers_v15 where subject_type='venue_service' and subject_id=old.id::text;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at) values('pricing',1,now())
    on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return old;
end;
$$;
revoke all on function public.delete_venue_service_pricing_offer_v15() from public,anon,authenticated;
drop trigger if exists trg_delete_venue_service_pricing_offer_v15 on public.venues;
create trigger trg_delete_venue_service_pricing_offer_v15
after delete on public.venues for each row execute function public.delete_venue_service_pricing_offer_v15();

create or replace function public.list_public_membership_club_pricing_v15(p_club_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_club public.membership_clubs%rowtype; v_offer public.pricing_offers_v15%rowtype; v_assessment public.pricing_assessments_v15%rowtype;
begin
  select * into v_club from public.membership_clubs c where c.id=p_club_id and c.active=true and c.visibility='public';
  if not found then raise exception 'CLUB_NOT_AVAILABLE'; end if;
  select * into v_offer from public.pricing_offers_v15 o where o.subject_type='club_membership' and o.subject_id=p_club_id::text and o.owner_role='organizer' and o.status='active' limit 1;
  if not found then return jsonb_build_object('price_amount',v_club.monthly_price,'price_unit','per_month','amount_currency_unit','toman','market_assessment',null,'checkout_enabled',v_club.monthly_price=0); end if;
  select * into v_assessment from public.pricing_assessments_v15 a where a.offer_id=v_offer.id and a.admin_decision<>'unreviewed';
  return jsonb_build_object(
    'price_amount',v_offer.price_amount,'price_unit',v_offer.price_unit,'amount_currency_unit',v_offer.amount_currency_unit,'public_note',v_offer.public_note,
    'market_assessment',case when v_assessment.id is null then null else jsonb_build_object(
      'market_position',v_assessment.market_position,'sample_count',v_assessment.sample_count,
      'median_amount',v_assessment.median_amount,'p25',v_assessment.p25,'p75',v_assessment.p75,
      'confidence',v_assessment.confidence,'admin_decision',v_assessment.admin_decision,'public_note',v_assessment.public_note,'reviewed_at',v_assessment.reviewed_at
    ) end,
    'checkout_enabled',v_offer.price_amount=0
  );
end;
$$;

create or replace function public.list_public_conference_ticket_pricing_v15(p_event_id text)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_result jsonb;
begin
  if not exists(select 1 from public.patogh_events e where e.id=p_event_id and e.event_mode='conference' and e.published=true and e.lifecycle_status in ('published','booking_open','full')) then
    raise exception 'PUBLIC_CONFERENCE_NOT_FOUND';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',t.id,'title',t.title,'price',t.price,'capacity',t.capacity,'benefits',t.benefits,
    'market_assessment',case when a.id is null then null else jsonb_build_object(
      'market_position',a.market_position,'sample_count',a.sample_count,'median_amount',a.median_amount,
      'p25',a.p25,'p75',a.p75,'confidence',a.confidence,'admin_decision',a.admin_decision,'public_note',a.public_note,'reviewed_at',a.reviewed_at
    ) end,
    'public_discounts',(select coalesce(jsonb_agg(jsonb_build_object('code',d.code,'discount_type',d.discount_type,'discount_value',d.discount_value)),'[]'::jsonb)
      from public.pricing_discount_rules_v15 d where d.offer_id=o.id and d.active=true and d.public_code=true
        and (d.starts_at is null or d.starts_at<=now()) and (d.ends_at is null or d.ends_at>now())),
    'checkout_enabled',t.price=0
  ) order by t.price,t.title),'[]'::jsonb) into v_result
  from public.conference_ticket_tiers t
  left join public.pricing_offers_v15 o on o.subject_type='conference_ticket' and o.subject_id=t.id::text and o.status='active' and o.participant_visible=true
  left join public.pricing_assessments_v15 a on a.offer_id=o.id and a.admin_decision<>'unreviewed'
  where t.event_id=p_event_id and t.active=true;
  return v_result;
end;
$$;

create or replace function public.guard_priced_event_reservation_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if new.status in ('reserved','confirmed') and new.payment_status<>'paid'
     and (exists(select 1 from public.pricing_offers_v15 o
       where o.subject_type='event' and o.subject_id=new.event_id and o.participant_visible=true
         and o.status='active' and (o.price_amount>0 or jsonb_array_length(o.mandatory_fees)>0))
       or exists(select 1 from public.patogh_events e where e.id=new.event_id and e.price>0)) then
    raise exception 'PRICED_EVENT_CHECKOUT_NOT_ENABLED';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_priced_event_reservation_v15() from public,anon,authenticated;
drop trigger if exists trg_guard_priced_event_reservation_v15 on public.reservations;
create trigger trg_guard_priced_event_reservation_v15
before insert or update of status,payment_status,event_id on public.reservations
for each row execute function public.guard_priced_event_reservation_v15();

-- Backfill public event prices as transparent active offers. Positive amounts
-- remain visible for transparency, while the database reservation guard keeps
-- unpaid booking fail-closed until payment is integrated.
insert into public.pricing_offers_v15(
  owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
  price_amount,participant_visible,status,public_note
)
select e.host_id,
  case when e.organizer_id is not null then 'organizer' else 'venue' end,
  'event',e.id,coalesce(nullif(e.category_id,''),'event'),e.title,
  case when coalesce(e.price,0)=0 then 'free' else 'self_set' end,'per_person',coalesce(e.price,0),true,
  'active',
  case when coalesce(e.price,0)=0 then 'بدون هزینه ثبت‌نام' else 'قیمت اعلام شده است؛ پرداخت تا اتصال درگاه غیرفعال است.' end
from public.patogh_events e
where e.host_id is not null and coalesce(e.event_mode,'')<>'conference'
  and (exists(select 1 from public.user_roles ur where ur.user_id=e.host_id and ur.role in ('venue','organizer') and ur.status='active'))
on conflict(owner_user_id,owner_role,subject_type,subject_id) do nothing;

update public.patogh_events e set price=0,discounted=false,discount_percent=0
where exists(select 1 from public.pricing_offers_v15 o where o.subject_type='event' and o.subject_id=e.id and o.status='active');

insert into public.pricing_offers_v15(
  owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
  price_amount,participant_visible,status,public_note
)
select e.host_id,
  case when e.organizer_id is not null then 'organizer' else 'venue' end,
  'conference_ticket',t.id::text,'بلیت همایش',t.title,
  case when t.price=0 then 'free' else 'self_set' end,'per_person',t.price,true,'active',
  case when t.price>0 then 'قیمت بلیت اعلام شده است؛ پرداخت تا اتصال درگاه غیرفعال است.' else 'بلیت رایگان' end
from public.conference_ticket_tiers t join public.patogh_events e on e.id=t.event_id
where e.host_id is not null and exists(select 1 from public.user_roles ur where ur.user_id=e.host_id and ur.role in ('venue','organizer') and ur.status='active')
on conflict(owner_user_id,owner_role,subject_type,subject_id) do nothing;

insert into public.pricing_offers_v15(
  owner_user_id,owner_role,subject_type,subject_id,service_category,title,price_basis,price_unit,
  price_amount,participant_visible,status,public_note
)
select c.owner_id,'organizer','club_membership',c.id::text,'عضویت باشگاه','حق عضویت ماهانه',
  case when c.monthly_price=0 then 'free' else 'self_set' end,'per_month',c.monthly_price,true,
  'active',
  case when c.monthly_price>0 then 'حق عضویت اعلام شده است؛ پرداخت اشتراک تا اتصال درگاه غیرفعال است.' else 'عضویت رایگان' end
from public.membership_clubs c
where c.owner_id is not null and exists(select 1 from public.user_roles ur where ur.user_id=c.owner_id and ur.role='organizer' and ur.status='active')
on conflict(owner_user_id,owner_role,subject_type,subject_id) do nothing;

create or replace function public.delete_event_pricing_offers_v15()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  delete from public.pricing_offers_v15 where
    (subject_type in ('event','venue_booking','coordinator_service') and subject_id=old.id)
    or (subject_type='conference_ticket' and subject_id in (
      select t.id::text from public.conference_ticket_tiers t where t.event_id=old.id
    ));
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at) values('pricing',1,now())
    on conflict(module_key) do update set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return old;
end;
$$;
revoke all on function public.delete_event_pricing_offers_v15() from public,anon,authenticated;
drop trigger if exists trg_delete_event_pricing_offers_v15 on public.patogh_events;
create trigger trg_delete_event_pricing_offers_v15
before delete on public.patogh_events for each row execute function public.delete_event_pricing_offers_v15();

-- Keep client tables RPC-only; public reads are through the allow-listed RPCs.
revoke all on function public.upsert_pricing_offer_v15(jsonb) from public,anon;
revoke all on function public.upsert_pricing_discount_v15(uuid,jsonb) from public,anon;
revoke all on function public.add_pricing_market_sample_v15(jsonb) from public,anon;
revoke all on function public.verify_pricing_market_sample_v15(uuid,boolean,text) from public,anon;
revoke all on function public.review_pricing_offer_v15(uuid,text,text,text) from public,anon;
revoke all on function public.get_admin_pricing_dashboard_v15() from public,anon;
revoke all on function public.list_event_compensation_candidates_v15(text) from public,anon;
revoke all on function public.propose_coordinator_compensation_v15(text,uuid,jsonb) from public,anon;
revoke all on function public.respond_coordinator_compensation_v15(uuid,boolean,text) from public,anon;
revoke all on function public.list_my_coordinator_compensations_v15() from public,anon;
revoke all on function public.add_conference_ticket_tier_priced_v15(text,text,bigint,integer,jsonb) from public,anon;
revoke all on function public.list_public_conference_ticket_pricing_v15(text) from public;
revoke all on function public.list_public_membership_club_pricing_v15(uuid) from public,anon;
revoke all on function public.list_venue_service_pricing_for_organizer_v15(uuid) from public,anon;
revoke all on function public.list_public_event_venue_menu_pricing_v15(text) from public;
revoke all on function public.list_my_pricing_offers_v15() from public,anon;
revoke all on function public.list_public_event_pricing_v15(text) from public;
revoke all on function public.quote_public_event_pricing_v15(text,integer,text) from public;
grant execute on function public.upsert_pricing_offer_v15(jsonb) to authenticated;
grant execute on function public.upsert_pricing_discount_v15(uuid,jsonb) to authenticated;
grant execute on function public.add_pricing_market_sample_v15(jsonb) to authenticated;
grant execute on function public.verify_pricing_market_sample_v15(uuid,boolean,text) to authenticated;
grant execute on function public.review_pricing_offer_v15(uuid,text,text,text) to authenticated;
grant execute on function public.get_admin_pricing_dashboard_v15() to authenticated;
grant execute on function public.list_event_compensation_candidates_v15(text) to authenticated;
grant execute on function public.propose_coordinator_compensation_v15(text,uuid,jsonb) to authenticated;
grant execute on function public.respond_coordinator_compensation_v15(uuid,boolean,text) to authenticated;
grant execute on function public.list_my_coordinator_compensations_v15() to authenticated;
grant execute on function public.add_conference_ticket_tier_priced_v15(text,text,bigint,integer,jsonb) to authenticated;
grant execute on function public.list_public_conference_ticket_pricing_v15(text) to anon,authenticated;
grant execute on function public.list_public_membership_club_pricing_v15(uuid) to authenticated;
grant execute on function public.list_venue_service_pricing_for_organizer_v15(uuid) to authenticated;
grant execute on function public.list_public_event_venue_menu_pricing_v15(text) to anon,authenticated;
grant execute on function public.list_my_pricing_offers_v15() to authenticated;
grant execute on function public.list_public_event_pricing_v15(text) to anon,authenticated;
grant execute on function public.quote_public_event_pricing_v15(text,integer,text) to anon,authenticated;

commit;
