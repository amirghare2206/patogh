-- PATOQ V14/R9: cross-service consistency hardening for four operational roles.
-- Apply after 20261215220000_v14_venue_booking_edge_case_hardening.sql on Staging.
begin;

-- 1) If an event is cancelled/rejected, an accepted external venue booking must
--    be released and the pre-booking location restored. In particular, an
--    organizer must not resubmit a rejected event while retaining a venue that
--    has already been released to its owner.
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
      select id,venue_owner_id,organizer_user_id,event_id,venue_id,venue_space_id,
             status,previous_exact_address,previous_area,previous_duration_minutes
      from public.venue_booking_requests_v15
      where event_id=new.id and status in ('pending','accepted')
      for update
    loop
      update public.venue_booking_requests_v15
      set status='cancelled',
          host_response_note=case
            when new.lifecycle_status='rejected' then 'رویداد توسط سامانه رد شد؛ رزرو مکان آزاد شد'
            else 'رویداد لغو شد؛ رزرو مکان آزاد شد'
          end,
          responded_at=now(),
          updated_at=now()
      where id=r.id;

      if r.status='accepted' then
        update public.patogh_events
        set venue_id=null,
            venue_space_id=null,
            exact_address=r.previous_exact_address,
            area=r.previous_area,
            duration_minutes=r.previous_duration_minutes
        where id=r.event_id and venue_id=r.venue_id;
      end if;

      insert into public.event_operations_audit_v14(
        actor_id,event_id,action,from_status,to_status,payload
      ) values (
        v_actor,r.event_id,'venue_booking_cancelled_with_event',r.status,'cancelled',
        jsonb_build_object(
          'request_id',r.id,'venue_id',r.venue_id,'venue_space_id',r.venue_space_id,
          'event_lifecycle_status',new.lifecycle_status,
          'venue_detached',r.status='accepted'
        )
      );

      insert into public.notifications(user_id,title,body,data)
      values(
        r.venue_owner_id,
        'رزرو مکان به دلیل تغییر وضعیت رویداد آزاد شد',
        case when new.lifecycle_status='rejected'
          then 'رویدادی که مکان شما را رزرو کرده بود رد شد؛ بازه زمانی مکان آزاد شده است.'
          else 'رویدادی که مکان شما را رزرو کرده بود لغو شد؛ بازه زمانی مکان آزاد شده است.'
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
          then 'رویداد رد شد؛ اتصال مکان قبلی برداشته شده و برای استفاده دوباره باید درخواست تازه‌ای ثبت کنی.'
          else 'رویداد لغو شد و رزرو مکان آن نیز آزاد شد.'
        end,
        jsonb_build_object(
          'type','venue_booking_cancelled','request_id',r.id,
          'event_id',r.event_id,'status','cancelled',
          'venue_detached',r.status='accepted'
        )
      );
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.cancel_pending_venue_requests_on_event_cancel_v15() from public,anon,authenticated;


-- 2) Conference tickets use conference_registrations exclusively. A normal
--    event reservation or event-reservation payment intent must never consume
--    capacity on a conference event.
create or replace function public.guard_public_reservation_event_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_event public.patogh_events%rowtype;
begin
  if new.status not in ('reserved','confirmed','waitlist') then return new; end if;

  select * into v_event from public.patogh_events where id=new.event_id;
  if found and coalesce(v_event.event_mode,'community')='conference' then
    raise exception 'CONFERENCE_USE_TICKET_REGISTRATION_ONLY';
  end if;
  if tg_op='UPDATE' and old.payment_status='pending'
     and new.payment_status in ('paid','failed','expired') then
    return new;
  end if;

  if not found
     or v_event.published is not true
     or v_event.lifecycle_status not in ('booking_open','full')
     or coalesce(v_event.visibility,'public') not in ('public','sponsored')
     or coalesce(v_event.access_type,'public') not in ('public','sponsored')
     or coalesce(v_event.event_mode,'community') in ('private_family','conference') then
    if found and coalesce(v_event.event_mode,'community')='conference' then
      raise exception 'CONFERENCE_USE_TICKET_REGISTRATION_ONLY';
    end if;
    raise exception 'EVENT_NOT_PUBLIC_FOR_BOOKING';
  end if;
  return new;
end $$;
revoke all on function public.guard_public_reservation_event_v14() from public,anon,authenticated;

