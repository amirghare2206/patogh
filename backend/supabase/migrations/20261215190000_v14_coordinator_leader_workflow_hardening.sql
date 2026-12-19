-- Patoq V14: coordinator/leader workflow hardening.
-- Apply after 20261215180000 universal multi-location host migration.
begin;

create or replace function public.get_my_role_operations_v14(p_role text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_events jsonb;
  v_event_count integer;
  v_reservation_count integer;
  v_waitlist_count integer;
  v_checked_in_count integer;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_role not in ('venue','coordinator','organizer','admin') then
    raise exception 'INVALID_ROLE';
  end if;
  if p_role = 'admin' then
    if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  elsif not exists (
    select 1 from public.user_roles ur
    where ur.user_id = v_user and ur.role = p_role and ur.status = 'active'
  ) then
    raise exception 'ACTIVE_ROLE_REQUIRED';
  end if;

  with owned_events as (
    select e.*
    from public.patogh_events e
    where
      public.is_admin()
      or (p_role = 'venue' and (
        e.host_id = v_user
        or exists (select 1 from public.venues v where v.id = e.venue_id and v.owner_id = v_user)
      ))
      or (p_role = 'organizer' and (
        e.host_id = v_user
        or exists (select 1 from public.organizers o where o.id = e.organizer_id and o.owner_id = v_user)
      ))
      or (p_role = 'coordinator' and (
        exists (select 1 from public.coordinators c where c.id = e.coordinator_id and c.user_id = v_user)
        or exists (select 1 from public.event_staff s where s.event_id = e.id and s.user_id = v_user
          and s.staff_role in ('manager','coordinator','checkin_only'))
      ))
  ), event_rows as (
    select
      e.id, e.title, e.date_label, e.time_label, e.area, e.capacity,
      e.lifecycle_status, e.approval_status, e.published,
      case when p_role='coordinator' then coalesce((
        select jsonb_agg(distinct st.staff_role)
        from public.event_staff st where st.event_id=e.id and st.user_id=v_user
      ), '[]'::jsonb) else '[]'::jsonb end as my_staff_roles,
      (p_role='coordinator' and exists(
        select 1 from public.coordinators c where c.id=e.coordinator_id and c.user_id=v_user
      )) as direct_coordinator,
      coalesce(r.reservation_count,0) as reservation_count,
      coalesce(r.waitlist_count,0) as waitlist_count,
      coalesce(r.checked_in_count,0) as checked_in_count,
      coalesce(r.attendees,'[]'::jsonb) as attendees
    from owned_events e
    left join lateral (
      select
        count(*) filter (where x.status in ('reserved','confirmed'))::integer as reservation_count,
        count(*) filter (where x.status = 'waitlist')::integer as waitlist_count,
        count(*) filter (where ci.checked_in)::integer as checked_in_count,
        jsonb_agg(jsonb_build_object(
          'reservation_id', x.id,
          'attendee_name', coalesce(p.name,'شرکت‌کننده'),
          'status', x.status,
          'payment_status', x.payment_status,
          'checked_in', coalesce(ci.checked_in,false)
        ) order by x.created_at) as attendees
      from public.reservations x
      left join public.profiles p on p.id = x.user_id
      left join public.event_checkins_v14 ci on ci.reservation_id = x.id
      where x.event_id = e.id and x.status in ('reserved','confirmed','waitlist')
    ) r on true
  )
  select
    coalesce(jsonb_agg(to_jsonb(event_rows) order by date_label desc), '[]'::jsonb),
    count(*)::integer,
    coalesce(sum(reservation_count),0)::integer,
    coalesce(sum(waitlist_count),0)::integer,
    coalesce(sum(checked_in_count),0)::integer
  into v_events,v_event_count,v_reservation_count,v_waitlist_count,v_checked_in_count
  from event_rows;

  return jsonb_build_object(
    'role',p_role,
    'events',v_events,
    'metrics',jsonb_build_object(
      'event_count',v_event_count,
      'reservation_count',v_reservation_count,
      'waitlist_count',v_waitlist_count,
      'checked_in_count',v_checked_in_count
    ),
    'generated_at',now()
  );
end;
$$;


create or replace function public.record_event_checkin_v14(
  p_event_id text,p_reservation_id uuid,p_checked_in boolean default true,p_note text default ''
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public as $$
declare
  v_user uuid:=auth.uid(); v_reservation public.reservations%rowtype;
  v_event public.patogh_events%rowtype; v_allowed boolean:=false; v_previous boolean;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_reservation from public.reservations
    where id=p_reservation_id and event_id=p_event_id for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND'; end if;
  if v_reservation.status not in ('reserved','confirmed') then raise exception 'RESERVATION_NOT_CHECKIN_ELIGIBLE'; end if;
  if coalesce(p_checked_in,true) and v_reservation.payment_status not in ('not_required','paid') then
    raise exception 'RESERVATION_PAYMENT_NOT_SETTLED';
  end if;
  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_event.lifecycle_status not in ('booking_open','full','in_progress') then raise exception 'EVENT_CHECKIN_CLOSED'; end if;
  select public.is_admin()
    or (exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='venue' and ur.status='active')
      and (v_event.host_id=v_user or exists(select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_user)))
    or (exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='organizer' and ur.status='active')
      and (v_event.host_id=v_user or exists(select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_user)))
    or (exists(select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='coordinator' and ur.status='active')
      and (exists(select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=v_user)
        or exists(select 1 from public.event_staff st where st.event_id=p_event_id and st.user_id=v_user
          and st.staff_role in ('manager','coordinator','checkin_only'))))
  into v_allowed;
  if not coalesce(v_allowed,false) then raise exception 'EVENT_ACCESS_DENIED'; end if;
  select checked_in into v_previous from public.event_checkins_v14 where reservation_id=p_reservation_id for update;
  insert into public.event_checkins_v14(reservation_id,event_id,checked_in,checked_by,checked_at,note)
  values(p_reservation_id,p_event_id,coalesce(p_checked_in,true),v_user,now(),left(coalesce(p_note,''),500))
  on conflict(reservation_id) do update set checked_in=excluded.checked_in,checked_by=excluded.checked_by,
    checked_at=excluded.checked_at,note=excluded.note;
  insert into public.event_operations_audit_v14(actor_id,event_id,action,payload)
  values(v_user,p_event_id,'checkin_updated',jsonb_build_object('reservation_id',p_reservation_id,
    'checked_in',coalesce(p_checked_in,true),'previous_checked_in',v_previous));
  if v_previous is distinct from coalesce(p_checked_in,true) then
    insert into public.notifications(user_id,title,body,data)
    values(v_reservation.user_id,case when coalesce(p_checked_in,true) then 'حضور شما ثبت شد' else 'وضعیت حضور شما اصلاح شد' end,
      'وضعیت حضور شما برای رویداد «'||v_event.title||'» به‌روزرسانی شد.',
      jsonb_build_object('type','event_checkin','event_id',p_event_id,'checked_in',coalesce(p_checked_in,true)));
  end if;
  return jsonb_build_object('reservation_id',p_reservation_id,'checked_in',coalesce(p_checked_in,true));
end; $$;

revoke all on function public.get_my_role_operations_v14(text) from public,anon;
grant execute on function public.get_my_role_operations_v14(text) to authenticated;
revoke all on function public.record_event_checkin_v14(text,uuid,boolean,text) from public,anon;
grant execute on function public.record_event_checkin_v14(text,uuid,boolean,text) to authenticated;

drop trigger if exists trg_sync_pulse_coordinator_checkins_v14 on public.event_checkins_v14;
create trigger trg_sync_pulse_coordinator_checkins_v14 after insert or update or delete
on public.event_checkins_v14 for each statement execute function public.touch_module_sync_pulse_v14('event_operations');

drop trigger if exists trg_sync_pulse_coordinator_staff_v14 on public.event_staff;
create trigger trg_sync_pulse_coordinator_staff_v14 after insert or update or delete
on public.event_staff for each statement execute function public.touch_module_sync_pulse_v14('event_operations');

commit;
