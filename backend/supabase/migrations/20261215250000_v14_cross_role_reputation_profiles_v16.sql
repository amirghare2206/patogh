-- PATOQ V14/V16: cross-role verified reputation and professional profile scoring.
-- Reviews are tied to completed events and verified attendance/assignment.
begin;

alter table public.profiles
  add column if not exists reputation_public boolean not null default true;

create table if not exists public.role_reviews_v16 (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  reviewer_user_id uuid not null references auth.users(id) on delete cascade,
  reviewer_context_role text not null check (reviewer_context_role in ('participant','venue','organizer','coordinator')),
  target_user_id uuid not null references auth.users(id) on delete cascade,
  target_role text not null check (target_role in ('participant','venue','organizer','coordinator')),
  overall_score numeric(3,2) not null check (overall_score between 1 and 5),
  dimensions jsonb not null default '{}'::jsonb,
  public_comment text not null default '',
  positive_note text not null default '',
  improvement_note text not null default '',
  visibility_status text not null default 'visible' check (visibility_status in ('visible','hidden','under_review')),
  visible_after timestamptz not null default (now()+interval '48 hours'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint role_reviews_v16_not_self check (reviewer_user_id<>target_user_id),
  constraint role_reviews_v16_one_per_event unique(event_id,reviewer_user_id,target_role,target_user_id)
);

create index if not exists role_reviews_v16_target_recent_idx
  on public.role_reviews_v16(target_user_id,target_role,created_at desc)
  where visibility_status='visible';
create index if not exists role_reviews_v16_event_idx
  on public.role_reviews_v16(event_id,target_role);

alter table public.role_reviews_v16 enable row level security;
revoke all on public.role_reviews_v16 from public,anon,authenticated;

create or replace function public.role_review_dimension_keys_v16(p_role text)
returns text[]
language sql immutable
set search_path=pg_catalog,public
as $$
  select case p_role
    when 'organizer' then array['communication','planning','execution','transparency','problem_solving','value']
    when 'venue' then array['cleanliness','facilities','staff','accessibility','safety','accuracy']
    when 'coordinator' then array['punctuality','communication','problem_solving','professionalism','care']
    when 'participant' then array['respect','punctuality','cooperation','community_conduct']
    else array[]::text[]
  end
$$;

create or replace function public.submit_role_review_v16(
  p_event_id text,
  p_target_user_id uuid,
  p_target_role text,
  p_dimensions jsonb,
  p_public_comment text default '',
  p_positive_note text default '',
  p_improvement_note text default ''
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_event public.patogh_events%rowtype;
  v_keys text[];
  v_key text;
  v_dimension_count integer:=0;
  v_score numeric(3,2);
  v_context text;
  v_is_attendee boolean:=false;
  v_is_organizer boolean:=false;
  v_is_venue boolean:=false;
  v_is_coordinator boolean:=false;
  v_target_valid boolean:=false;
  v_id uuid;
  v_created timestamptz;
  v_comment text:=btrim(coalesce(p_public_comment,''));
  v_positive text:=btrim(coalesce(p_positive_note,''));
  v_improve text:=btrim(coalesce(p_improvement_note,''));
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_target_user_id is null or p_target_user_id=v_uid then raise exception 'INVALID_REVIEW_TARGET'; end if;
  if p_target_role is null or p_target_role not in ('participant','venue','organizer','coordinator') then raise exception 'INVALID_TARGET_ROLE'; end if;
  if char_length(v_comment)>1200 or char_length(v_positive)>500 or char_length(v_improve)>500 then
    raise exception 'REVIEW_TEXT_TOO_LONG';
  end if;

  select * into v_event from public.patogh_events
  where id=p_event_id and published=true and lifecycle_status in ('completed','archived');
  if not found then raise exception 'EVENT_NOT_COMPLETED'; end if;
  if coalesce(v_event.event_mode,'community')='private_family'
     or coalesce(v_event.visibility,'public') not in ('public','sponsored')
     or coalesce(v_event.access_type,'public') not in ('public','sponsored') then
    raise exception 'PRIVATE_EVENT_REVIEW_NOT_SUPPORTED';
  end if;

  if not exists(
    select 1 from public.reservations r
    join public.event_checkins_v14 ci on ci.reservation_id=r.id and ci.event_id=r.event_id
    where r.event_id=p_event_id and r.status in ('reserved','confirmed')
      and r.payment_status in ('paid','not_required') and ci.checked_in=true
  ) then raise exception 'EVENT_HAS_NO_VERIFIED_ATTENDEES'; end if;

  select exists(
    select 1 from public.reservations r
    join public.event_checkins_v14 ci on ci.reservation_id=r.id and ci.event_id=r.event_id
    where r.event_id=p_event_id and r.user_id=v_uid
      and r.status in ('reserved','confirmed')
      and r.payment_status in ('paid','not_required') and ci.checked_in=true
      and exists(select 1 from public.user_roles ur
        where ur.user_id=v_uid and ur.role='participant' and ur.status='active')
  ) into v_is_attendee;

  select exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='organizer' and ur.status='active')
    and exists(select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_uid)
    into v_is_organizer;
  select exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='venue' and ur.status='active')
    and exists(select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_uid)
    into v_is_venue;
  select exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='coordinator' and ur.status='active')
    and (
      exists(select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=v_uid)
      or exists(select 1 from public.event_staff s where s.event_id=p_event_id
        and s.user_id=v_uid and s.staff_role in ('manager','coordinator'))
    )
    into v_is_coordinator;

  if not (v_is_attendee or v_is_organizer or v_is_venue or v_is_coordinator) then
    raise exception 'VERIFIED_EVENT_RELATION_REQUIRED';
  end if;

  if p_target_role='participant' then
    select exists(
      select 1 from public.reservations r
      join public.event_checkins_v14 ci on ci.reservation_id=r.id and ci.event_id=r.event_id
      join public.user_roles ur on ur.user_id=r.user_id and ur.role='participant' and ur.status='active'
      where r.event_id=p_event_id and r.user_id=p_target_user_id
        and r.status in ('reserved','confirmed')
        and r.payment_status in ('paid','not_required') and ci.checked_in=true
    ) into v_target_valid;
  elsif p_target_role='organizer' then
    select exists(
      select 1 from public.organizers o
      join public.user_roles ur on ur.user_id=o.owner_id and ur.role='organizer' and ur.status='active'
      where o.id=v_event.organizer_id and o.owner_id=p_target_user_id
    ) into v_target_valid;
  elsif p_target_role='venue' then
    select exists(
      select 1 from public.venues v
      join public.user_roles ur on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active'
      where v.id=v_event.venue_id and v.owner_id=p_target_user_id
    ) into v_target_valid;
  elsif p_target_role='coordinator' then
    select exists(
      select 1 from public.user_roles ur
      where ur.user_id=p_target_user_id and ur.role='coordinator' and ur.status='active'
    ) and (
      exists(select 1 from public.coordinators c
        where c.id=v_event.coordinator_id and c.user_id=p_target_user_id)
      or exists(select 1 from public.event_staff s where s.event_id=p_event_id
        and s.user_id=p_target_user_id and s.staff_role in ('manager','coordinator','checkin_only'))
    ) into v_target_valid;
  end if;
  if not coalesce(v_target_valid,false) then raise exception 'TARGET_NOT_ASSIGNED_TO_EVENT'; end if;

  if p_target_role='participant' and not (v_is_organizer or v_is_venue or v_is_coordinator or v_is_attendee) then
    raise exception 'REVIEW_PERMISSION_DENIED';
  end if;

  if exists(
    select 1 from public.user_blocks b
    where (b.blocker_id=v_uid and b.blocked_id=p_target_user_id)
       or (b.blocker_id=p_target_user_id and b.blocked_id=v_uid)
  ) then raise exception 'REVIEW_UNAVAILABLE_DUE_TO_BLOCK'; end if;

  v_context:=case
    when v_is_attendee then 'participant'
    when v_is_coordinator then 'coordinator'
    when v_is_venue then 'venue'
    else 'organizer'
  end;

  v_keys:=public.role_review_dimension_keys_v16(p_target_role);
  if p_dimensions is null or jsonb_typeof(p_dimensions)<>'object' then
    raise exception 'INVALID_REVIEW_DIMENSIONS';
  end if;
  select count(*)::integer into v_dimension_count from jsonb_object_keys(p_dimensions);
  if v_dimension_count<>cardinality(v_keys) then
    raise exception 'INVALID_REVIEW_DIMENSIONS';
  end if;
  foreach v_key in array v_keys loop
    if not (p_dimensions ? v_key) or jsonb_typeof(p_dimensions->v_key)<>'number'
       or (p_dimensions->>v_key)::numeric<1 or (p_dimensions->>v_key)::numeric>5 then
      raise exception 'INVALID_REVIEW_DIMENSION:%',v_key;
    end if;
  end loop;

  select round(avg((p_dimensions->>k)::numeric),2) into v_score from unnest(v_keys) k;

  select id,created_at into v_id,v_created
  from public.role_reviews_v16
  where event_id=p_event_id and reviewer_user_id=v_uid
    and target_role=p_target_role and target_user_id=p_target_user_id
  for update;

  if v_id is not null and v_created < now()-interval '7 days' then
    raise exception 'REVIEW_EDIT_WINDOW_CLOSED';
  end if;

  insert into public.role_reviews_v16(
    event_id,reviewer_user_id,reviewer_context_role,target_user_id,target_role,
    overall_score,dimensions,public_comment,positive_note,improvement_note,visible_after,updated_at
  ) values (
    p_event_id,v_uid,v_context,p_target_user_id,p_target_role,
    v_score,p_dimensions,v_comment,v_positive,v_improve,now()+interval '48 hours',now()
  )
  on conflict(event_id,reviewer_user_id,target_role,target_user_id)
  do update set reviewer_context_role=excluded.reviewer_context_role,
    overall_score=excluded.overall_score,dimensions=excluded.dimensions,
    public_comment=excluded.public_comment,positive_note=excluded.positive_note,
    improvement_note=excluded.improvement_note,visible_after=now()+interval '48 hours',updated_at=now()
  returning id into v_id;

  -- No immediate target notification: the 48-hour blind window protects both sides
  -- from retaliatory scoring before the review becomes visible.

  return jsonb_build_object('id',v_id,'event_id',p_event_id,'target_role',p_target_role,
    'overall_score',v_score,'verified',true,'editable_until',coalesce(v_created,now())+interval '7 days');
