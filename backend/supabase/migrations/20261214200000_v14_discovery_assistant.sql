-- Patogh V14 Batch 4 / Stage 7: privacy-aware experience discovery.
-- Apply to Staging after Batch 3 and the full V14 migration chain.
begin;

create table if not exists public.patogh_feature_flags_v14 (
  feature_key text primary key,
  enabled boolean not null default false,
  updated_at timestamptz not null default now()
);
insert into public.patogh_feature_flags_v14(feature_key,enabled)
values('batch4',false)
on conflict(feature_key) do nothing;
alter table public.patogh_feature_flags_v14 enable row level security;
revoke all on public.patogh_feature_flags_v14 from public,anon,authenticated;

create table if not exists public.discovery_interactions_v14 (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  entity_type text not null check (entity_type in ('event','venue')),
  entity_id text not null,
  action text not null check (action in ('view','hide')),
  created_at timestamptz not null default now(),
  unique(user_id,entity_type,entity_id)
);
create index if not exists discovery_interactions_v14_user_action_idx
  on public.discovery_interactions_v14(user_id,action,created_at desc);
create index if not exists patogh_events_discovery_v14_idx
  on public.patogh_events(area,price,lifecycle_status)
  where published=true and approval_status='approved';
create index if not exists patogh_events_discovery_tags_v14_idx
  on public.patogh_events using gin(tags);
create index if not exists venue_profiles_discovery_city_v14_idx
  on public.venue_profiles(city,user_id);
create index if not exists user_roles_discovery_venue_v14_idx
  on public.user_roles(user_id,status) where role='venue';

alter table public.discovery_interactions_v14 enable row level security;
revoke all on public.discovery_interactions_v14 from public,anon,authenticated;

create table if not exists public.patogh_assistant_usage_v14 (
  user_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null default current_date,
  request_count integer not null default 0 check (request_count between 0 and 20),
  updated_at timestamptz not null default now(),
  primary key(user_id,usage_date)
);
alter table public.patogh_assistant_usage_v14 enable row level security;
revoke all on public.patogh_assistant_usage_v14 from public,anon,authenticated;

create or replace function public.consume_patogh_assistant_quota_v14()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid:=auth.uid(); v_count integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_feature_flags_v14 where feature_key='batch4' and enabled=true) then raise exception 'BATCH4_DISABLED'; end if;
  insert into public.patogh_assistant_usage_v14 as quota_row (user_id,usage_date,request_count)
  values(v_uid,current_date,1)
  on conflict(user_id,usage_date) do update
    set request_count=quota_row.request_count+1,updated_at=now()
    where quota_row.request_count<20
  returning request_count into v_count;
  if v_count is null then raise exception 'ASSISTANT_DAILY_QUOTA_EXCEEDED'; end if;
  return v_count;
end;
$$;