create or replace function public.guard_public_event_payment_intent_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_event public.patogh_events%rowtype;
begin
  if new.purpose<>'event_reservation' then return new; end if;
  select * into v_event from public.patogh_events where id=new.event_id;
  if not found
     or v_event.published is not true
     or v_event.lifecycle_status not in ('booking_open','full')
     or coalesce(v_event.visibility,'public') not in ('public','sponsored')
     or coalesce(v_event.access_type,'public') not in ('public','sponsored')
     or coalesce(v_event.event_mode,'community') in ('private_family','conference') then
    if found and coalesce(v_event.event_mode,'community')='conference' then
      raise exception 'CONFERENCE_USE_TICKET_REGISTRATION_ONLY';
    end if;
    raise exception 'EVENT_NOT_PUBLIC_FOR_PAYMENT';
  end if;
  return new;
end $$;
revoke all on function public.guard_public_event_payment_intent_v14() from public,anon,authenticated;


-- 3) One operational feed for community reservations and conference tickets.
--    Coordinators, including checkin_only staff, now see the same attendee list
--    and counts that venue/organizer dashboards use.
create or replace function public.get_my_role_operations_v14(p_role text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_user uuid:=auth.uid();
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
  if p_role='admin' then
    if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  elsif not exists(
    select 1 from public.user_roles ur
    where ur.user_id=v_user and ur.role=p_role and ur.status='active'
  ) then
    raise exception 'ACTIVE_ROLE_REQUIRED';
  end if;

  with owned_events as (
    select e.*
    from public.patogh_events e
    where
      public.is_admin()
      or (p_role='venue' and (
        e.host_id=v_user
        or exists(select 1 from public.venues v where v.id=e.venue_id and v.owner_id=v_user)
      ))
      or (p_role='organizer' and (
        e.host_id=v_user
        or exists(select 1 from public.organizers o where o.id=e.organizer_id and o.owner_id=v_user)
      ))
      or (p_role='coordinator' and (
        exists(select 1 from public.coordinators c where c.id=e.coordinator_id and c.user_id=v_user)
        or exists(select 1 from public.event_staff s where s.event_id=e.id and s.user_id=v_user
          and s.staff_role in ('manager','coordinator','checkin_only'))
      ))
  ), event_rows as (
    select
      e.id,e.title,e.date_label,e.time_label,e.area,e.capacity,
      e.lifecycle_status,e.approval_status,e.published,e.event_mode,
      case when p_role='coordinator' then coalesce((
        select jsonb_agg(distinct st.staff_role)
        from public.event_staff st where st.event_id=e.id and st.user_id=v_user
      ),'[]'::jsonb) else '[]'::jsonb end as my_staff_roles,
      (p_role='coordinator' and exists(
        select 1 from public.coordinators c where c.id=e.coordinator_id and c.user_id=v_user
      )) as direct_coordinator,
      coalesce(a.reservation_count,0) as reservation_count,
      coalesce(a.waitlist_count,0) as waitlist_count,
      coalesce(a.checked_in_count,0) as checked_in_count,
      coalesce(a.attendees,'[]'::jsonb) as attendees
    from owned_events e
    left join lateral (
      select
        count(*) filter (
          where (x.registration_type='reservation' and x.status in ('reserved','confirmed'))
             or (x.registration_type='conference' and x.status='active')
        )::integer as reservation_count,
        count(*) filter (where x.status in ('waitlist','waitlisted'))::integer as waitlist_count,
        count(*) filter (where x.checked_in)::integer as checked_in_count,
        coalesce(jsonb_agg(jsonb_build_object(
          'registration_type',x.registration_type,
          'reservation_id',x.reservation_id,
          'registration_id',x.registration_id,
          'registration_code',x.registration_code,
          'attendee_name',x.attendee_name,
          'status',x.status,
          'payment_status',x.payment_status,
          'checked_in',x.checked_in,
          'checked_in_at',x.checked_in_at,
          'ticket_title',x.ticket_title
        ) order by x.created_at),'[]'::jsonb) as attendees
      from (
        select
          'reservation'::text as registration_type,
          r.id as reservation_id,
          null::uuid as registration_id,
          null::text as registration_code,
          coalesce(p.name,'شرکت‌کننده') as attendee_name,
          r.status,
          r.payment_status,
          coalesce(ci.checked_in,false) as checked_in,
          ci.checked_at as checked_in_at,
          null::text as ticket_title,
          r.created_at
        from public.reservations r
        left join public.profiles p on p.id=r.user_id
        left join public.event_checkins_v14 ci on ci.reservation_id=r.id
        where r.event_id=e.id and r.status in ('reserved','confirmed','waitlist')

        union all

        select
          'conference'::text as registration_type,
          null::uuid as reservation_id,
          cr.id as registration_id,
          cr.registration_code,
          coalesce(p.name,'شرکت‌کننده') as attendee_name,
          cr.registration_status as status,
          case when coalesce(t.price,0)=0 then 'not_required' else 'pending' end as payment_status,
          (cr.checked_in_at is not null) as checked_in,
          cr.checked_in_at,
          t.title as ticket_title,
          cr.created_at
        from public.conference_registrations cr
        left join public.profiles p on p.id=cr.user_id
        left join public.conference_ticket_tiers t on t.id=cr.ticket_tier_id
        where cr.event_id=e.id and cr.registration_status in ('active','waitlisted')
      ) x
    ) a on true
  )
  select
    coalesce(jsonb_agg(to_jsonb(event_rows) order by date_label desc),'[]'::jsonb),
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
end $$;
revoke all on function public.get_my_role_operations_v14(text) from public,anon;
grant execute on function public.get_my_role_operations_v14(text) to authenticated;


-- 4) Conference check-in follows the same operational authorization boundary as
--    normal check-in. Finance/support staff cannot check in attendees; only an
--    active owner role, admin, or active coordinator/manager/checkin_only staff.
create or replace function public.checkin_conference_registration_v14(p_registration_code text)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_reg public.conference_registrations%rowtype;
  v_event public.patogh_events%rowtype;
  v_allowed boolean:=false;
  v_now timestamptz:=now();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_reg
  from public.conference_registrations
  where upper(registration_code)=upper(trim(p_registration_code))
    and registration_status='active'
  for update;
  if not found then raise exception 'CONFERENCE_REGISTRATION_NOT_FOUND'; end if;

  select * into v_event from public.patogh_events where id=v_reg.event_id for update;
  if not found or v_event.event_mode<>'conference' then
    raise exception 'CONFERENCE_EVENT_NOT_FOUND';
  end if;
  if v_event.lifecycle_status not in ('booking_open','full','in_progress') then
    raise exception 'EVENT_CHECKIN_CLOSED';
  end if;

  select
    public.is_admin()
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='venue' and ur.status='active')
      and (v_event.host_id=v_uid or exists(
        select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_uid
      ))
    )
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='organizer' and ur.status='active')
      and (v_event.host_id=v_uid or exists(
        select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_uid
      ))
    )
    or (
      exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='coordinator' and ur.status='active')
      and (
        exists(select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=v_uid)
        or exists(select 1 from public.event_staff s where s.event_id=v_event.id and s.user_id=v_uid
          and s.staff_role in ('manager','coordinator','checkin_only'))
      )
    )
  into v_allowed;
  if not coalesce(v_allowed,false) then raise exception 'CONFERENCE_CHECKIN_FORBIDDEN'; end if;

  if v_reg.checked_in_at is not null then
    return jsonb_build_object(
      'status','already_checked_in','event_id',v_event.id,
      'registration_id',v_reg.id,'registration_code',v_reg.registration_code,
      'checked_in_at',v_reg.checked_in_at
    );
  end if;

  update public.conference_registrations
  set checked_in_at=v_now,updated_at=v_now
  where id=v_reg.id;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_uid,v_event.id,'conference_checkin_updated',null,'checked_in',
    jsonb_build_object('registration_id',v_reg.id,'registration_code',v_reg.registration_code,
      'attendee_user_id',v_reg.user_id));

  if v_reg.user_id is not null then
    insert into public.notifications(user_id,title,body,data)
    values(v_reg.user_id,'ورود شما به همایش ثبت شد',
      'حضور شما برای همایش «'||v_event.title||'» ثبت شد.',
      jsonb_build_object('type','conference_checkin','event_id',v_event.id,
        'registration_id',v_reg.id,'checked_in',true));
  end if;

  return jsonb_build_object(
    'status','checked_in','event_id',v_event.id,
    'registration_id',v_reg.id,'registration_code',v_reg.registration_code,
    'checked_in_at',v_now
  );
