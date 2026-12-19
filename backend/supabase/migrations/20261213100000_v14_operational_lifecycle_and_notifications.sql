-- Patogh V14 Phase 5/6/8: operational dashboards, event lifecycle, check-in and durable notifications.
-- Staging only. Review current schema and take a backup before applying.

begin;

alter table public.patogh_events
  add column if not exists lifecycle_status text;

update public.patogh_events
set lifecycle_status = case
  when coalesce(published, false) then 'published'
  else 'draft'
end
where lifecycle_status is null;

alter table public.patogh_events
  alter column lifecycle_status set default 'draft',
  alter column lifecycle_status set not null;

do $$ begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'patogh_events_lifecycle_status_check'
      and conrelid = 'public.patogh_events'::regclass
  ) then
    alter table public.patogh_events
      add constraint patogh_events_lifecycle_status_check
      check (lifecycle_status in (
        'draft','submitted','approved','published','booking_open','full',
        'in_progress','completed','archived','cancelled'
      ));
  end if;
end $$;

create index if not exists idx_patogh_events_lifecycle_host
  on public.patogh_events(host_id, lifecycle_status, created_at desc);
create index if not exists idx_patogh_events_lifecycle_venue
  on public.patogh_events(venue_id, lifecycle_status, created_at desc);
create index if not exists idx_patogh_events_lifecycle_coordinator
  on public.patogh_events(coordinator_id, lifecycle_status, created_at desc);
create index if not exists idx_patogh_events_lifecycle_organizer
  on public.patogh_events(organizer_id, lifecycle_status, created_at desc);

-- Keep capacity counters and the full/booking_open lifecycle synchronized
-- inside the same transaction as reservation writes.
create or replace function public.sync_event_reservation_capacity_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_event_id text;
  v_count integer;
  v_capacity integer;
begin
  if tg_op = 'DELETE' then
    v_event_id := old.event_id;
  else
    v_event_id := new.event_id;
  end if;

  select count(*)::integer into v_count
  from public.reservations r
  where r.event_id=v_event_id and r.status in ('reserved','confirmed');

  select capacity into v_capacity
  from public.patogh_events where id=v_event_id for update;

  update public.patogh_events
  set reserved_count=v_count,
      lifecycle_status=case
        when coalesce(v_capacity,0) > 0 and v_count >= v_capacity
          and lifecycle_status='booking_open' then 'full'
        when coalesce(v_capacity,0) > 0 and v_count < v_capacity
          and lifecycle_status='full' then 'booking_open'
        else lifecycle_status
      end
  where id=v_event_id;

  if tg_op = 'DELETE' then return old; else return new; end if;
end;
$$;
revoke all on function public.sync_event_reservation_capacity_v14() from public;

 drop trigger if exists trg_sync_event_reservation_capacity_v14 on public.reservations;
create trigger trg_sync_event_reservation_capacity_v14
  after insert or update of status, event_id or delete on public.reservations
  for each row execute function public.sync_event_reservation_capacity_v14();

create table if not exists public.event_checkins_v14 (
  reservation_id uuid primary key references public.reservations(id) on delete cascade,
  event_id text not null references public.patogh_events(id) on delete cascade,
  checked_in boolean not null default true,
  checked_by uuid not null references auth.users(id),
  checked_at timestamptz not null default now(),
  note text not null default ''
);
create index if not exists idx_event_checkins_v14_event
  on public.event_checkins_v14(event_id, checked_at desc);
alter table public.event_checkins_v14 enable row level security;
revoke all on public.event_checkins_v14 from anon, authenticated;