end $$;

create or replace function public.list_my_reviewable_targets_v16()
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  with eligible as (
    select e.id,e.title,e.date_label
    from public.patogh_events e
    where e.lifecycle_status in ('completed','archived')
      and coalesce(e.event_mode,'community')<>'private_family'
      and coalesce(e.visibility,'public') in ('public','sponsored')
      and coalesce(e.access_type,'public') in ('public','sponsored')
      and exists(select 1 from public.reservations vr join public.event_checkins_v14 vci
        on vci.reservation_id=vr.id and vci.event_id=vr.event_id
        where vr.event_id=e.id and vr.status in ('reserved','confirmed')
          and vr.payment_status in ('paid','not_required') and vci.checked_in=true)
      and (
        exists(select 1 from public.reservations r join public.event_checkins_v14 ci
          on ci.reservation_id=r.id and ci.event_id=r.event_id
          where r.event_id=e.id and r.user_id=v_uid and r.status in ('reserved','confirmed')
            and r.payment_status in ('paid','not_required') and ci.checked_in=true
            and exists(select 1 from public.user_roles ur
              where ur.user_id=v_uid and ur.role='participant' and ur.status='active'))
        or exists(select 1 from public.organizers o join public.user_roles ur
          on ur.user_id=o.owner_id and ur.role='organizer' and ur.status='active'
          where o.id=e.organizer_id and o.owner_id=v_uid)
        or exists(select 1 from public.venues v join public.user_roles ur
          on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active'
          where v.id=e.venue_id and v.owner_id=v_uid)
        or exists(select 1 from public.coordinators c join public.user_roles ur
          on ur.user_id=c.user_id and ur.role='coordinator' and ur.status='active'
          where c.id=e.coordinator_id and c.user_id=v_uid)
        or exists(select 1 from public.event_staff s join public.user_roles ur
          on ur.user_id=s.user_id and ur.role='coordinator' and ur.status='active'
          where s.event_id=e.id and s.user_id=v_uid
            and s.staff_role in ('manager','coordinator'))
      )
  ), targets as (
    select el.id event_id,el.title event_title,el.date_label,
      o.owner_id target_user_id,'organizer'::text target_role,
      coalesce(p.name,'برگزارکننده') target_name
    from eligible el join public.patogh_events e on e.id=el.id
    join public.organizers o on o.id=e.organizer_id
    join public.user_roles ur on ur.user_id=o.owner_id and ur.role='organizer' and ur.status='active'
    left join public.profiles p on p.id=o.owner_id
    where o.owner_id<>v_uid
    union all
    select el.id,el.title,el.date_label,v.owner_id,'venue',
      coalesce(p.name,v.name,'میزبان')
    from eligible el join public.patogh_events e on e.id=el.id
    join public.venues v on v.id=e.venue_id
    join public.user_roles ur on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active'
    left join public.profiles p on p.id=v.owner_id
    where v.owner_id<>v_uid
    union all
    select el.id,el.title,el.date_label,c.user_id,'coordinator',
      coalesce(cp.display_name,p.name,'هماهنگ‌کننده')
    from eligible el join public.patogh_events e on e.id=el.id
    join public.coordinators c on c.id=e.coordinator_id
    join public.user_roles ur on ur.user_id=c.user_id and ur.role='coordinator' and ur.status='active'
    left join public.coordinator_profiles cp on cp.user_id=c.user_id
    left join public.profiles p on p.id=c.user_id
    where c.user_id<>v_uid
    union
    select el.id,el.title,el.date_label,s.user_id,'coordinator',
      coalesce(cp.display_name,p.name,'هماهنگ‌کننده')
    from eligible el join public.event_staff s on s.event_id=el.id
    join public.user_roles ur on ur.user_id=s.user_id and ur.role='coordinator' and ur.status='active'
    left join public.coordinator_profiles cp on cp.user_id=s.user_id
    left join public.profiles p on p.id=s.user_id
    where s.user_id<>v_uid and s.staff_role in ('manager','coordinator','checkin_only')
    union all
    select el.id,el.title,el.date_label,r.user_id,'participant',
      coalesce(p.name,'شرکت‌کننده')
    from eligible el join public.reservations r on r.event_id=el.id
    join public.event_checkins_v14 ci on ci.reservation_id=r.id and ci.event_id=r.event_id
    left join public.profiles p on p.id=r.user_id
    where r.user_id<>v_uid and r.status in ('reserved','confirmed')
      and r.payment_status in ('paid','not_required') and ci.checked_in=true
      and exists(select 1 from public.user_roles ur where ur.user_id=r.user_id and ur.role='participant' and ur.status='active')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'event_id',t.event_id,'event_title',t.event_title,'date_label',t.date_label,
    'target_user_id',t.target_user_id,'target_role',t.target_role,'target_name',t.target_name,
    'already_reviewed',exists(select 1 from public.role_reviews_v16 rr
      where rr.event_id=t.event_id and rr.reviewer_user_id=v_uid
        and rr.target_role=t.target_role and rr.target_user_id=t.target_user_id),
    'can_edit',exists(select 1 from public.role_reviews_v16 rr
      where rr.event_id=t.event_id and rr.reviewer_user_id=v_uid
        and rr.target_role=t.target_role and rr.target_user_id=t.target_user_id
        and rr.created_at>=now()-interval '7 days'),
    'existing_dimensions',(select rr.dimensions from public.role_reviews_v16 rr
      where rr.event_id=t.event_id and rr.reviewer_user_id=v_uid
        and rr.target_role=t.target_role and rr.target_user_id=t.target_user_id),
    'existing_comment',(select rr.public_comment from public.role_reviews_v16 rr
      where rr.event_id=t.event_id and rr.reviewer_user_id=v_uid
        and rr.target_role=t.target_role and rr.target_user_id=t.target_user_id),
    'existing_positive_note',(select rr.positive_note from public.role_reviews_v16 rr
      where rr.event_id=t.event_id and rr.reviewer_user_id=v_uid
        and rr.target_role=t.target_role and rr.target_user_id=t.target_user_id),
    'existing_improvement_note',(select rr.improvement_note from public.role_reviews_v16 rr
      where rr.event_id=t.event_id and rr.reviewer_user_id=v_uid
        and rr.target_role=t.target_role and rr.target_user_id=t.target_user_id)
  ) order by t.date_label desc),'[]'::jsonb)
  into v_result
  from targets t
  where not exists(select 1 from public.user_blocks b
    where (b.blocker_id=v_uid and b.blocked_id=t.target_user_id)
       or (b.blocker_id=t.target_user_id and b.blocked_id=v_uid));

  return coalesce(v_result,'[]'::jsonb);