end $$;
revoke all on function public.checkin_conference_registration_v14(text) from public,anon;
grant execute on function public.checkin_conference_registration_v14(text) to authenticated;


-- 5) Persist profile social links and enforce their advertised visibility scopes.
--    Direct table reads are owner-only; other authenticated users use the
--    filtered view, which also honors either-direction blocks.
revoke all on table public.social_links from public,anon;
grant select,insert,update,delete on table public.social_links to authenticated;

drop policy if exists "social_links_owner_all" on public.social_links;
drop policy if exists "social_links_public_read" on public.social_links;
create policy social_links_owner_all_v14 on public.social_links
for all to authenticated
using (auth.uid()=user_id)
with check (auth.uid()=user_id);

create or replace view public.visible_social_links_v14
with (security_barrier=true)
as
select
  sl.id,sl.user_id,sl.platform,sl.handle_or_url,sl.visibility,sl.is_verified,sl.created_at
from public.social_links sl
where auth.uid() is not null
  and (
    sl.user_id=auth.uid()
    or (
      sl.visibility='public'
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=auth.uid() and b.blocked_id=sl.user_id)
           or (b.blocker_id=sl.user_id and b.blocked_id=auth.uid()))
    )
    or (
      sl.visibility='shared_event'
      and exists(
        select 1
        from public.reservations mine
        join public.reservations theirs on theirs.event_id=mine.event_id
        where mine.user_id=auth.uid() and theirs.user_id=sl.user_id
          and mine.status in ('reserved','confirmed')
          and theirs.status in ('reserved','confirmed')
          and mine.payment_status in ('not_required','paid')
          and theirs.payment_status in ('not_required','paid')
      )
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=auth.uid() and b.blocked_id=sl.user_id)
           or (b.blocker_id=sl.user_id and b.blocked_id=auth.uid()))
    )
    or (
      sl.visibility='circle'
      and (
        exists(
          select 1 from public.circles c
          join public.circle_members cm on cm.circle_id=c.id
          where c.owner_id=sl.user_id and cm.member_user_id=auth.uid() and cm.status='accepted'
        )
        or exists(
          select 1 from public.circles c
          join public.circle_members cm on cm.circle_id=c.id
          where c.owner_id=auth.uid() and cm.member_user_id=sl.user_id and cm.status='accepted'
        )
        or exists(
          select 1
          from public.circle_members mine
          join public.circle_members theirs on theirs.circle_id=mine.circle_id
          where mine.member_user_id=auth.uid() and mine.status='accepted'
            and theirs.member_user_id=sl.user_id and theirs.status='accepted'
        )
      )
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=auth.uid() and b.blocked_id=sl.user_id)
           or (b.blocker_id=sl.user_id and b.blocked_id=auth.uid()))
    )
    or (
      sl.visibility='mutual'
      and exists(select 1 from public.user_connections c
        where c.status='mutual'
          and ((c.user_a=auth.uid() and c.user_b=sl.user_id)
            or (c.user_b=auth.uid() and c.user_a=sl.user_id)))
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=auth.uid() and b.blocked_id=sl.user_id)
           or (b.blocker_id=sl.user_id and b.blocked_id=auth.uid()))
    )
  );
