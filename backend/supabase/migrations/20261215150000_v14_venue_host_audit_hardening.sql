-- PATOQ V14 — Host/Venue role audit hardening
-- Extends rejected-event correction to approved venue owners and aligns the
-- venue dashboard's draft -> submitted action with server authorization.
-- Staging only; apply after 20261215130000_v14_organizer_workflow_hardening.sql.

begin;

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
    where user_id=v_user and role in ('organizer','venue') and status='active'
  ) then raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED'; end if;

  select * into v_event
  from public.patogh_events e
  where e.id=p_event_id
    and (
      e.host_id=v_user
      or exists(select 1 from public.organizers o where o.id=e.organizer_id and o.owner_id=v_user)
      or exists(select 1 from public.venues v where v.id=e.venue_id and v.owner_id=v_user)
    );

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
    where user_id=v_user and role in ('organizer','venue') and status='active'
  ) then raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED'; end if;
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
    and (
      e.host_id=v_user
      or exists(select 1 from public.organizers o where o.id=e.organizer_id and o.owner_id=v_user and o.approved=true)
      or exists(select 1 from public.venues v where v.id=e.venue_id and v.owner_id=v_user and v.approved=true)
    )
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
    v_user,p_event_id,'professional_event_resubmitted',v_event.lifecycle_status,'submitted',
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
  if p_role not in ('venue','coordinator','organizer','admin') then raise exception 'INVALID_ROLE'; end if;
  if p_next_status not in ('submitted','approved','published','booking_open','full','in_progress','completed','archived','cancelled') then
    raise exception 'INVALID_EVENT_STATUS';
  end if;
  v_admin := public.is_admin();
  if p_role = 'admin' and not v_admin then raise exception 'ADMIN_REQUIRED'; end if;
  if p_role <> 'admin' and not exists (
    select 1 from public.user_roles ur where ur.user_id=v_user and ur.role=p_role and ur.status='active'
  ) then raise exception 'ACTIVE_ROLE_REQUIRED'; end if;

  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  if v_admin then
    v_allowed := true;
  elsif p_role = 'venue' then
    v_allowed := (v_event.host_id = v_user or exists (
      select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_user
    ));
  elsif p_role = 'organizer' then
    v_allowed := (v_event.host_id = v_user or exists (
      select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_user
    ));
  elsif p_role = 'coordinator' then
    v_allowed := (
      exists (select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=v_user)
      or exists (select 1 from public.event_staff s where s.event_id=v_event.id and s.user_id=v_user
        and s.staff_role in ('manager','coordinator'))
    );
  end if;
  if not v_allowed then raise exception 'EVENT_ACCESS_DENIED'; end if;

  if v_event.lifecycle_status = 'draft' and p_next_status='submitted' and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='submitted' and p_next_status='approved' and v_admin then
    v_allowed := true;
  elsif v_event.lifecycle_status='approved' and p_next_status='published' and p_role in ('organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='published' and p_next_status='booking_open' and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status in ('booking_open','full') and p_next_status='in_progress' and p_role in ('venue','coordinator','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='in_progress' and p_next_status='completed' and p_role in ('coordinator','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='completed' and p_next_status='archived' and p_role in ('organizer','admin') then
    v_allowed := true;
  elsif p_next_status='cancelled' and v_event.lifecycle_status not in ('completed','archived','cancelled') and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='full' and p_next_status='booking_open' and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  else
    v_allowed := false;
  end if;
  if not v_allowed then raise exception 'INVALID_EVENT_TRANSITION'; end if;

  update public.patogh_events
  set lifecycle_status=p_next_status,
      published=case when p_next_status in ('published','booking_open','full','in_progress','completed','archived') then true
                     when p_next_status in ('draft','submitted','cancelled') then false else published end,
      approval_status=case when p_next_status='approved' then 'approved'
                           when p_next_status='submitted' then 'pending'
                           when p_next_status='cancelled' then 'cancelled'
                           else approval_status end
  where id=p_event_id;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_user,p_event_id,'lifecycle_transition',v_event.lifecycle_status,p_next_status,
    jsonb_build_object('role',p_role,'note',left(coalesce(p_note,''),1000)));

  -- Durable in-app notification for active attendees; no external push is implied.
  insert into public.notifications(user_id,title,body,data)
  select distinct r.user_id,
    'به‌روزرسانی وضعیت رویداد',
    'وضعیت رویداد «' || v_event.title || '» به «' || p_next_status || '» تغییر کرد.',
    jsonb_build_object('type','event_lifecycle','event_id',p_event_id,'status',p_next_status)
  from public.reservations r
  where r.event_id=p_event_id and r.status in ('reserved','confirmed','waitlist')
    and r.user_id <> v_user;

  return jsonb_build_object('event_id',p_event_id,'from',v_event.lifecycle_status,'to',p_next_status);
end;
$$;

revoke all on function public.get_rejected_organizer_event_for_edit_v14(text) from public, anon;
revoke all on function public.resubmit_rejected_organizer_event_v14(text,jsonb,jsonb,text) from public, anon;
revoke all on function public.transition_event_lifecycle_v14(text,text,text,text) from public, anon;

grant execute on function public.get_rejected_organizer_event_for_edit_v14(text) to authenticated;
grant execute on function public.resubmit_rejected_organizer_event_v14(text,jsonb,jsonb,text) to authenticated;
grant execute on function public.transition_event_lifecycle_v14(text,text,text,text) to authenticated;

commit;