create or replace function public.discover_experiences_v14(
  p_query text default null,
  p_city text default null,
  p_max_price bigint default null,
  p_limit integer default 20
) returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_city text;
  v_interests text[];
  v_tags text[];
  v_age integer;
  v_query text := left(trim(coalesce(p_query,'')),500);
  v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_feature_flags_v14 where feature_key='batch4' and enabled=true) then raise exception 'BATCH4_DISABLED'; end if;
  if p_max_price is not null and p_max_price < 0 then raise exception 'INVALID_MAX_PRICE'; end if;
  if p_max_price is not null and p_max_price > 10000000000 then raise exception 'MAX_PRICE_TOO_HIGH'; end if;
  select coalesce(nullif(trim(p_city),''),p.city),coalesce(p.interests,'{}'),
    coalesce(p.personality_tags,'{}'),p.age
  into v_city,v_interests,v_tags,v_age
  from public.profiles p where p.id=v_uid and p.onboarding_completed=true;
  if not found then raise exception 'PROFILE_ONBOARDING_REQUIRED'; end if;
  v_interests := coalesce(v_interests,'{}') || coalesce(v_tags,'{}');
  v_city := nullif(trim(coalesce(v_city,'')),'');

  with event_rows as (
    select
      'event'::text as kind,
      e.id as entity_id,
      e.title,
      coalesce(e.subtitle,'') as subtitle,
      coalesce(e.description,'') as description,
      coalesce(e.area,'') as city,
      coalesce(e.category_id,'') as category,
      coalesce(e.date_label,'') as date_label,
      coalesce(e.time_label,'') as time_label,
      e.price,
      e.capacity,
      e.reserved_count,
      coalesce(e.tags,'{}') as tags,
      e.id as event_id,
      null::uuid as venue_user_id,
      null::text as business_type,
      null::text as website,
      null::text[] as amenities,
      null::text[] as public_image_paths,
      (case when v_city is not null and lower(e.area)=lower(v_city) then 35 else 0 end
       + least(35,coalesce((select count(*)*7 from unnest(coalesce(e.tags,'{}')) as et(tag) where lower(et.tag)=any(select lower(ui.value) from unnest(v_interests) as ui(value))),0))
       + case when v_query<>'' and exists(select 1 from unnest(regexp_split_to_array(lower(v_query),'[[:space:]]+')) q(token)
            where length(q.token)>=2 and concat_ws(' ',e.title,e.subtitle,e.description,e.area,array_to_string(e.tags,' ')) ilike '%'||q.token||'%') then 20 else 0 end
       + case when p_max_price is null or e.price<=p_max_price then 5 else 0 end
       + case when greatest(e.capacity-coalesce(e.reserved_count,0),0)>0 then 5 else 0 end
      )::integer as score,
      array_remove(array[
        case when v_city is not null and lower(e.area)=lower(v_city) then 'در شهر انتخابی شما' end,
        case when exists(select 1 from unnest(coalesce(e.tags,'{}')) as et(tag) where lower(et.tag)=any(select lower(ui.value) from unnest(v_interests) as ui(value))) then 'هم‌راستا با علایق شما' end,
        case when v_query<>'' and exists(select 1 from unnest(regexp_split_to_array(lower(v_query),'[[:space:]]+')) q(token)
            where length(q.token)>=2 and concat_ws(' ',e.title,e.subtitle,e.description,e.area,array_to_string(e.tags,' ')) ilike '%'||q.token||'%') then 'مرتبط با توضیح درخواست شما' end,
        case when e.price=0 then 'رایگان' when p_max_price is not null and e.price<=p_max_price then 'در محدوده بودجه' end,
        case when greatest(e.capacity-coalesce(e.reserved_count,0),0)>0 then 'دارای ظرفیت ثبت‌نام' end
      ],null) as reasons,
      exists(select 1 from public.discovery_interactions_v14 di
        where di.user_id=v_uid and di.entity_type='event' and di.entity_id=e.id and di.action='view') as viewed
    from public.patogh_events e
    left join public.event_policies_v14 ep on ep.event_id=e.id
    where e.published=true
      and e.approval_status='approved'
      and e.lifecycle_status in ('published','booking_open')
      and coalesce(e.access_type,'public')='public'
      and coalesce(e.visibility,'public')='public'
      and coalesce(e.gender_policy,'open') in ('open','family')
      and coalesce(e.women_only,false)=false
      and coalesce(ep.gender_policy,'عمومی')='عمومی'
      and coalesce(ep.attendance_mode,'بزرگسال')='بزرگسال'
      and coalesce(ep.min_age,e.min_age,18)<=coalesce(v_age,18)
      and coalesce(ep.max_age,e.max_age,65)>=coalesce(v_age,18)
      and coalesce(e.reserved_count,0)<coalesce(e.capacity,0)
      and (v_city is null or lower(e.area) like '%'||lower(v_city)||'%')
      and (p_max_price is null or e.price<=p_max_price)
      and not exists(select 1 from public.discovery_interactions_v14 di
        where di.user_id=v_uid and di.entity_type='event' and di.entity_id=e.id and di.action='hide')
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=v_uid and b.blocked_id=e.host_id)
           or (b.blocker_id=e.host_id and b.blocked_id=v_uid))
  ), venue_rows as (
    select
      'venue'::text as kind,
      vp.user_id::text as entity_id,
      vp.business_name as title,
      coalesce(vp.business_type,'میزبان') as subtitle,
      coalesce(vp.description,'') as description,
      coalesce(vp.city,'') as city,
      'venue'::text as category,
      ''::text as date_label,
      ''::text as time_label,
      null::bigint as price,
      coalesce(vp.capacity,0) as capacity,
      0::integer as reserved_count,
      coalesce(vp.service_tags,'{}') || coalesce(vp.amenities,'{}') as tags,
      null::text as event_id,
      vp.user_id as venue_user_id,
      vp.business_type,
      nullif(vp.website,'') as website,
      coalesce(vp.amenities,'{}') as amenities,
      coalesce(vp.public_image_paths,'{}') as public_image_paths,
      (case when v_city is not null and lower(vp.city)=lower(v_city) then 35 else 0 end
       + least(35,coalesce((select count(*)*7 from unnest(coalesce(vp.service_tags,'{}')||coalesce(vp.amenities,'{}')) as vt(tag) where lower(vt.tag)=any(select lower(ui.value) from unnest(v_interests) as ui(value))),0))
       + case when v_query<>'' and exists(select 1 from unnest(regexp_split_to_array(lower(v_query),'[[:space:]]+')) q(token)
            where length(q.token)>=2 and concat_ws(' ',vp.business_name,vp.business_type,vp.description,vp.city,array_to_string(vp.service_tags,' '),array_to_string(vp.amenities,' ')) ilike '%'||q.token||'%') then 20 else 0 end
      )::integer as score,
      array_remove(array[
        case when v_city is not null and lower(vp.city)=lower(v_city) then 'در شهر انتخابی شما' end,
        case when exists(select 1 from unnest(coalesce(vp.service_tags,'{}')||coalesce(vp.amenities,'{}')) as vt(tag) where lower(vt.tag)=any(select lower(ui.value) from unnest(v_interests) as ui(value))) then 'خدمات متناسب با علایق شما' end,
        case when v_query<>'' and exists(select 1 from unnest(regexp_split_to_array(lower(v_query),'[[:space:]]+')) q(token)
            where length(q.token)>=2 and concat_ws(' ',vp.business_name,vp.business_type,vp.description,vp.city,array_to_string(vp.service_tags,' '),array_to_string(vp.amenities,' ')) ilike '%'||q.token||'%') then 'مرتبط با توضیح درخواست شما' end
      ],null) as reasons,
      exists(select 1 from public.discovery_interactions_v14 di
        where di.user_id=v_uid and di.entity_type='venue' and di.entity_id=vp.user_id::text and di.action='view') as viewed
    from public.venue_profiles vp
    join public.user_roles ur on ur.user_id=vp.user_id and ur.role='venue' and ur.status='active'
    where vp.user_id<>v_uid
      and (v_city is null or lower(vp.city) like '%'||lower(v_city)||'%')
      and not exists(select 1 from public.discovery_interactions_v14 di
        where di.user_id=v_uid and di.entity_type='venue' and di.entity_id=vp.user_id::text and di.action='hide')
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=v_uid and b.blocked_id=vp.user_id)
           or (b.blocker_id=vp.user_id and b.blocked_id=v_uid))
  ), all_rows as (
    select * from event_rows
    union all
    select * from venue_rows
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'kind',kind,'id',entity_id,'title',title,'subtitle',subtitle,'description',description,
    'city',city,'category_id',category,'date_label',date_label,'time_label',time_label,
    'price',price,'capacity',capacity,'reserved_count',reserved_count,'tags',to_jsonb(tags),
    'event_id',event_id,'venue_user_id',venue_user_id,'business_type',business_type,
    'website',website,'amenities',to_jsonb(amenities),'public_image_paths',to_jsonb(public_image_paths),
    'score',score,'reasons',to_jsonb(reasons),'viewed',viewed
  ) order by score desc,viewed asc,title),'[]'::jsonb)
  into v_rows
  from (select * from all_rows order by score desc,viewed asc,title
        limit greatest(1,least(coalesce(p_limit,20),30))) ranked;
  return v_rows;