revoke all on public.visible_social_links_v14 from public,anon;
grant select on public.visible_social_links_v14 to authenticated;

do $$
begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime')
     and not exists(select 1 from pg_publication_tables
       where pubname='supabase_realtime' and schemaname='public' and tablename='social_links') then
    execute 'alter publication supabase_realtime add table public.social_links';
  end if;
end $$;



-- 6) Conference registrations participate in the same event-capacity counter.
--    This keeps event lifecycle and dashboard counts consistent when tickets
--    are registered/cancelled, while ordinary reservations remain blocked.
create or replace function public.sync_event_reservation_capacity_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_event_id text;
  v_count integer;
  v_capacity integer;
  v_event_mode text;
begin
  if tg_op='DELETE' then v_event_id:=old.event_id; else v_event_id:=new.event_id; end if;

  select capacity,event_mode into v_capacity,v_event_mode
  from public.patogh_events where id=v_event_id for update;

  select count(*)::integer into v_count
  from public.reservations r
  where r.event_id=v_event_id and r.status in ('reserved','confirmed');

  if v_event_mode='conference' then
    v_count:=v_count+(
      select count(*)::integer from public.conference_registrations cr
      where cr.event_id=v_event_id and cr.registration_status='active'
    );
  end if;

  update public.patogh_events
  set reserved_count=v_count,
      lifecycle_status=case
        when coalesce(v_capacity,0)>0 and v_count>=v_capacity
          and lifecycle_status='booking_open' then 'full'
        when coalesce(v_capacity,0)>0 and v_count<v_capacity
          and lifecycle_status='full' then 'booking_open'
        else lifecycle_status
      end
  where id=v_event_id;

  if tg_op='DELETE' then return old; else return new; end if;
end $$;
revoke all on function public.sync_event_reservation_capacity_v14() from public,anon,authenticated;

