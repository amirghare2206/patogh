-- PATOQ V14/R8: protect pending venue bookings from schedule drift and
-- release accepted venue bookings when their event is cancelled/rejected.
begin;

create or replace function public.guard_pending_venue_request_schedule_v15()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if (
    new.date_label is distinct from old.date_label
    or new.time_label is distinct from old.time_label
    or new.duration_minutes is distinct from old.duration_minutes
    or new.capacity is distinct from old.capacity
  ) and exists(
    select 1 from public.venue_booking_requests_v15 r
    where r.event_id=old.id and r.status='pending'
  ) then
    raise exception 'VENUE_BOOKING_PENDING_SCHEDULE_LOCKED';
  end if;
  return new;
end $$;

revoke all on function public.guard_pending_venue_request_schedule_v15() from public,anon,authenticated;
drop trigger if exists trg_guard_pending_venue_request_schedule_v15 on public.patogh_events;
create trigger trg_guard_pending_venue_request_schedule_v15
before update of date_label,time_label,duration_minutes,capacity
on public.patogh_events
for each row execute function public.guard_pending_venue_request_schedule_v15();


create or replace function public.guard_booked_venue_capacity_v15()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if new.capacity>0 and exists(
    select 1 from public.patogh_events e
    where e.venue_id=new.id
      and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
      and e.capacity>new.capacity
  ) then
    raise exception 'VENUE_CAPACITY_BELOW_ACTIVE_EVENT';
  end if;

  if new.capacity>0 and exists(
    select 1 from public.venue_booking_requests_v15 r
    where r.venue_id=new.id and r.status='pending'
      and r.attendee_capacity>new.capacity
  ) then
    raise exception 'VENUE_CAPACITY_BELOW_PENDING_REQUEST';
  end if;

  if (new.is_active=false or new.approved=false) and exists(
    select 1 from public.patogh_events e
    where e.venue_id=new.id
      and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
  ) then
    raise exception 'VENUE_HAS_ACTIVE_EVENTS';
  end if;
  return new;
end $$;

create or replace function public.guard_booked_space_capacity_v15()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if new.capacity_max < old.capacity_max
     or new.capacity_min > old.capacity_min
     or new.is_active=false
     or new.booking_mode='none' then
    if exists(
      select 1 from public.patogh_events e
      where e.venue_space_id=old.id
        and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
        and (
          e.capacity>new.capacity_max
          or e.capacity<new.capacity_min
          or new.is_active=false
          or new.booking_mode='none'
        )
    ) then
      raise exception 'SPACE_HAS_ACTIVE_EVENTS';
    end if;

    if exists(
      select 1 from public.venue_booking_requests_v15 r
      where r.venue_space_id=old.id and r.status='pending'
        and (
          r.attendee_capacity>new.capacity_max
          or r.attendee_capacity<new.capacity_min
          or new.is_active=false
          or new.booking_mode='none'
        )
    ) then
      raise exception 'SPACE_HAS_PENDING_BOOKING_REQUESTS';
    end if;
  end if;
  return new;
end $$;


create or replace function public.guard_venue_space_identity_v15()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
begin
  if tg_op='DELETE' then
    if exists(
      select 1 from public.patogh_events e
      where e.venue_space_id=old.id
        and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
    ) or exists(
      select 1 from public.venue_booking_requests_v15 r
      where r.venue_space_id=old.id and r.status in ('pending','accepted')
    ) then
      raise exception 'SPACE_HAS_ACTIVE_BOOKINGS_OR_REQUESTS';
    end if;
    return old;
  end if;

  if tg_op='UPDATE' and new.venue_id is distinct from old.venue_id then
    if exists(
      select 1 from public.patogh_events e
      where e.venue_space_id=old.id
        and e.lifecycle_status not in ('completed','archived','cancelled','rejected')
    ) or exists(
      select 1 from public.venue_booking_requests_v15 r
      where r.venue_space_id=old.id and r.status in ('pending','accepted')
    ) then
      raise exception 'SPACE_MOVE_BLOCKED_BY_ACTIVE_BOOKINGS';
    end if;
  end if;
  return new;
