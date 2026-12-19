-- PATOQ V14: four-role cross-role integration hardening.
-- Apply after 20261215190000_v14_coordinator_leader_workflow_hardening.sql.
-- Staging only until multi-account acceptance tests are completed.
begin;

-- The participant feed already selects these opaque relationship identifiers
-- to load the public venue/space card through a field-limited RPC. They are
-- not physical addresses or contact data. Keep all exact location columns
-- outside direct PostgREST access.
grant select (venue_id, venue_space_id)
  on public.patogh_events to authenticated;

-- Public venue information must follow the exact same visibility rules as
-- the public event feed and must never return the venue's private address,
-- phone, coordinates or owner identity.
create or replace function public.get_public_event_venue_info_v15(p_event_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_result jsonb;
begin
  select jsonb_build_object(
    'venue_id', v.id,
    'venue_name', v.name,
    'venue_type_title', coalesce(nullif(v.custom_type_label,''), t.title, 'فضای میزبان'),
    'province', v.province,
    'city', v.city,
    'venue_capacity', v.capacity,
    'amenities', to_jsonb(v.amenities),
    'space_id', s.id,
    'space_name', s.name,
    'space_capacity', s.capacity_max,
    'space_amenities', to_jsonb(s.amenities)
  )
  into v_result
  from public.patogh_events e
  join public.venues v on v.id = e.venue_id
  left join public.venue_types t on t.id = coalesce(v.venue_type_id, 'other')
  left join public.venue_spaces s on s.id = e.venue_space_id and s.venue_id = v.id
  where e.id = p_event_id
    and e.published = true
    and e.lifecycle_status in ('published','booking_open','full')
    and coalesce(e.visibility,'public') in ('public','sponsored')
    and coalesce(e.access_type,'public') in ('public','sponsored')
    and coalesce(e.event_mode,'community') <> 'private_family'
    and v.approved = true
    and v.is_active = true;
  return v_result;
end;
$$;
revoke all on function public.get_public_event_venue_info_v15(text)
  from public;
grant execute on function public.get_public_event_venue_info_v15(text)
  to anon, authenticated;

-- The public menu follows the same event visibility contract as the public
-- venue card. Private/invitation-only events cannot be enumerated through
-- their event IDs to discover the host's menu.
create or replace function public.list_public_event_venue_menu_v14(p_event_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_venue uuid;
  v_caps jsonb;
  v_result jsonb;
begin
  select e.venue_id,
         coalesce(t.capabilities,'{}'::jsonb) || coalesce(v.capabilities,'{}'::jsonb)
    into v_venue, v_caps
  from public.patogh_events e
  join public.venues v on v.id = e.venue_id
  left join public.venue_types t on t.id = coalesce(v.venue_type_id,'other')
  where e.id = p_event_id
    and e.published = true
    and e.lifecycle_status in ('published','booking_open','full')
    and coalesce(e.visibility,'public') in ('public','sponsored')
    and coalesce(e.access_type,'public') in ('public','sponsored')
    and coalesce(e.event_mode,'community') <> 'private_family'
    and v.approved = true
    and v.is_active = true;

  if v_venue is null or coalesce((v_caps->>'food_menu')::boolean,false) = false then
    return '[]'::jsonb;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', m.id,
    'title', m.title,
    'description', coalesce(m.description,''),
    'price', m.price,
    'stock_limit', m.stock_limit,
    'preparation_minutes', m.preparation_minutes
  ) order by m.created_at desc), '[]'::jsonb)
  into v_result
  from public.venue_menu_items m
  where m.venue_id = v_venue
    and m.active = true
    and (m.stock_limit is null or m.stock_limit > 0);

  return v_result;
end;
$$;
revoke all on function public.list_public_event_venue_menu_v14(text)
  from public;
grant execute on function public.list_public_event_venue_menu_v14(text)
  to anon, authenticated;