with conference_counts as (
  select e.id,
    (select count(*)::integer from public.reservations r
      where r.event_id=e.id and r.status in ('reserved','confirmed'))
    +
    (select count(*)::integer from public.conference_registrations cr
      where cr.event_id=e.id and cr.registration_status='active') as active_count
  from public.patogh_events e where e.event_mode='conference'
)
update public.patogh_events e
set reserved_count=c.active_count,
    lifecycle_status=case
      when coalesce(e.capacity,0)>0 and c.active_count>=e.capacity
        and e.lifecycle_status='booking_open' then 'full'
      when coalesce(e.capacity,0)>0 and c.active_count<e.capacity
        and e.lifecycle_status='full' then 'booking_open'
      else e.lifecycle_status
    end
from conference_counts c where c.id=e.id;

drop trigger if exists trg_sync_conference_registration_capacity_v14 on public.conference_registrations;
create trigger trg_sync_conference_registration_capacity_v14
after insert or update of registration_status,event_id or delete on public.conference_registrations
for each row execute function public.sync_event_reservation_capacity_v14();


-- 7) The conference registration RPC must reject registrations after the event
--    has left its booking window. Keep the established implementation behind a
--    guarded wrapper so its existing ticket/capacity/idempotency logic remains.
alter function public.register_conference_v14(text,uuid)
  rename to register_conference_v14_legacy_r9;
revoke all on function public.register_conference_v14_legacy_r9(text,uuid) from public,anon,authenticated;
create or replace function public.register_conference_v14(
  p_event_id text,
  p_ticket_tier_id uuid default null
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_event public.patogh_events%rowtype;
  v_active_count integer;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found or v_event.event_mode<>'conference' or v_event.published is not true then
    raise exception 'CONFERENCE_NOT_AVAILABLE';
  end if;
  if v_event.lifecycle_status not in ('booking_open','full') then
    raise exception 'CONFERENCE_REGISTRATION_CLOSED';
  end if;
  select
    (select count(*)::integer from public.conference_registrations cr
      where cr.event_id=p_event_id and cr.registration_status='active')
    +
    (select count(*)::integer from public.reservations r
      where r.event_id=p_event_id and r.status in ('reserved','confirmed'))
  into v_active_count;
  if coalesce(v_event.capacity,0)>0 and v_active_count>=v_event.capacity then
    raise exception 'CONFERENCE_CAPACITY_FULL';
  end if;
  return public.register_conference_v14_legacy_r9(p_event_id,p_ticket_tier_id);
end $$;
revoke all on function public.register_conference_v14(text,uuid) from public,anon;
grant execute on function public.register_conference_v14(text,uuid) to authenticated;


-- 8) Match the conference list's can_checkin hint to the actual server-side
--    permission matrix. Finance/support staff do not receive a check-in action.
alter function public.list_conferences_v14()
  rename to list_conferences_v14_legacy_r9;
revoke all on function public.list_conferences_v14_legacy_r9() from public,anon,authenticated;
create or replace function public.list_conferences_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_set(
    jsonb_set(
      jsonb_set(
        jsonb_set(
          item.row_data,
          '{can_checkin}',
          to_jsonb(
            e.lifecycle_status in ('booking_open','full','in_progress')
            and (
              public.is_admin()
              or (
                exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='venue' and ur.status='active')
                and (e.host_id=v_uid or exists(select 1 from public.venues v where v.id=e.venue_id and v.owner_id=v_uid))
              )
              or (
                exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='organizer' and ur.status='active')
                and (e.host_id=v_uid or exists(select 1 from public.organizers o where o.id=e.organizer_id and o.owner_id=v_uid))
              )
              or (
                exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='coordinator' and ur.status='active')
                and (
                  exists(select 1 from public.coordinators c where c.id=e.coordinator_id and c.user_id=v_uid)
                  or exists(select 1 from public.event_staff st where st.event_id=e.id and st.user_id=v_uid
                    and st.staff_role in ('manager','coordinator','checkin_only'))
                )
              )
            )
          ),true
        ),
        '{can_manage}',
        to_jsonb(
          public.is_admin()
          or (e.host_id=v_uid and exists(
            select 1 from public.user_roles ur where ur.user_id=v_uid
              and ur.role in ('venue','organizer') and ur.status='active'
          ))
        ),true
      ),
      '{registration_open}',
      to_jsonb(
        coalesce((item.row_data->>'registration_open')::boolean,false)
        and e.lifecycle_status in ('booking_open','full')
      ),true
    ),
    '{registered}',
    to_jsonb(coalesce(e.reserved_count,0)),true
  )
  from public.list_conferences_v14_legacy_r9() as item(row_data)
  join public.patogh_events e on e.id=item.row_data->>'event_id';