end $$;

revoke all on function public.guard_venue_space_identity_v15() from public,anon,authenticated;
drop trigger if exists trg_guard_venue_space_delete_v15 on public.venue_spaces;
create trigger trg_guard_venue_space_delete_v15
before delete on public.venue_spaces
for each row execute function public.guard_venue_space_identity_v15();

drop trigger if exists trg_guard_venue_space_move_v15 on public.venue_spaces;
create trigger trg_guard_venue_space_move_v15
before update of venue_id on public.venue_spaces
for each row execute function public.guard_venue_space_identity_v15();


create or replace function public.cancel_pending_venue_requests_on_event_cancel_v15()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  r record;
  v_actor uuid;
begin
  if new.lifecycle_status in ('cancelled','rejected')
     and old.lifecycle_status is distinct from new.lifecycle_status then
    v_actor:=coalesce(auth.uid(),new.host_id);

    for r in
      select id,venue_owner_id,organizer_user_id,event_id,venue_id,venue_space_id,status
      from public.venue_booking_requests_v15
      where event_id=new.id and status in ('pending','accepted')
      for update
    loop
      update public.venue_booking_requests_v15
      set status='cancelled',
          host_response_note=case
            when new.lifecycle_status='rejected' then 'رویداد توسط ادمین رد شد'
            else 'رویداد لغو شد'
          end,
          responded_at=now(),
          updated_at=now()
      where id=r.id;

      insert into public.event_operations_audit_v14(
        actor_id,event_id,action,from_status,to_status,payload
      ) values (
        v_actor,r.event_id,'venue_booking_cancelled_with_event',r.status,'cancelled',
        jsonb_build_object(
          'request_id',r.id,'venue_id',r.venue_id,'venue_space_id',r.venue_space_id,
          'event_lifecycle_status',new.lifecycle_status
        )
      );

      insert into public.notifications(user_id,title,body,data)
      values(
        r.venue_owner_id,
        'رزرو مکان به دلیل تغییر وضعیت رویداد لغو شد',
        case when new.lifecycle_status='rejected'
          then 'رویدادی که مکان شما را رزرو کرده بود توسط سامانه رد شد.'
          else 'رویدادی که مکان شما را رزرو کرده بود لغو شد.'
        end,
        jsonb_build_object(
          'type','venue_booking_cancelled','request_id',r.id,
          'event_id',r.event_id,'status','cancelled'
        )
      );

      insert into public.notifications(user_id,title,body,data)
      values(
        r.organizer_user_id,
        'درخواست مکان همراه رویداد لغو شد',
        case when new.lifecycle_status='rejected'
          then 'رویداد رد شد و رزرو مکان آن نیز لغو شد.'
          else 'رویداد لغو شد و رزرو مکان آن نیز آزاد شد.'
        end,
        jsonb_build_object(
          'type','venue_booking_cancelled','request_id',r.id,
          'event_id',r.event_id,'status','cancelled'
        )
      );
    end loop;
  end if;
  return new;
end $$;

revoke all on function public.cancel_pending_venue_requests_on_event_cancel_v15() from public,anon,authenticated;

drop trigger if exists trg_cancel_pending_venue_requests_on_event_cancel_v15 on public.patogh_events;
create trigger trg_cancel_pending_venue_requests_on_event_cancel_v15
after update of lifecycle_status on public.patogh_events
for each row execute function public.cancel_pending_venue_requests_on_event_cancel_v15();

-- Keep all existing trigger functions non-callable directly by API roles.
revoke all on function public.guard_booked_venue_capacity_v15() from public,anon,authenticated;
revoke all on function public.guard_booked_space_capacity_v15() from public,anon,authenticated;

commit;