end $$;

create or replace function public.get_role_reputation_v16(
  p_user_id uuid,p_role text,p_include_reviews boolean default true
)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_count integer:=0;
  v_avg numeric(3,2):=0;
  v_adjusted numeric(3,2):=0;
  v_confidence integer:=0;
  v_tier text:='unranked';
  v_metrics jsonb:='{}'::jsonb;
  v_reviews jsonb:='[]'::jsonb;
  v_name text;
begin
  if p_user_id is null or p_role is null or p_role not in ('participant','venue','organizer','coordinator') then
    raise exception 'INVALID_REPUTATION_SUBJECT';
  end if;
  if not exists(select 1 from public.user_roles ur
    where ur.user_id=p_user_id and ur.role=p_role and ur.status='active') then
    return jsonb_build_object('role',p_role,'tier','unranked','review_count',0,'average_score',0,
      'adjusted_score',0,'confidence',0,'metrics','{}'::jsonb,'reviews','[]'::jsonb);
  end if;

  select p.name into v_name from public.profiles p where p.id=p_user_id;

  select count(*)::integer,coalesce(round(avg(overall_score),2),0)
  into v_count,v_avg
  from public.role_reviews_v16
  where target_user_id=p_user_id and target_role=p_role and visibility_status='visible' and visible_after<=now();

  v_adjusted:=case when v_count=0 then 0 else round(((v_avg*v_count)+(3.8*5))/(v_count+5),2) end;
  v_confidence:=least(100,v_count*5);

  v_tier:=case
    when v_count>=50 and v_adjusted>=4.60 then 'elite'
    when v_count>=20 and v_adjusted>=4.30 then 'professional'
    when v_count>=8 and v_adjusted>=4.00 then 'trusted'
    when v_count>=3 and v_adjusted>=3.50 then 'emerging'
    else 'unranked'
  end;

  select coalesce(jsonb_object_agg(metric,round(avg_score,2)),'{}'::jsonb)
  into v_metrics
  from (
    select key metric,avg((value)::numeric) avg_score
    from public.role_reviews_v16 rr,
      lateral jsonb_each_text(rr.dimensions)
    where rr.target_user_id=p_user_id and rr.target_role=p_role and rr.visibility_status='visible' and rr.visible_after<=now()
    group by key
  ) m;

  if p_include_reviews then
    select coalesce(jsonb_agg(jsonb_build_object(
      'id',q.id,'score',q.overall_score,'dimensions',q.dimensions,
      'comment',q.public_comment,'positive_note',q.positive_note,
      'improvement_note',q.improvement_note,'reviewer_role',q.reviewer_context_role,
      'created_at',q.created_at,'event_title',e.title
    ) order by q.created_at desc),'[]'::jsonb)
    into v_reviews
    from (
      select * from public.role_reviews_v16
      where target_user_id=p_user_id and target_role=p_role and visibility_status='visible' and visible_after<=now()
      order by created_at desc limit 20
    ) q
    join public.patogh_events e on e.id=q.event_id;
  end if;

  return jsonb_build_object(
    'user_id',p_user_id,'role',p_role,'display_name',coalesce(v_name,'کاربر پاتوق'),
    'tier',v_tier,'review_count',v_count,'average_score',v_avg,
    'adjusted_score',v_adjusted,'confidence',v_confidence,
    'public_visible',coalesce((select p.reputation_public from public.profiles p where p.id=p_user_id),true),
    'metrics',v_metrics,'reviews',v_reviews,
    'tier_policy',jsonb_build_object(
      'emerging','۳ بازخورد و امتیاز تعدیل‌شده حداقل ۳٫۵',
      'trusted','۸ بازخورد و امتیاز تعدیل‌شده حداقل ۴',
      'professional','۲۰ بازخورد و امتیاز تعدیل‌شده حداقل ۴٫۳',
      'elite','۵۰ بازخورد و امتیاز تعدیل‌شده حداقل ۴٫۶'
    )
  );