end $$;
revoke all on function public.list_conferences_v14() from public,anon;
grant execute on function public.list_conferences_v14() to authenticated;


-- 9) Discovery must not send conference events to a generic reservation flow.
--    The conference center is the sole registration surface for those events.
alter function public.discover_experiences_v14(text,text,bigint,integer)
  rename to discover_experiences_v14_unfiltered_r9;
revoke all on function public.discover_experiences_v14_unfiltered_r9(text,text,bigint,integer)
  from public,anon,authenticated;
create or replace function public.discover_experiences_v14(
  p_query text default null,
  p_city text default null,
  p_max_price bigint default null,
  p_limit integer default 20
) returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  v_rows:=public.discover_experiences_v14_unfiltered_r9(p_query,p_city,p_max_price,p_limit);
  select coalesce(jsonb_agg(x.item order by x.ordinality),'[]'::jsonb)
  into v_rows
  from jsonb_array_elements(coalesce(v_rows,'[]'::jsonb)) with ordinality as x(item,ordinality)
  where x.item->>'kind'<>'event'
     or not exists(
       select 1 from public.patogh_events e
       where e.id=x.item->>'event_id' and e.event_mode='conference'
     );
  return v_rows;
end $$;
revoke all on function public.discover_experiences_v14(text,text,bigint,integer) from public,anon;
grant execute on function public.discover_experiences_v14(text,text,bigint,integer) to authenticated;

create or replace function public.record_discovery_interaction_v14(
  p_entity_type text,p_entity_id text,p_action text
) returns boolean
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_feature_flags_v14 where feature_key='batch4' and enabled=true) then
    raise exception 'BATCH4_DISABLED';
  end if;
  if p_entity_type is null or p_entity_type not in ('event','venue')
     or p_action is null or p_action not in ('view','hide') then
    raise exception 'INVALID_DISCOVERY_INTERACTION';
  end if;
  if coalesce(length(trim(p_entity_id)),0)<1 or length(p_entity_id)>100 then
    raise exception 'INVALID_DISCOVERY_ENTITY';
  end if;
  if p_entity_type='event' then
    if not exists(select 1 from public.patogh_events e where e.id=p_entity_id
      and e.event_mode<>'conference' and e.published=true and e.approval_status='approved'
      and e.lifecycle_status in ('published','booking_open')
      and coalesce(e.access_type,'public')='public' and coalesce(e.visibility,'public')='public') then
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
end $$;
revoke all on function public.record_discovery_interaction_v14(text,text,text) from public,anon;
grant execute on function public.record_discovery_interaction_v14(text,text,text) to authenticated;




-- 10) Enforce active owner roles on every conference-management table write,
--     not only on the current UI/RPC paths. This also protects future RPCs.
create or replace function public.guard_conference_management_active_role_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_event_id text;
begin
  if tg_op='DELETE' then v_event_id:=old.event_id; else v_event_id:=new.event_id; end if;
  if tg_op='UPDATE' and new.event_id is distinct from old.event_id then
    raise exception 'CONFERENCE_EVENT_REASSIGNMENT_NOT_ALLOWED';
  end if;
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if public.is_admin() then
    if tg_op='DELETE' then return old; else return new; end if;
  end if;
  if not exists(
    select 1 from public.patogh_events e
    join public.user_roles ur on ur.user_id=e.host_id
      and ur.role in ('venue','organizer') and ur.status='active'
    where e.id=v_event_id and e.event_mode='conference' and e.host_id=v_uid
  ) then
    raise exception 'ACTIVE_CONFERENCE_OWNER_REQUIRED';
  end if;
  if tg_op='DELETE' then return old; else return new; end if;
end $$;
revoke all on function public.guard_conference_management_active_role_v14() from public,anon,authenticated;

drop trigger if exists trg_guard_conference_details_owner_v14 on public.conference_details;
create trigger trg_guard_conference_details_owner_v14
before insert or update or delete on public.conference_details
for each row execute function public.guard_conference_management_active_role_v14();

drop trigger if exists trg_guard_conference_tiers_owner_v14 on public.conference_ticket_tiers;
create trigger trg_guard_conference_tiers_owner_v14
before insert or update or delete on public.conference_ticket_tiers
for each row execute function public.guard_conference_management_active_role_v14();

drop trigger if exists trg_guard_conference_speakers_owner_v14 on public.conference_speakers;
create trigger trg_guard_conference_speakers_owner_v14
before insert or update or delete on public.conference_speakers
for each row execute function public.guard_conference_management_active_role_v14();