create table if not exists public.event_operations_audit_v14 (
  id bigint generated always as identity primary key,
  actor_id uuid not null references auth.users(id),
  event_id text not null references public.patogh_events(id) on delete cascade,
  action text not null,
  from_status text,
  to_status text,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists idx_event_operations_audit_v14_event
  on public.event_operations_audit_v14(event_id, created_at desc);
alter table public.event_operations_audit_v14 enable row level security;
revoke all on public.event_operations_audit_v14 from anon, authenticated;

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

revoke all on function public.get_my_role_operations_v14(text) from public;
grant execute on function public.get_my_role_operations_v14(text) to authenticated;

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

  if v_event.lifecycle_status = 'draft' and p_next_status='submitted' and p_role in ('organizer','admin') then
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

revoke all on function public.transition_event_lifecycle_v14(text,text,text,text) from public;
grant execute on function public.transition_event_lifecycle_v14(text,text,text,text) to authenticated;

create or replace function public.record_event_checkin_v14(
  p_event_id text,
  p_reservation_id uuid,
  p_checked_in boolean default true,
  p_note text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_user uuid := auth.uid();
  v_reservation public.reservations%rowtype;
  v_allowed boolean;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_reservation from public.reservations
    where id=p_reservation_id and event_id=p_event_id for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND'; end if;
  select public.is_admin()
    or exists (select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='venue' and ur.status='active')
       and exists (select 1 from public.patogh_events e where e.id=p_event_id and (
         e.host_id=v_user or exists(select 1 from public.venues v where v.id=e.venue_id and v.owner_id=v_user)))
    or exists (select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='organizer' and ur.status='active')
       and exists (select 1 from public.patogh_events e where e.id=p_event_id and (
         e.host_id=v_user or exists(select 1 from public.organizers o where o.id=e.organizer_id and o.owner_id=v_user)))
    or exists (select 1 from public.user_roles ur where ur.user_id=v_user and ur.role='coordinator' and ur.status='active')
       and (exists(select 1 from public.coordinators c join public.patogh_events e on e.coordinator_id=c.id where e.id=p_event_id and c.user_id=v_user)
         or exists(select 1 from public.event_staff s where s.event_id=p_event_id and s.user_id=v_user and s.staff_role in ('manager','coordinator','checkin_only')))
    into v_allowed;
  if not coalesce(v_allowed,false) then raise exception 'EVENT_ACCESS_DENIED'; end if;
  if v_reservation.status not in ('reserved','confirmed') then raise exception 'RESERVATION_NOT_CHECKIN_ELIGIBLE'; end if;

  insert into public.event_checkins_v14(reservation_id,event_id,checked_in,checked_by,checked_at,note)
  values(p_reservation_id,p_event_id,p_checked_in,v_user,now(),left(coalesce(p_note,''),500))
  on conflict(reservation_id) do update set
    checked_in=excluded.checked_in,checked_by=excluded.checked_by,checked_at=excluded.checked_at,note=excluded.note;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,payload)
  values(v_user,p_event_id,'checkin_updated',jsonb_build_object('reservation_id',p_reservation_id,'checked_in',p_checked_in));

  insert into public.notifications(user_id,title,body,data)
  values(v_reservation.user_id,
    case when p_checked_in then 'حضور شما ثبت شد' else 'وضعیت حضور شما اصلاح شد' end,
    'وضعیت حضور شما برای رویداد «' || (select title from public.patogh_events where id=p_event_id) || '» به‌روزرسانی شد.',
    jsonb_build_object('type','event_checkin','event_id',p_event_id,'checked_in',p_checked_in));

  return jsonb_build_object('reservation_id',p_reservation_id,'checked_in',p_checked_in);
end;
$$;

revoke all on function public.record_event_checkin_v14(text,uuid,boolean,text) from public;
grant execute on function public.record_event_checkin_v14(text,uuid,boolean,text) to authenticated;

create index if not exists idx_notifications_user_created_v14
  on public.notifications(user_id, created_at desc);

create or replace function public.mark_notification_read_v14(p_notification_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.notifications set read_at=coalesce(read_at,now())
  where id=p_notification_id and user_id=auth.uid();
end;
$$;
revoke all on function public.mark_notification_read_v14(uuid) from public;
grant execute on function public.mark_notification_read_v14(uuid) to authenticated;

create or replace function public.mark_all_notifications_read_v14()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_count integer;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.notifications set read_at=now()
  where user_id=auth.uid() and read_at is null;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke all on function public.mark_all_notifications_read_v14() from public;
grant execute on function public.mark_all_notifications_read_v14() to authenticated;

commit;
