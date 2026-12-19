-- Patogh V14 market-readiness core: event policy persistence and real admin data.
-- Apply to Staging only after backup and migration-history/schema review.
begin;

create table if not exists public.event_policies_v14 (
  event_id text primary key references public.patogh_events(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  geographic_level text not null check (geographic_level in ('محلی','شهری','منطقه‌ای','کشوری')),
  geographic_label text not null default '',
  min_age integer not null default 18 check (min_age between 18 and 120),
  max_age integer not null default 65 check (max_age between 0 and 120),
  gender_policy text not null default 'عمومی'
    check (gender_policy in ('عمومی','ویژه بانوان','ویژه آقایان','خانوادگی')),
  attendance_mode text not null default 'بزرگسال',
  sponsored boolean not null default false,
  sponsor_name text not null default '',
  no_show_penalty bigint not null default 0 check (no_show_penalty >= 0),
  updated_at timestamptz not null default now(),
  constraint event_policies_v14_age_range_check check (min_age <= max_age)
);

create index if not exists idx_event_policies_v14_owner
  on public.event_policies_v14(owner_id, updated_at desc);

-- Validate new event records server-side. This insert-only trigger avoids
-- unexpectedly blocking lifecycle updates on historical rows during migration.
create or replace function public.validate_event_insert_v14()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if new.price < 0 then raise exception 'INVALID_EVENT_PRICE'; end if;
  if new.capacity < 1 or new.capacity > 100000 then
    raise exception 'INVALID_EVENT_CAPACITY';
  end if;
  if coalesce(new.reserved_count,0) < 0 then
    raise exception 'INVALID_RESERVED_COUNT';
  end if;
  if coalesce(new.discount_percent,0) < 0 or coalesce(new.discount_percent,0) > 100 then
    raise exception 'INVALID_DISCOUNT_PERCENT';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_event_insert_v14 on public.patogh_events;
create trigger trg_validate_event_insert_v14
before insert on public.patogh_events
for each row execute function public.validate_event_insert_v14();
revoke all on function public.validate_event_insert_v14() from public, anon, authenticated;

alter table public.event_policies_v14 enable row level security;
revoke all on public.event_policies_v14 from public, anon, authenticated;

create or replace function public.upsert_event_policy_v14(
  p_event_id text,
  p_policy jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_min_age integer;
  v_max_age integer;
  v_level text;
  v_gender text;
  v_penalty bigint;
  v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if coalesce(trim(p_event_id),'') = '' then raise exception 'EVENT_REQUIRED'; end if;
  if p_policy is null or jsonb_typeof(p_policy) <> 'object' then
    raise exception 'INVALID_EVENT_POLICY';
  end if;

  select host_id into v_owner
  from public.patogh_events
  where id = p_event_id
  for update;

  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_owner is distinct from v_uid and not public.is_admin() then
    raise exception 'EVENT_POLICY_ACCESS_DENIED';
  end if;
  if not public.is_admin() and not exists (
    select 1 from public.user_roles
    where user_id = v_uid
      and role in ('venue','organizer')
      and status = 'active'
  ) then
    raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED';
  end if;

  v_level := coalesce(p_policy->>'geographic_level','شهری');
  v_gender := coalesce(p_policy->>'gender_policy','عمومی');
  v_min_age := coalesce(nullif(p_policy->>'min_age','')::integer,18);
  v_max_age := coalesce(nullif(p_policy->>'max_age','')::integer,65);
  v_penalty := coalesce(nullif(p_policy->>'no_show_penalty','')::bigint,0);

  if v_level not in ('محلی','شهری','منطقه‌ای','کشوری') then
    raise exception 'INVALID_GEOGRAPHIC_LEVEL';
  end if;
  if v_gender not in ('عمومی','ویژه بانوان','ویژه آقایان','خانوادگی') then
    raise exception 'INVALID_GENDER_POLICY';
  end if;
  if v_gender <> 'عمومی' then
    raise exception 'EVENT_GENDER_VERIFICATION_NOT_SUPPORTED';
  end if;
  if coalesce(nullif(trim(p_policy->>'attendance_mode'),''),'بزرگسال')
     not in ('بزرگسال','کودک با والد','کودک بدون والد با تحویل امن','خانوادگی','نوجوان و بزرگسال','حرفه‌ای') then
    raise exception 'INVALID_ATTENDANCE_MODE';
  end if;
  if coalesce(nullif(trim(p_policy->>'attendance_mode'),''),'بزرگسال') <> 'بزرگسال' then
    raise exception 'EVENT_DEPENDENT_BOOKING_NOT_SUPPORTED';
  end if;
  if v_min_age < 18 or v_max_age > 120 or v_min_age > v_max_age then
    raise exception 'INVALID_AGE_RANGE';
  end if;
  if v_penalty < 0 then raise exception 'INVALID_NO_SHOW_PENALTY'; end if;
  if v_penalty > 0 then
    raise exception 'NO_SHOW_PENALTY_DISABLED_UNTIL_CONSENT_FLOW';
  end if;

  insert into public.event_policies_v14(
    event_id,owner_id,geographic_level,geographic_label,min_age,max_age,
    gender_policy,attendance_mode,sponsored,sponsor_name,no_show_penalty,updated_at
  ) values (
    p_event_id,coalesce(v_owner,v_uid),v_level,coalesce(p_policy->>'geographic_label',''),
    v_min_age,v_max_age,v_gender,
    coalesce(nullif(trim(p_policy->>'attendance_mode'),''),'بزرگسال'),
    coalesce((p_policy->>'sponsored')::boolean,false),
    coalesce(p_policy->>'sponsor_name',''),v_penalty,now()
  )
  on conflict(event_id) do update set
    geographic_level=excluded.geographic_level,
    geographic_label=excluded.geographic_label,
    min_age=excluded.min_age,
    max_age=excluded.max_age,
    gender_policy=excluded.gender_policy,
    attendance_mode=excluded.attendance_mode,
    sponsored=excluded.sponsored,
    sponsor_name=excluded.sponsor_name,
    no_show_penalty=excluded.no_show_penalty,
    updated_at=now()
  where event_policies_v14.owner_id = v_uid or public.is_admin();

  select jsonb_build_object(
    'event_id',event_id,
    'geographic_level',geographic_level,
    'geographic_label',geographic_label,
    'min_age',min_age,
    'max_age',max_age,
    'gender_policy',gender_policy,
    'attendance_mode',attendance_mode,
    'sponsored',sponsored,
    'sponsor_name',sponsor_name,
    'no_show_penalty',no_show_penalty
  ) into v_result
  from public.event_policies_v14
  where event_id=p_event_id;

  if v_result is null then raise exception 'EVENT_POLICY_UPDATE_DENIED'; end if;
  return v_result;
end;
$$;
revoke all on function public.upsert_event_policy_v14(text,jsonb) from public, anon;
grant execute on function public.upsert_event_policy_v14(text,jsonb) to authenticated;

create or replace function public.list_event_policies_v14(p_event_ids text[])
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'event_id',ep.event_id,
    'geographic_level',ep.geographic_level,
    'geographic_label',ep.geographic_label,
    'min_age',ep.min_age,
    'max_age',ep.max_age,
    'gender_policy',ep.gender_policy,
    'attendance_mode',ep.attendance_mode,
    'sponsored',ep.sponsored,
    'sponsor_name',ep.sponsor_name,
    'no_show_penalty',ep.no_show_penalty
  ) order by ep.event_id),'[]'::jsonb)
  into v_rows
  from public.event_policies_v14 ep
  join public.patogh_events e on e.id=ep.event_id
  where ep.event_id = any(coalesce(p_event_ids,array[]::text[]))
    and (
      e.published = true
      or e.host_id = auth.uid()
      or public.is_admin()
    );
  return v_rows;