drop trigger if exists trg_guard_conference_sessions_owner_v14 on public.conference_sessions;
create trigger trg_guard_conference_sessions_owner_v14
before insert or update or delete on public.conference_sessions
for each row execute function public.guard_conference_management_active_role_v14();




-- 11) Free conference registrations can be cancelled by their owner before the
--     event starts. The existing capacity trigger releases the seat and keeps
--     lifecycle/operations metrics synchronized. Paid ticket cancellation is
--     deliberately blocked until a refund flow exists.
create or replace function public.list_my_conference_registrations_v14()
returns setof jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select jsonb_build_object(
    'registration_id',r.id,'event_id',r.event_id,'title',e.title,
    'date_label',e.date_label,'city',e.area,'registration_code',r.registration_code,
    'status',r.registration_status,'checked_in_at',r.checked_in_at,
    'ticket_title',t.title,'ticket_price',coalesce(t.price,0),
    'event_lifecycle_status',e.lifecycle_status
  )
  from public.conference_registrations r
  join public.patogh_events e on e.id=r.event_id
  left join public.conference_ticket_tiers t on t.id=r.ticket_tier_id
  where r.user_id=v_uid and r.registration_status='active'
  order by r.created_at desc;
end $$;
revoke all on function public.list_my_conference_registrations_v14() from public,anon;
grant execute on function public.list_my_conference_registrations_v14() to authenticated;

create or replace function public.cancel_my_conference_registration_v14(p_registration_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_reg public.conference_registrations%rowtype;
  v_event public.patogh_events%rowtype;
  v_ticket_price bigint;
  v_now timestamptz:=now();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_reg from public.conference_registrations
  where id=p_registration_id and user_id=v_uid
    and registration_status in ('active','waitlisted')
  for update;
  if not found then raise exception 'CONFERENCE_REGISTRATION_NOT_FOUND'; end if;

  select * into v_event from public.patogh_events where id=v_reg.event_id for update;
  if not found or v_event.event_mode<>'conference' then
    raise exception 'CONFERENCE_EVENT_NOT_FOUND';
  end if;
  if v_event.lifecycle_status not in ('booking_open','full') then
    raise exception 'CONFERENCE_CANCELLATION_CLOSED';
  end if;
  if v_reg.checked_in_at is not null then
    raise exception 'CONFERENCE_ALREADY_CHECKED_IN';
  end if;

  select coalesce(t.price,0) into v_ticket_price
  from public.conference_ticket_tiers t where t.id=v_reg.ticket_tier_id;
  v_ticket_price:=coalesce(v_ticket_price,0);
  if v_ticket_price>0 then
    raise exception 'CONFERENCE_PAID_TICKET_CANCELLATION_NOT_ENABLED';
  end if;

  update public.conference_registrations
  set registration_status='cancelled',updated_at=v_now
  where id=v_reg.id;

  insert into public.event_operations_audit_v14(actor_id,event_id,action,from_status,to_status,payload)
  values(v_uid,v_event.id,'conference_registration_cancelled',v_reg.registration_status,'cancelled',
    jsonb_build_object('registration_id',v_reg.id,'registration_code',v_reg.registration_code));

  insert into public.notifications(user_id,title,body,data)
  values(v_uid,'ثبت‌نام همایش لغو شد',
    'ثبت‌نام رایگان شما برای همایش «'||v_event.title||'» لغو شد و ظرفیت آزاد شد.',
    jsonb_build_object('type','conference_registration_cancelled','event_id',v_event.id,
      'registration_id',v_reg.id,'status','cancelled'));

  if v_event.host_id is not null and v_event.host_id<>v_uid then
    insert into public.notifications(user_id,title,body,data)
    values(v_event.host_id,'یک ثبت‌نام همایش لغو شد',
      'یکی از شرکت‌کنندگان ثبت‌نام خود را لغو کرد؛ ظرفیت همایش به‌روزرسانی شد.',
      jsonb_build_object('type','conference_registration_cancelled','event_id',v_event.id,
        'registration_id',v_reg.id,'status','cancelled'));
  end if;

  return jsonb_build_object('status','cancelled','event_id',v_event.id,
    'registration_id',v_reg.id,'released_capacity',true);
end $$;
revoke all on function public.cancel_my_conference_registration_v14(uuid) from public,anon;
grant execute on function public.cancel_my_conference_registration_v14(uuid) to authenticated;




-- 12) If a conference event is cancelled/rejected, active and waitlisted
--     registrations are cancelled too; attendees receive a direct notice and
--     the event operation audit remains traceable.
create or replace function public.cancel_conference_registrations_on_event_cancel_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  r record;
  v_actor uuid:=coalesce(auth.uid(),new.host_id);