-- The host dashboard offers approved -> published. The server transition
-- must authorize the same action for the owning venue, not only organizers.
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
  if p_role='admin' and not v_admin then raise exception 'ADMIN_REQUIRED'; end if;
  if p_role<>'admin' and not exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_user and ur.role=p_role and ur.status='active'
  ) then raise exception 'ACTIVE_ROLE_REQUIRED'; end if;

  select * into v_event from public.patogh_events where id=p_event_id for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  if v_admin then
    v_allowed := true;
  elsif p_role='venue' then
    v_allowed := v_event.host_id=v_user or exists(
      select 1 from public.venues v where v.id=v_event.venue_id and v.owner_id=v_user
    );
  elsif p_role='organizer' then
    v_allowed := v_event.host_id=v_user or exists(
      select 1 from public.organizers o where o.id=v_event.organizer_id and o.owner_id=v_user
    );
  elsif p_role='coordinator' then
    v_allowed := exists(
      select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=v_user
    ) or exists(
      select 1 from public.event_staff s where s.event_id=v_event.id and s.user_id=v_user
        and s.staff_role in ('manager','coordinator')
    );
  end if;
  if not v_allowed then raise exception 'EVENT_ACCESS_DENIED'; end if;

  if v_event.lifecycle_status='draft' and p_next_status='submitted'
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='submitted' and p_next_status='approved' and v_admin then
    v_allowed := true;
  elsif v_event.lifecycle_status='approved' and p_next_status='published'
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='published' and p_next_status='booking_open'
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status in ('booking_open','full') and p_next_status='in_progress'
     and p_role in ('venue','coordinator','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='in_progress' and p_next_status='completed'
     and p_role in ('coordinator','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='completed' and p_next_status='archived'
     and p_role in ('organizer','admin') then
    v_allowed := true;
  elsif p_next_status='cancelled'
     and v_event.lifecycle_status not in ('completed','archived','cancelled')
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  elsif v_event.lifecycle_status='full' and p_next_status='booking_open'
     and p_role in ('venue','organizer','admin') then
    v_allowed := true;
  else
    v_allowed := false;
  end if;
  if not v_allowed then raise exception 'INVALID_EVENT_TRANSITION'; end if;

  update public.patogh_events
  set lifecycle_status=p_next_status,
      published=case
        when p_next_status in ('published','booking_open','full','in_progress','completed','archived') then true
        when p_next_status in ('draft','submitted','cancelled') then false
        else published end,
      approval_status=case
        when p_next_status='approved' then 'approved'
        when p_next_status='submitted' then 'pending'
        when p_next_status='cancelled' then 'cancelled'
        else approval_status end
  where id=p_event_id;

  insert into public.event_operations_audit_v14(
    actor_id,event_id,action,from_status,to_status,payload
  )
  values(
    v_user,p_event_id,'lifecycle_transition',v_event.lifecycle_status,p_next_status,
    jsonb_build_object('role',p_role,'note',left(coalesce(p_note,''),1000))
  );

  insert into public.notifications(user_id,title,body,data)
  select distinct r.user_id,
    'به‌روزرسانی وضعیت رویداد',
    'وضعیت رویداد «'||v_event.title||'» به «'||p_next_status||'» تغییر کرد.',
    jsonb_build_object('type','event_lifecycle','event_id',p_event_id,'status',p_next_status)
  from public.reservations r
  where r.event_id=p_event_id
    and r.status in ('reserved','confirmed','waitlist')
    and r.user_id<>v_user;

  return jsonb_build_object(
    'event_id',p_event_id,'from',v_event.lifecycle_status,'to',p_next_status
  );
end;
$$;
revoke all on function public.transition_event_lifecycle_v14(text,text,text,text)
  from public, anon;
grant execute on function public.transition_event_lifecycle_v14(text,text,text,text)
  to authenticated;

-- Coordinators assigned by an organizer/host as manager or coordinator need
-- the exact location to perform the event. checkin_only remains excluded.
create or replace function public.get_my_event_private_location_v14(p_event_id text)
returns text
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_allowed boolean := false;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  select * into v_event
  from public.patogh_events
  where id = p_event_id;
  if not found then
    raise exception 'EVENT_NOT_FOUND';
  end if;

  select
    public.is_admin()
    or v_event.host_id = v_uid
    or exists (
      select 1
      from public.user_roles ur
      join public.venues v on v.owner_id = ur.user_id
      where ur.user_id = v_uid
        and ur.role = 'venue'
        and ur.status = 'active'
        and v.id = v_event.venue_id
    )
    or exists (
      select 1
      from public.user_roles ur
      join public.organizers o on o.owner_id = ur.user_id
      where ur.user_id = v_uid
        and ur.role = 'organizer'
        and ur.status = 'active'
        and o.id = v_event.organizer_id
    )
    or exists (
      select 1
      from public.user_roles ur
      join public.coordinators c on c.user_id = ur.user_id
      where ur.user_id = v_uid
        and ur.role = 'coordinator'
        and ur.status = 'active'
        and c.id = v_event.coordinator_id
    )
    or exists (
      select 1
      from public.user_roles ur
      join public.event_staff s on s.user_id = ur.user_id
      where ur.user_id = v_uid
        and ur.role = 'coordinator'
        and ur.status = 'active'
        and s.event_id = p_event_id
        and s.staff_role in ('manager','coordinator')
    )
    or exists (
      select 1
      from public.reservations r
      where r.user_id = v_uid
        and r.event_id = p_event_id
        and r.status in ('reserved','confirmed')
        and r.payment_status in ('not_required','paid')
        and v_event.lifecycle_status in ('booking_open','full','in_progress','completed','archived')
        and (v_event.address_reveal_at is null or v_event.address_reveal_at <= now())
    )
  into v_allowed;

  if not coalesce(v_allowed, false) then
    raise exception 'EVENT_LOCATION_ACCESS_DENIED';
  end if;

  return coalesce(
    nullif(btrim(v_event.exact_address),''),
    v_event.exact_location_note,
    ''
  );
end;
$$;
revoke all on function public.get_my_event_private_location_v14(text)
  from public, anon;
grant execute on function public.get_my_event_private_location_v14(text)
  to authenticated;

commit;