end;
$$;
revoke all on function public.list_event_policies_v14(text[]) from public, anon;
grant execute on function public.list_event_policies_v14(text[]) to authenticated;

create or replace function public.get_admin_overview_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  return jsonb_build_object(
    'total_users',(select count(*)::integer from public.profiles),
    'active_venue_roles',(select count(*)::integer from public.user_roles where role='venue' and status='active'),
    'active_coordinator_roles',(select count(*)::integer from public.user_roles where role='coordinator' and status='active'),
    'active_organizer_roles',(select count(*)::integer from public.user_roles where role='organizer' and status='active'),
    'pending_role_requests',(select count(*)::integer from public.role_requests where status in ('pending','needs_changes')),
    'pending_event_reviews',(select count(*)::integer from public.patogh_events where lifecycle_status='submitted'),
    'published_events',(select count(*)::integer from public.patogh_events where published=true and lifecycle_status in ('published','booking_open','full','in_progress')),
    'active_reservations',(select count(*)::integer from public.reservations where status in ('reserved','confirmed')),
    'waitlist_reservations',(select count(*)::integer from public.reservations where status='waitlist'),
    'open_moderation_reports',(select count(*)::integer from public.moderation_reports where status in ('open','reviewing')),
    'generated_at',now()
  );
end;
$$;
revoke all on function public.get_admin_overview_v14() from public, anon;
grant execute on function public.get_admin_overview_v14() to authenticated;