begin
  if new.event_mode='conference'
     and new.lifecycle_status in ('cancelled','rejected')
     and old.lifecycle_status is distinct from new.lifecycle_status then
    if exists(
      select 1 from public.conference_registrations cr
      join public.conference_ticket_tiers t on t.id=cr.ticket_tier_id
      where cr.event_id=new.id and cr.registration_status in ('active','waitlisted')
        and t.price>0
    ) then
      raise exception 'EVENT_HAS_PAID_CONFERENCE_REGISTRATIONS_REFUND_REQUIRED';
    end if;
    for r in
      select id,user_id,registration_code,registration_status
      from public.conference_registrations
      where event_id=new.id and registration_status in ('active','waitlisted')
      for update
    loop
      update public.conference_registrations
      set registration_status='cancelled',updated_at=now()
      where id=r.id;

      if v_actor is not null then
        insert into public.event_operations_audit_v14(
          actor_id,event_id,action,from_status,to_status,payload
        ) values(
          v_actor,new.id,'conference_registration_cancelled_with_event',
          r.registration_status,'cancelled',
          jsonb_build_object('registration_id',r.id,'registration_code',r.registration_code,
            'event_lifecycle_status',new.lifecycle_status)
        );
      end if;

      if r.user_id is not null then
        insert into public.notifications(user_id,title,body,data)
        values(
          r.user_id,
          'همایش لغو شد؛ ثبت‌نام شما نیز لغو شد',
          'همایش «'||new.title||'» لغو شده است. ثبت‌نام شما نیز لغو شد.',
          jsonb_build_object('type','conference_cancelled','event_id',new.id,
            'registration_id',r.id,'status','cancelled')
        );
      end if;
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.cancel_conference_registrations_on_event_cancel_v14() from public,anon,authenticated;

drop trigger if exists trg_cancel_conference_registrations_on_event_cancel_v14 on public.patogh_events;
create trigger trg_cancel_conference_registrations_on_event_cancel_v14
after update of lifecycle_status on public.patogh_events
for each row execute function public.cancel_conference_registrations_on_event_cancel_v14();




-- 13) A cancelled/rejected ordinary event must not leave free reservations
--     active. Paid or payment-pending reservations fail closed until a refund/
--     payment-reconciliation flow exists; no paid reservation is silently lost.
create or replace function public.cancel_free_reservations_on_event_cancel_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  r record;
  v_actor uuid:=coalesce(auth.uid(),new.host_id);
begin
  if new.lifecycle_status in ('cancelled','rejected')
     and old.lifecycle_status is distinct from new.lifecycle_status then
    if exists(
      select 1 from public.reservations r
      where r.event_id=new.id and r.status in ('reserved','confirmed','waitlist')
        and (
          r.payment_status in ('paid','pending')
          or (r.payment_status='unpaid' and r.amount>0)
        )
    ) then
      raise exception 'EVENT_HAS_PAID_OR_PENDING_RESERVATIONS_REFUND_REQUIRED';
    end if;

    for r in
      select id,user_id,status,payment_status
      from public.reservations
      where event_id=new.id and status in ('reserved','confirmed','waitlist')
        and (payment_status in ('not_required','failed','refunded')
          or (payment_status='unpaid' and amount=0))
      for update
    loop
      update public.reservations set status='cancelled' where id=r.id;

      if v_actor is not null then
        insert into public.event_operations_audit_v14(
          actor_id,event_id,action,from_status,to_status,payload
        ) values(
          v_actor,new.id,'event_reservation_cancelled_with_event',r.status,'cancelled',
          jsonb_build_object('reservation_id',r.id,'payment_status',r.payment_status,
            'event_lifecycle_status',new.lifecycle_status)
        );
      end if;

      insert into public.notifications(user_id,title,body,data)
      values(
        r.user_id,
        'رزرو شما به دلیل لغو رویداد لغو شد',
        'رویداد «'||new.title||'» لغو شده است؛ رزرو شما نیز لغو و ظرفیت آزاد شد.',
        jsonb_build_object('type','event_reservation_cancelled','event_id',new.id,
          'reservation_id',r.id,'status','cancelled')
      );
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.cancel_free_reservations_on_event_cancel_v14() from public,anon,authenticated;

drop trigger if exists trg_cancel_free_reservations_on_event_cancel_v14 on public.patogh_events;
create trigger trg_cancel_free_reservations_on_event_cancel_v14
after update of lifecycle_status on public.patogh_events
for each row execute function public.cancel_free_reservations_on_event_cancel_v14();


commit;