end;
$$;

create or replace function public.record_discovery_interaction_v14(
  p_entity_type text,
  p_entity_id text,
  p_action text
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_feature_flags_v14 where feature_key='batch4' and enabled=true) then raise exception 'BATCH4_DISABLED'; end if;
  if p_entity_type is null or p_entity_type not in ('event','venue') or p_action is null or p_action not in ('view','hide') then
    raise exception 'INVALID_DISCOVERY_INTERACTION';
  end if;
  if coalesce(length(trim(p_entity_id)),0)<1 or length(p_entity_id)>100 then
    raise exception 'INVALID_DISCOVERY_ENTITY';
  end if;
  if p_entity_type='event' then
    if not exists(select 1 from public.patogh_events e where e.id=p_entity_id
      and e.published=true and e.approval_status='approved'
      and e.lifecycle_status in ('published','booking_open')
      and coalesce(e.access_type,'public')='public'
      and coalesce(e.visibility,'public')='public') then
      raise exception 'DISCOVERY_EVENT_NOT_AVAILABLE';
    end if;
  else
    if not exists(select 1 from public.venue_profiles vp join public.user_roles ur
      on ur.user_id=vp.user_id and ur.role='venue' and ur.status='active'
      where vp.user_id::text=p_entity_id) then
      raise exception 'DISCOVERY_VENUE_NOT_AVAILABLE';
    end if;
  end if;
  insert into public.discovery_interactions_v14(user_id,entity_type,entity_id,action)
  values(v_uid,p_entity_type,p_entity_id,p_action)
  on conflict(user_id,entity_type,entity_id) do update
    set action=excluded.action,created_at=now();
  return true;
end;
$$;

revoke all on function public.consume_patogh_assistant_quota_v14() from public,anon,authenticated;
revoke all on function public.discover_experiences_v14(text,text,bigint,integer) from public,anon,authenticated;
revoke all on function public.record_discovery_interaction_v14(text,text,text) from public,anon,authenticated;
grant execute on function public.consume_patogh_assistant_quota_v14() to authenticated;
grant execute on function public.discover_experiences_v14(text,text,bigint,integer) to authenticated;
grant execute on function public.record_discovery_interaction_v14(text,text,text) to authenticated;

commit;