create or replace function public.list_admin_users_v14(
  p_search text default null,
  p_limit integer default 100
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb)
  into v_rows
  from (
    select
      p.id,
      p.name,
      p.phone,
      p.city,
      p.created_at,
      coalesce((
        select jsonb_agg(jsonb_build_object('role',ur.role,'status',ur.status) order by ur.role)
        from public.user_roles ur
        where ur.user_id=p.id
      ),'[]'::jsonb) as roles
    from public.profiles p
    where coalesce(trim(p_search),'') = ''
       or p.name ilike '%' || trim(p_search) || '%'
       or coalesce(p.phone,'') ilike '%' || trim(p_search) || '%'
    order by p.created_at desc
    limit greatest(1,least(coalesce(p_limit,100),200))
  ) x;

  return v_rows;
end;
$$;
revoke all on function public.list_admin_users_v14(text,integer) from public, anon;
grant execute on function public.list_admin_users_v14(text,integer) to authenticated;

create or replace function public.list_admin_professional_entities_v14(
  p_search text default null,
  p_limit integer default 200
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select coalesce(jsonb_agg(x.row_data order by x.display_name),'[]'::jsonb)
  into v_rows
  from (
    select entities.display_name, entities.row_data
    from (
      select
        coalesce(vp.business_name,p.name) as display_name,
        jsonb_build_object(
          'user_id',p.id,'role','venue',
          'display_name',coalesce(vp.business_name,p.name),
          'city',coalesce(vp.city,p.city),
          'status',ur.status,
          'category',coalesce(vp.business_type,''),
          'experience_years',null,
          'capacity',coalesce(vp.capacity,0)
        ) as row_data
      from public.user_roles ur
      join public.profiles p on p.id=ur.user_id
      left join public.venue_profiles vp on vp.user_id=p.id
      where ur.role='venue'
        and (coalesce(trim(p_search),'')='' or coalesce(vp.business_name,p.name) ilike '%'||trim(p_search)||'%')

      union all

      select
        coalesce(cp.display_name,p.name) as display_name,
        jsonb_build_object(
          'user_id',p.id,'role','coordinator',
          'display_name',coalesce(cp.display_name,p.name),
          'city',coalesce(p.city,''),
          'status',ur.status,
          'category',coalesce(array_to_string(cp.specialties,', '),''),
          'experience_years',coalesce(cp.experience_years,0),
          'capacity',null
        ) as row_data
      from public.user_roles ur
      join public.profiles p on p.id=ur.user_id
      left join public.coordinator_profiles cp on cp.user_id=p.id
      where ur.role='coordinator'
        and (coalesce(trim(p_search),'')='' or coalesce(cp.display_name,p.name) ilike '%'||trim(p_search)||'%')

      union all

      select
        coalesce(op.display_name,p.name) as display_name,
        jsonb_build_object(
          'user_id',p.id,'role','organizer',
          'display_name',coalesce(op.display_name,p.name),
          'city',coalesce(p.city,''),
          'status',ur.status,
          'category',coalesce(op.entity_type,''),
          'experience_years',coalesce(op.experience_years,0),
          'capacity',null
        ) as row_data
      from public.user_roles ur
      join public.profiles p on p.id=ur.user_id
      left join public.organizer_profiles op on op.user_id=p.id
      where ur.role='organizer'
        and (coalesce(trim(p_search),'')='' or coalesce(op.display_name,p.name) ilike '%'||trim(p_search)||'%')
    ) entities
    order by entities.display_name
    limit greatest(1,least(coalesce(p_limit,200),500))
  ) x;

  return v_rows;
end;
$$;
revoke all on function public.list_admin_professional_entities_v14(text,integer) from public, anon;
grant execute on function public.list_admin_professional_entities_v14(text,integer) to authenticated;



-- A reservation can only be made while the event is accepting bookings.
-- Paid events stay blocked until a provider-specific, server-verified payment
-- intent/callback flow is implemented; clients cannot bypass the gateway by
-- calling reserve_event directly.
alter table public.reservations
  drop constraint if exists reservations_payment_status_check;
alter table public.reservations
  add constraint reservations_payment_status_check
  check (payment_status in ('unpaid','pending','paid','failed','refunded','not_required'));

create or replace function public.reserve_event(
  p_event_id text,
  p_waitlist_only boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_capacity integer;
  v_reserved integer;
  v_price bigint;
  v_lifecycle text;
  v_published boolean;
  v_existing_status text;
  v_age integer;
  v_min_age integer;
  v_max_age integer;
  v_gender_policy text;
  v_attendance_mode text;
  v_status text;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  -- Debt enforcement remains disabled until users have a real server-side
  -- settlement and dispute workflow. No local-only debt may block booking.

  select capacity,price,lifecycle_status,published
    into v_capacity,v_price,v_lifecycle,v_published
  from public.patogh_events
  where id=p_event_id
  for update;

  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if not coalesce(v_published,false)
     or v_lifecycle not in ('booking_open','full') then
    raise exception 'EVENT_NOT_OPEN_FOR_BOOKING';
  end if;

  select age into v_age
  from public.profiles
  where id=v_user;
  if v_age is null then raise exception 'PROFILE_AGE_REQUIRED'; end if;

  select min_age,max_age,gender_policy,attendance_mode
    into v_min_age,v_max_age,v_gender_policy,v_attendance_mode
  from public.event_policies_v14
  where event_id=p_event_id;

  v_min_age := coalesce(v_min_age,18);
  v_max_age := coalesce(v_max_age,65);
  v_gender_policy := coalesce(v_gender_policy,'عمومی');
  v_attendance_mode := coalesce(v_attendance_mode,'بزرگسال');

  if v_age < v_min_age or v_age > v_max_age then
    raise exception 'EVENT_AGE_RESTRICTION';
  end if;
  if v_gender_policy <> 'عمومی' then
    raise exception 'EVENT_GENDER_VERIFICATION_NOT_SUPPORTED';
  end if;
  if v_attendance_mode <> 'بزرگسال' then
    raise exception 'EVENT_DEPENDENT_BOOKING_NOT_SUPPORTED';
  end if;

  if coalesce(v_price,0) > 0 then
    raise exception 'PAYMENT_REQUIRED';
  end if;
  if coalesce(v_capacity,0) < 1 then
    raise exception 'INVALID_EVENT_CAPACITY';
  end if;

  select status into v_existing_status
  from public.reservations
  where user_id=v_user and event_id=p_event_id
  for update;

  if v_existing_status = 'confirmed' then
    return jsonb_build_object(
      'status','confirmed',
      'payment_status','not_required',
      'amount',0
    );
  end if;

  select count(*)::integer
    into v_reserved
  from public.reservations
  where event_id=p_event_id
    and user_id <> v_user
    and status in ('reserved','confirmed');

  if v_existing_status = 'reserved' then
    v_status := 'reserved';
  elsif p_waitlist_only or v_reserved >= v_capacity then
    v_status := 'waitlist';
  else
    v_status := 'reserved';
  end if;

  insert into public.reservations(
    user_id,event_id,status,payment_status,amount
  ) values (
    v_user,p_event_id,v_status,'not_required',0
  )
  on conflict(user_id,event_id)
  do update set
    status=excluded.status,
    payment_status=excluded.payment_status,
    amount=0;

  update public.patogh_events
  set reserved_count=(
    select count(*)::integer
    from public.reservations
    where event_id=p_event_id
      and status in ('reserved','confirmed')
  )
  where id=p_event_id;

  return jsonb_build_object(
    'status',v_status,
    'payment_status','not_required',
    'amount',0
  );
end;
$$;
revoke all on function public.reserve_event(text,boolean) from public, anon;
grant execute on function public.reserve_event(text,boolean) to authenticated;


-- Ignore client-supplied debt amounts. The event price and no-show penalty
-- are read from server-owned records, and duplicate penalties are rejected.
create or replace function public.apply_no_show_penalty(
  p_attendance_id uuid,
  p_principal_amount bigint,
  p_penalty_amount bigint
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  raise exception 'NO_SHOW_DEBT_DISABLED_UNTIL_CONSENT_AND_PAYMENT_FLOW';
end;
$$;
revoke all on function public.apply_no_show_penalty(uuid,bigint,bigint)
  from public, anon, authenticated;



-- Venue and organizer owners may submit their own draft for moderation.
-- Archived/cancelled events are removed from the public catalogue.
create or replace function public.transition_event_lifecycle_v14(
  p_event_id text,
  p_role text,
  p_next_status text,
  p_note text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_allowed boolean := false;
  v_admin boolean := false;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role not in ('venue','coordinator','organizer','admin') then
    raise exception 'INVALID_ROLE';
  end if;
  if p_next_status not in ('submitted','approved','rejected','published','booking_open','full','in_progress','completed','archived','cancelled') then
    raise exception 'INVALID_EVENT_STATUS';
  end if;
  v_admin := public.is_admin();
  if p_role = 'admin' and not v_admin then raise exception 'ADMIN_REQUIRED'; end if;
  if p_role <> 'admin' and not exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_user and ur.role=p_role and ur.status='active'
  ) then raise exception 'ACTIVE_ROLE_REQUIRED'; end if;

  select * into v_event
  from public.patogh_events
  where id=p_event_id
  for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  if v_admin then
    v_allowed := true;
  elsif p_role = 'venue' then
    v_allowed := v_event.host_id = v_user or exists (
      select 1 from public.venues v
      where v.id=v_event.venue_id and v.owner_id=v_user
    );
  elsif p_role = 'organizer' then
    v_allowed := v_event.host_id = v_user or exists (
      select 1 from public.organizers o
      where o.id=v_event.organizer_id and o.owner_id=v_user
    );
  elsif p_role = 'coordinator' then
    v_allowed := exists (
      select 1 from public.coordinators c
      where c.id=v_event.coordinator_id and c.user_id=v_user
    ) or exists (
      select 1 from public.event_staff s
      where s.event_id=v_event.id and s.user_id=v_user
        and s.staff_role in ('manager','coordinator')
    );
  end if;
  if not v_allowed then raise exception 'EVENT_ACCESS_DENIED'; end if;

  if coalesce(v_event.price,0) > 0
     and p_next_status in ('published','booking_open','full') then
    raise exception 'PAID_EVENTS_DISABLED_UNTIL_PAYMENT_VERIFICATION';
  end if;

  if v_event.lifecycle_status='draft'
     and p_next_status='submitted'
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='submitted'
     and p_next_status='approved'
     and v_admin then
    v_allowed := true;
  elsif v_event.lifecycle_status='submitted'
     and p_next_status='rejected'
     and v_admin then
    v_allowed := true;
  elsif v_event.lifecycle_status='approved'
     and p_next_status='published'
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='published'
     and p_next_status='booking_open'
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status in ('booking_open','full')
     and p_next_status='in_progress'
     and p_role in ('venue','coordinator','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='in_progress'
     and p_next_status='completed'
     and p_role in ('coordinator','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='completed'
     and p_next_status='archived'
     and p_role in ('organizer','admin') then
    v_allowed := true;
  elsif p_next_status='cancelled'
     and v_event.lifecycle_status not in ('completed','archived','cancelled')
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='full'
     and p_next_status='booking_open'
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  else
    v_allowed := false;
  end if;
  if not v_allowed then raise exception 'INVALID_EVENT_TRANSITION'; end if;

  update public.patogh_events
  set lifecycle_status=p_next_status,
      published=case
        when p_next_status in ('published','booking_open','full','in_progress','completed') then true
        when p_next_status in ('draft','submitted','rejected','archived','cancelled') then false
        else published
      end,
      approval_status=case
        when p_next_status='approved' then 'approved'
        when p_next_status='rejected' then 'rejected'
        when p_next_status='submitted' then 'pending'
        when p_next_status='cancelled' then 'cancelled'
        else approval_status
      end
  where id=p_event_id;

  insert into public.event_operations_audit_v14(
    actor_id,event_id,action,from_status,to_status,payload
  ) values (
    v_user,p_event_id,'lifecycle_transition',v_event.lifecycle_status,p_next_status,
    jsonb_build_object('role',p_role,'note',left(coalesce(p_note,''),1000))
  );

  if v_event.host_id is not null and v_event.host_id <> v_user then
    insert into public.notifications(user_id,title,body,data)
    values (
      v_event.host_id,
      'به‌روزرسانی وضعیت رویداد',
      'وضعیت رویداد «' || v_event.title || '» به «' || p_next_status || '» تغییر کرد.',
      jsonb_build_object('type','event_lifecycle','event_id',p_event_id,'status',p_next_status)
    );
  end if;

  insert into public.notifications(user_id,title,body,data)
  select distinct r.user_id,
    'به‌روزرسانی وضعیت رویداد',
    'وضعیت رویداد «' || v_event.title || '» به «' || p_next_status || '» تغییر کرد.',
    jsonb_build_object('type','event_lifecycle','event_id',p_event_id,'status',p_next_status)
  from public.reservations r
  where r.event_id=p_event_id
    and r.status in ('reserved','confirmed','waitlist')
    and r.user_id <> v_user
    and r.user_id <> coalesce(v_event.host_id,'00000000-0000-0000-0000-000000000000'::uuid);

  return jsonb_build_object(
    'event_id',p_event_id,
    'from',v_event.lifecycle_status,
    'to',p_next_status
  );
end;
$$;
revoke all on function public.transition_event_lifecycle_v14(text,text,text,text)
  from public, anon;
grant execute on function public.transition_event_lifecycle_v14(text,text,text,text)
  to authenticated;


alter table public.patogh_events
  drop constraint if exists patogh_events_lifecycle_status_check;
alter table public.patogh_events
  add constraint patogh_events_lifecycle_status_check
  check (lifecycle_status in (
    'draft','submitted','approved','rejected','published','booking_open','full',
    'in_progress','completed','archived','cancelled'
  )) not valid;

-- Prevent professional-role users from publishing an event directly at INSERT
-- or changing moderation/lifecycle fields with a direct UPDATE. All public
-- visibility changes must go through transition_event_lifecycle_v14().
drop policy if exists events_host_insert on public.patogh_events;
drop policy if exists "events_host_insert" on public.patogh_events;
create policy events_host_insert on public.patogh_events
for insert to authenticated
with check (
  auth.uid() = host_id
  and published = false
  and lifecycle_status = 'draft'
  and approval_status in ('draft','pending')
  and (
    public.is_admin()
    or exists (
      select 1 from public.user_roles ur
      where ur.user_id=auth.uid()
        and ur.role in ('venue','organizer')
        and ur.status='active'
    )
  )
);

drop policy if exists events_host_update on public.patogh_events;
drop policy if exists "events_host_update" on public.patogh_events;
revoke update on table public.patogh_events from public, anon, authenticated;


-- Moderation reports are written and reviewed through server-side RPCs only.
alter table public.moderation_reports
  add column if not exists target_type text not null default 'other',
  add column if not exists target_id text,
  add column if not exists reviewed_by uuid references auth.users(id),
  add column if not exists review_note text,
  add column if not exists reviewed_at timestamptz;

create index if not exists idx_moderation_reports_status_created_v14
  on public.moderation_reports(status,created_at desc);

alter table public.moderation_reports enable row level security;
revoke all on public.moderation_reports from public, anon, authenticated;

create or replace function public.create_moderation_report_v14(
  p_target_type text,
  p_target_id text,
  p_reason text,
  p_details text default ''
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_target_user uuid;
  v_event_id text;
  v_report_id uuid;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_target_type is null or p_target_type not in ('user','event','post','story','community','message','other') then
    raise exception 'INVALID_REPORT_TARGET_TYPE';
  end if;
  if coalesce(length(trim(p_target_id)),0) < 1 or length(p_target_id) > 200 then
    raise exception 'INVALID_REPORT_TARGET';
  end if;
  if coalesce(length(trim(p_reason)),0) < 3 or length(p_reason) > 120 then
    raise exception 'INVALID_REPORT_REASON';
  end if;
  if length(coalesce(p_details,'')) > 1500 then
    raise exception 'REPORT_DETAILS_TOO_LONG';
  end if;

  if p_target_type='user' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then
      raise exception 'INVALID_TARGET_USER_ID';
    end if;
    v_target_user := p_target_id::uuid;
    if v_target_user=v_user then raise exception 'CANNOT_REPORT_SELF'; end if;
    if not exists(select 1 from public.profiles where id=v_target_user) then
      raise exception 'TARGET_USER_NOT_FOUND';
    end if;
  elsif p_target_type='event' then
    v_event_id := p_target_id;
    if not exists(select 1 from public.patogh_events where id=v_event_id) then
      raise exception 'TARGET_EVENT_NOT_FOUND';
    end if;
  end if;

  insert into public.moderation_reports(
    reporter_id,target_user_id,event_id,target_type,target_id,reason,details,status
  ) values (
    v_user,v_target_user,v_event_id,p_target_type,p_target_id,
    trim(p_reason),nullif(trim(coalesce(p_details,'')),''),'open'
  ) returning id into v_report_id;

  insert into public.notifications(user_id,title,body,data)
  select distinct
    p.id,
    'گزارش تخلف جدید',
    'یک گزارش جدید برای بررسی ثبت شده است.',
    jsonb_build_object(
      'type','moderation_report',
      'report_id',v_report_id,
      'status','open'
    )
  from public.profiles p
  where p.role='admin'
     or exists (
       select 1 from public.user_roles ur
       where ur.user_id=p.id and ur.role='admin' and ur.status='active'
     );

  return v_report_id;
end;
$$;
revoke all on function public.create_moderation_report_v14(text,text,text,text) from public, anon;
grant execute on function public.create_moderation_report_v14(text,text,text,text) to authenticated;

create or replace function public.list_admin_moderation_reports_v14(
  p_status text default null,
  p_limit integer default 100
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_status is not null and p_status not in ('open','reviewing','resolved','dismissed') then
    raise exception 'INVALID_REPORT_STATUS';
  end if;

  select coalesce(jsonb_agg(x.row_data order by x.created_at desc),'[]'::jsonb)
  into v_rows
  from (
    select
      r.created_at,
      jsonb_build_object(
        'id',r.id,
        'reporter_id',r.reporter_id,
        'reporter_name',coalesce(reporter.name,'کاربر حذف‌شده'),
        'target_user_id',r.target_user_id,
        'target_user_name',target_user.name,
        'event_id',r.event_id,
        'event_title',e.title,
        'target_type',r.target_type,
        'target_id',r.target_id,
        'reason',r.reason,
        'details',r.details,
        'status',r.status,
        'reviewed_by',r.reviewed_by,
        'review_note',r.review_note,
        'reviewed_at',r.reviewed_at,
        'created_at',r.created_at
      ) as row_data
    from public.moderation_reports r
    left join public.profiles reporter on reporter.id=r.reporter_id
    left join public.profiles target_user on target_user.id=r.target_user_id
    left join public.patogh_events e on e.id=r.event_id
    where p_status is null or r.status=p_status
    order by r.created_at desc
    limit greatest(1,least(coalesce(p_limit,100),300))
  ) x;
  return v_rows;
end;
$$;
revoke all on function public.list_admin_moderation_reports_v14(text,integer) from public, anon;
grant execute on function public.list_admin_moderation_reports_v14(text,integer) to authenticated;

create or replace function public.review_moderation_report_v14(
  p_report_id uuid,
  p_decision text,
  p_note text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
  v_reporter uuid;
begin
  if v_uid is null or not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_decision is null or p_decision not in ('reviewing','resolved','dismissed') then
    raise exception 'INVALID_REVIEW_DECISION';
  end if;
  if coalesce(length(trim(p_note)),0) < 3 or length(p_note) > 1000 then
    raise exception 'REVIEW_NOTE_REQUIRED';
  end if;

  select reporter_id into v_reporter
  from public.moderation_reports
  where id=p_report_id
  for update;
  if not found then raise exception 'REPORT_NOT_FOUND'; end if;

  update public.moderation_reports
  set status=p_decision,
      reviewed_by=v_uid,
      review_note=trim(p_note),
      reviewed_at=now()
  where id=p_report_id
  returning status into v_status;

  insert into public.audit_logs(
    actor_id,action,entity_type,entity_id,payload
  ) values (
    v_uid,'review_moderation_report','moderation_report',p_report_id::text,
    jsonb_build_object('status',v_status,'review_note',trim(p_note))
  );

  insert into public.notifications(user_id,title,body,data)
  values (
    v_reporter,
    'گزارش شما بررسی شد',
    case when v_status='resolved' then 'گزارش شما رسیدگی شد.'
         when v_status='dismissed' then 'گزارش شما پس از بررسی بسته شد.'
         else 'گزارش شما در حال بررسی است.' end,
    jsonb_build_object('type','moderation_report','report_id',p_report_id,'status',v_status)
  );

  return jsonb_build_object('id',p_report_id,'status',v_status);
end;
$$;
revoke all on function public.review_moderation_report_v14(uuid,text,text) from public, anon;
grant execute on function public.review_moderation_report_v14(uuid,text,text) to authenticated;

commit;