end $$;

create or replace function public.get_my_role_reputation_v16(p_role text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  return public.get_role_reputation_v16(auth.uid(),p_role,true);
end $$;

create or replace function public.get_public_role_reputation_v16(p_user_id uuid,p_role text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
begin
  if p_role is null or p_role not in ('participant','venue','organizer','coordinator') then
    raise exception 'INVALID_REPUTATION_ROLE';
  end if;
  if not exists(select 1 from public.user_roles ur
    where ur.user_id=p_user_id and ur.role=p_role and ur.status='active') then
    return null;
  end if;
  if not coalesce((select p.reputation_public from public.profiles p where p.id=p_user_id),true) then
    return null;
  end if;
  return public.get_role_reputation_v16(p_user_id,p_role,true);
end $$;

create or replace function public.set_my_reputation_visibility_v16(p_public boolean)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.profiles set reputation_public=coalesce(p_public,false),updated_at=now()
  where id=auth.uid();
  if not found then raise exception 'PROFILE_NOT_FOUND'; end if;
end $$;

create table if not exists public.role_review_flags_v16 (
  id uuid primary key default gen_random_uuid(),
  review_id uuid not null references public.role_reviews_v16(id) on delete cascade,
  reporter_user_id uuid not null references auth.users(id) on delete cascade,
  reason text not null,
  created_at timestamptz not null default now(),
  unique(review_id,reporter_user_id)
);
alter table public.role_review_flags_v16 enable row level security;
revoke all on public.role_review_flags_v16 from public,anon,authenticated;

create or replace function public.flag_role_review_v16(p_review_id uuid,p_reason text)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(btrim(coalesce(p_reason,''))) not between 5 and 500 then
    raise exception 'INVALID_FLAG_REASON';
  end if;
  if not exists(select 1 from public.role_reviews_v16
    where id=p_review_id and visibility_status='visible' and reviewer_user_id<>v_uid) then
    raise exception 'REVIEW_NOT_FOUND_OR_SELF_REPORT';
  end if;
  insert into public.role_review_flags_v16(review_id,reporter_user_id,reason)
  values(p_review_id,v_uid,btrim(p_reason))
  on conflict(review_id,reporter_user_id) do nothing;

  if (select count(*) from public.role_review_flags_v16 where review_id=p_review_id)>=3 then
    update public.role_reviews_v16 set visibility_status='under_review',updated_at=now()
    where id=p_review_id and visibility_status='visible';
  end if;
end $$;

-- Only the review owner may inspect their own full review queue; public profile
-- RPCs return anonymized review context and never expose reviewer account IDs.
revoke all on function public.role_review_dimension_keys_v16(text) from public,anon;
revoke all on function public.submit_role_review_v16(text,uuid,text,jsonb,text,text,text) from public,anon;
revoke all on function public.list_my_reviewable_targets_v16() from public,anon;
revoke all on function public.get_role_reputation_v16(uuid,text,boolean) from public,anon,authenticated;
revoke all on function public.get_my_role_reputation_v16(text) from public,anon;
revoke all on function public.get_public_role_reputation_v16(uuid,text) from public;
revoke all on function public.flag_role_review_v16(uuid,text) from public,anon;
revoke all on function public.set_my_reputation_visibility_v16(boolean) from public,anon;
grant execute on function public.submit_role_review_v16(text,uuid,text,jsonb,text,text,text) to authenticated;
grant execute on function public.list_my_reviewable_targets_v16() to authenticated;
grant execute on function public.get_my_role_reputation_v16(text) to authenticated;
grant execute on function public.get_public_role_reputation_v16(uuid,text) to anon,authenticated;
grant execute on function public.flag_role_review_v16(uuid,text) to authenticated;
grant execute on function public.set_my_reputation_visibility_v16(boolean) to authenticated;

drop trigger if exists trg_sync_pulse_role_reviews_v16 on public.role_reviews_v16;
create trigger trg_sync_pulse_role_reviews_v16
after insert or update on public.role_reviews_v16
for each statement execute function public.touch_module_sync_pulse_v14('discovery');


create or replace function public.get_event_role_reputation_v16(p_event_id text)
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
    where e.id=p_event_id and e.published=true
      and coalesce(e.visibility,'public') in ('public','sponsored')
      and coalesce(e.access_type,'public') in ('public','sponsored')
      and coalesce(e.event_mode,'community')<>'private_family'
  ) then return '[]'::jsonb; end if;

  with event_row as (
    select * from public.patogh_events where id=p_event_id
  ), targets as (
    select distinct o.owner_id user_id,'organizer'::text role,
      coalesce(op.display_name,p.name,'برگزارکننده') display_name
    from event_row e join public.organizers o on o.id=e.organizer_id
    join public.user_roles ur on ur.user_id=o.owner_id and ur.role='organizer' and ur.status='active'
    left join public.organizer_profiles op on op.user_id=o.owner_id
    left join public.profiles p on p.id=o.owner_id
    where coalesce(p.reputation_public,true)=true
    union all
    select distinct v.owner_id,'venue',
      coalesce(vp.business_name,p.name,v.name,'میزبان')
    from event_row e join public.venues v on v.id=e.venue_id
    join public.user_roles ur on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active'
    left join public.venue_profiles vp on vp.user_id=v.owner_id
    left join public.profiles p on p.id=v.owner_id
    where coalesce(p.reputation_public,true)=true
    union all
    select distinct c.user_id,'coordinator',
      coalesce(cp.display_name,p.name,'هماهنگ‌کننده')
    from event_row e join public.coordinators c on c.id=e.coordinator_id
    join public.user_roles ur on ur.user_id=c.user_id and ur.role='coordinator' and ur.status='active'
    left join public.coordinator_profiles cp on cp.user_id=c.user_id
    left join public.profiles p on p.id=c.user_id
    where coalesce(p.reputation_public,true)=true
    union
    select distinct s.user_id,'coordinator',
      coalesce(cp.display_name,p.name,'هماهنگ‌کننده')
    from event_row e join public.event_staff s on s.event_id=e.id
    join public.user_roles ur on ur.user_id=s.user_id and ur.role='coordinator' and ur.status='active'
    left join public.coordinator_profiles cp on cp.user_id=s.user_id
    left join public.profiles p on p.id=s.user_id
    where s.staff_role in ('manager','coordinator','checkin_only')
      and coalesce(p.reputation_public,true)=true
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id',t.user_id,'role',t.role,'display_name',t.display_name,
    'tier',x.rep->>'tier','average_score',x.rep->'average_score',
    'adjusted_score',x.rep->'adjusted_score','review_count',x.rep->'review_count',
    'confidence',x.rep->'confidence'
  ) order by case t.role when 'organizer' then 1 when 'venue' then 2 else 3 end),'[]'::jsonb)
  into v_result
  from targets t
  cross join lateral (select public.get_role_reputation_v16(t.user_id,t.role,false) as rep) x;

  return coalesce(v_result,'[]'::jsonb);
end $$;

revoke all on function public.get_event_role_reputation_v16(text) from public;
grant execute on function public.get_event_role_reputation_v16(text) to anon,authenticated;


commit;
