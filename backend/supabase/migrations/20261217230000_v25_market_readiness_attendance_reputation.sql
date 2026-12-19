-- PATOGH V25: market-readiness repair for attendee-level feedback/reputation.
-- Must be applied after V24 Five Role Integration on Staging first.
begin;

-- Extend the safe Realtime pulse contract for newly added cross-role reputation
-- and enterprise review tables. Private tables remain RPC-only.
alter table public.module_sync_pulses_v14
  drop constraint if exists module_sync_pulses_v14_key_check;
alter table public.module_sync_pulses_v14
  drop constraint if exists module_sync_pulses_v14_module_key_check;
alter table public.module_sync_pulses_v14
  add constraint module_sync_pulses_v14_key_check check (module_key in (
    'event_requests','event_operations','circles','memorials','calendar','memories',
    'private_events','clubs','conferences','enterprise','sponsorship','surprises',
    'golrizon','discovery','roles','event_feed','event_engagement','pricing','social',
    'role_reviews'
  ));

create or replace function public.touch_module_sync_pulse_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_module_key text:=coalesce(tg_argv[0],'');
begin
  if v_module_key not in (
    'event_requests','event_operations','circles','memorials','calendar','memories',
    'private_events','clubs','conferences','enterprise','sponsorship','surprises',
    'golrizon','discovery','roles','event_feed','event_engagement','pricing','social',
    'role_reviews'
  ) then raise exception 'INVALID_SYNC_MODULE'; end if;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values(v_module_key,1,now())
  on conflict(module_key) do update
    set revision=public.module_sync_pulses_v14.revision+1,
        updated_at=excluded.updated_at;
  return null;
end;
$$;
revoke all on function public.touch_module_sync_pulse_v14() from public,anon,authenticated;
insert into public.module_sync_pulses_v14(module_key)
values('role_reviews') on conflict(module_key) do nothing;

do $$
declare v_row record;
begin
  for v_row in
    select * from (values
      ('role_reviews_v16','role_reviews'),
      ('role_review_flags_v16','role_reviews'),
      ('role_review_appeals_v17','role_reviews'),
      ('role_review_moderation_history_v17','role_reviews'),
      ('organization_invoices','enterprise'),
      ('admin_enterprise_holds_v23','enterprise'),
      ('admin_enterprise_reviews_v23','enterprise')
    ) as module_tables(table_name,module_key)
  loop
    if to_regclass(format('public.%I',v_row.table_name)) is not null then
      execute format('drop trigger if exists %I on public.%I',
        'trg_sync_pulse_'||v_row.table_name,v_row.table_name);
      execute format(
        'create trigger %I after insert or update or delete on public.%I for each statement execute function public.touch_module_sync_pulse_v14(%L)',
        'trg_sync_pulse_'||v_row.table_name,v_row.table_name,v_row.module_key
      );
    end if;
  end loop;
end $$;

create or replace function public.has_verified_event_attendance_v25(
  p_event_id text,
  p_user_id uuid default null
) returns boolean
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select exists(
    select 1
    from public.reservations r
    where r.event_id=p_event_id
      and r.status in ('reserved','confirmed')
      and r.payment_status in ('paid','not_required')
      and (
        exists(
          select 1 from public.event_attendee_checkins_v24 ai
          where ai.reservation_id=r.id and ai.event_id=r.event_id
            and ai.checked_in=true
            and (p_user_id is null or ai.attendee_user_id=p_user_id)
        )
        or (
          not exists(select 1 from public.event_attendee_checkins_v24 any_ai
            where any_ai.reservation_id=r.id)
          and (
            p_user_id is null
            or (
              r.user_id=p_user_id
              and r.participant_user_id is null
              and r.dependent_id is null
              and not exists(select 1 from public.reservation_dependents_v17 rd
                where rd.reservation_id=r.id)
            )
          )
          and exists(select 1 from public.event_checkins_v14 ci
            where ci.reservation_id=r.id and ci.event_id=r.event_id
              and ci.checked_in=true)
        )
      )
  );
$$;
revoke all on function public.has_verified_event_attendance_v25(text,uuid) from public,anon,authenticated;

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

  if not public.has_verified_event_attendance_v25(p_event_id,null::uuid) then
    raise exception 'EVENT_HAS_NO_VERIFIED_ATTENDEES';
  end if;

  select public.has_verified_event_attendance_v25(p_event_id,v_uid)
    and exists(select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.role='participant' and ur.status='active')
  into v_is_attendee;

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
    select public.has_verified_event_attendance_v25(p_event_id,p_target_user_id)
      and exists(select 1 from public.user_roles ur
        where ur.user_id=p_target_user_id and ur.role='participant' and ur.status='active')
    into v_target_valid;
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
      and public.has_verified_event_attendance_v25(e.id,null::uuid)
      and (
        (public.has_verified_event_attendance_v25(e.id,v_uid)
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
    union
    select el.id,el.title,el.date_label,ai.attendee_user_id,'participant',
      coalesce(p.name,'شرکت‌کننده')
    from eligible el
    join public.reservations r on r.event_id=el.id
    join public.event_attendee_checkins_v24 ai
      on ai.reservation_id=r.id and ai.event_id=r.event_id
      and ai.checked_in=true and ai.attendee_user_id is not null
    join public.user_roles ur on ur.user_id=ai.attendee_user_id
      and ur.role='participant' and ur.status='active'
    left join public.profiles p on p.id=ai.attendee_user_id
    where ai.attendee_user_id<>v_uid
      and r.status in ('reserved','confirmed')
      and r.payment_status in ('paid','not_required')
    union
    select el.id,el.title,el.date_label,r.user_id,'participant',
      coalesce(p.name,'شرکت‌کننده')
    from eligible el
    join public.reservations r on r.event_id=el.id
    join public.event_checkins_v14 ci
      on ci.reservation_id=r.id and ci.event_id=r.event_id and ci.checked_in=true
    join public.user_roles ur on ur.user_id=r.user_id
      and ur.role='participant' and ur.status='active'
    left join public.profiles p on p.id=r.user_id
    where r.user_id<>v_uid and r.status in ('reserved','confirmed')
      and r.payment_status in ('paid','not_required')
      and r.participant_user_id is null and r.dependent_id is null
      and not exists(select 1 from public.reservation_dependents_v17 rd
        where rd.reservation_id=r.id)
      and not exists(select 1 from public.event_attendee_checkins_v24 ai
        where ai.reservation_id=r.id)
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

create or replace function public.submit_role_review_v19(
  p_event_id text,p_target_user_id uuid,p_target_role text,p_context_role text,
  p_dimensions jsonb,p_public_comment text default '',p_positive_note text default '',p_improvement_note text default ''
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype; v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_context_role not in ('participant','venue','organizer','coordinator') then raise exception 'INVALID_REVIEW_CONTEXT_ROLE'; end if;
  select * into v_event from public.patogh_events where id=p_event_id and lifecycle_status in ('completed','archived');
  if not found then raise exception 'EVENT_NOT_COMPLETED'; end if;

  if p_context_role='participant' then
    if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='participant' and ur.status='active')
      or not public.has_verified_event_attendance_v25(p_event_id,v_uid) then
      raise exception 'PARTICIPANT_REVIEW_CONTEXT_NOT_VERIFIED';
    end if;
  elsif p_context_role='organizer' then
    if not exists(select 1 from public.organizers o join public.user_roles ur
      on ur.user_id=o.owner_id and ur.role='organizer' and ur.status='active'
      where o.id=v_event.organizer_id and o.owner_id=v_uid) then raise exception 'ORGANIZER_REVIEW_CONTEXT_NOT_VERIFIED'; end if;
  elsif p_context_role='venue' then
    if not exists(select 1 from public.venues v join public.user_roles ur
      on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active'
      where v.id=v_event.venue_id and v.owner_id=v_uid) then raise exception 'VENUE_REVIEW_CONTEXT_NOT_VERIFIED'; end if;
  elsif p_context_role='coordinator' then
    if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='coordinator' and ur.status='active')
      or not (exists(select 1 from public.coordinators c where c.id=v_event.coordinator_id and c.user_id=v_uid)
        or exists(select 1 from public.event_staff s where s.event_id=p_event_id and s.user_id=v_uid
          and s.staff_role in ('manager','coordinator'))) then raise exception 'COORDINATOR_REVIEW_CONTEXT_NOT_VERIFIED'; end if;
  end if;

  v_result:=public.submit_role_review_v16(p_event_id,p_target_user_id,p_target_role,
    p_dimensions,p_public_comment,p_positive_note,p_improvement_note);
  update public.role_reviews_v16 set reviewer_context_role=p_context_role,updated_at=now()
  where event_id=p_event_id and reviewer_user_id=v_uid and target_role=p_target_role and target_user_id=p_target_user_id;
  return v_result;
end;
$$;

create or replace function public.list_event_engagement_v14(p_event_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype;
  v_comments jsonb; v_ratings jsonb; v_my_rating jsonb;
  v_can_rate boolean:=false; v_average numeric(3,2); v_rating_count integer:=0;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events where id=p_event_id and published=true
    and lifecycle_status in ('published','booking_open','full','in_progress','completed','archived')
    and coalesce(visibility,'public') in ('public','sponsored')
    and coalesce(access_type,'public') in ('public','sponsored')
    and coalesce(event_mode,'community') not in ('private_family','private');
  if not found then raise exception 'EVENT_NOT_AVAILABLE'; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',d.id,'author_name',coalesce(nullif(trim(p.name),''),'کاربر پاتوق'),
    'body',d.body,'created_at',d.created_at,'is_mine',d.author_id=v_uid,
    'can_delete',d.author_id=v_uid or v_event.host_id=v_uid
      or exists(select 1 from public.organizers o join public.user_roles ur on ur.user_id=o.owner_id and ur.role='organizer' and ur.status='active' where o.id=v_event.organizer_id and o.owner_id=v_uid)
      or exists(select 1 from public.venues v join public.user_roles ur on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active' where v.id=v_event.venue_id and v.owner_id=v_uid)
  ) order by d.created_at asc),'[]'::jsonb)
  into v_comments from public.event_discussions_v14 d
  left join public.profiles p on p.id=d.author_id
  where d.event_id=p_event_id and d.status='visible' and d.deleted_at is null and d.moderation_hidden_at is null
    and not exists(select 1 from public.user_blocks b where
      (b.blocker_id=v_uid and b.blocked_id=d.author_id)
      or (b.blocker_id=d.author_id and b.blocked_id=v_uid));

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'author_name',coalesce(nullif(trim(p.name),''),'شرکت‌کننده'),
    'score',r.score,'comment',r.comment,'created_at',r.created_at,
    'is_mine',r.author_id=v_uid,'verified_attendance',true
  ) order by r.created_at desc),'[]'::jsonb),
  coalesce(avg(r.score)::numeric(3,2),0),count(*)::integer
  into v_ratings,v_average,v_rating_count from public.event_ratings_v14 r
  left join public.profiles p on p.id=r.author_id
  where r.event_id=p_event_id and r.moderation_hidden_at is null
    and not exists(select 1 from public.user_blocks b where
    (b.blocker_id=v_uid and b.blocked_id=r.author_id)
    or (b.blocker_id=r.author_id and b.blocked_id=v_uid));

  select public.has_verified_event_attendance_v25(p_event_id,v_uid)
    and v_event.lifecycle_status in ('completed','archived')
  into v_can_rate;

  select jsonb_build_object('id',r.id,'score',r.score,'comment',r.comment,'updated_at',r.updated_at)
  into v_my_rating from public.event_ratings_v14 r where r.event_id=p_event_id and r.author_id=v_uid;

  return jsonb_build_object('event_id',p_event_id,'comments',v_comments,'ratings',v_ratings,
    'average_score',v_average,'rating_count',v_rating_count,'can_rate',v_can_rate,'my_rating',v_my_rating);
end;
$$;

create or replace function public.upsert_event_rating_v14(p_event_id text,p_score integer,p_comment text default '')
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_host uuid;
  v_title text;
  v_id uuid;
  v_comment text := btrim(coalesce(p_comment,''));
  v_previous boolean := false;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_score is null or p_score not between 1 and 5 then raise exception 'INVALID_RATING_SCORE'; end if;
  if char_length(v_comment) > 1200 then raise exception 'INVALID_RATING_COMMENT'; end if;

  select host_id,title into v_host,v_title
  from public.patogh_events
  where id=p_event_id and published=true and lifecycle_status in ('completed','archived')
    and coalesce(visibility,'public') in ('public','sponsored')
    and coalesce(access_type,'public') in ('public','sponsored')
    and coalesce(event_mode,'community') <> 'private_family';
  if not found then raise exception 'EVENT_NOT_COMPLETED'; end if;

  if not public.has_verified_event_attendance_v25(p_event_id,v_uid) then
    raise exception 'VERIFIED_ATTENDANCE_REQUIRED';
  end if;

  if v_host is not null and exists (
    select 1 from public.user_blocks b
    where (b.blocker_id=v_uid and b.blocked_id=v_host)
       or (b.blocker_id=v_host and b.blocked_id=v_uid)
  ) then raise exception 'EVENT_RATING_UNAVAILABLE'; end if;

  select exists(select 1 from public.event_ratings_v14 where event_id=p_event_id and author_id=v_uid)
  into v_previous;

  insert into public.event_ratings_v14(event_id,author_id,score,comment)
  values(p_event_id,v_uid,p_score,v_comment)
  on conflict(event_id,author_id) do update set
    score=excluded.score,comment=excluded.comment,updated_at=now()
  returning id into v_id;

  if not v_previous and v_host is not null and v_host <> v_uid then
    insert into public.notifications(user_id,title,body,data)
    values(v_host,'بازخورد تازه رویداد','برای رویداد «' || v_title || '» بازخورد تازه ثبت شد.',
      jsonb_build_object('type','event_rating','event_id',p_event_id,'rating_id',v_id));
  end if;

  return jsonb_build_object('id',v_id,'event_id',p_event_id,'score',p_score,'comment',v_comment);
end;
$$;

create or replace function public.upsert_verified_venue_feedback_v14(
  p_event_id text,p_score integer,p_comment text default ''
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_venue uuid;
  v_id uuid;
  v_title text;
  v_comment text:=btrim(coalesce(p_comment,''));
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_score is null or p_score not between 1 and 5 or char_length(v_comment)>1200 then
    raise exception 'INVALID_VENUE_FEEDBACK';
  end if;
  select venue_id,title into v_venue,v_title from public.patogh_events
    where id=p_event_id and lifecycle_status in ('completed','archived')
      and published=true and venue_id is not null;
  if not found then raise exception 'EVENT_NOT_COMPLETED_OR_VENUE_MISSING'; end if;
  if not public.has_verified_event_attendance_v25(p_event_id,v_uid) then
    raise exception 'VERIFIED_ATTENDANCE_REQUIRED';
  end if;

  insert into public.feedback_reviews(
    event_id,reviewer_user_id,target_type,target_ref,overall_score,
    public_comment,verified_attendance
  ) values(p_event_id,v_uid,'venue',v_venue::text,p_score,v_comment,true)
  on conflict(event_id,reviewer_user_id,target_type,target_ref)
  do update set overall_score=excluded.overall_score,
    public_comment=excluded.public_comment,verified_attendance=true
  returning id into v_id;
  return jsonb_build_object('id',v_id,'venue_id',v_venue,'event_id',p_event_id,
    'score',p_score,'comment',v_comment,'verified_attendance',true);
end $$;

create or replace function public.submit_event_feedback_bundle_v25(
  p_event_id text,
  p_event_score integer,
  p_venue_score integer,
  p_comment text default ''
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_event_result jsonb;
  v_venue_result jsonb;
  v_venue_id uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_event_score is null or p_event_score not between 1 and 5
     or (p_venue_score is not null and p_venue_score not between 1 and 5) then
    raise exception 'INVALID_RATING_SCORE';
  end if;
  if char_length(btrim(coalesce(p_comment,'')))>1200 then
    raise exception 'INVALID_RATING_COMMENT';
  end if;
  if not public.has_verified_event_attendance_v25(p_event_id,auth.uid()) then
    raise exception 'VERIFIED_ATTENDANCE_REQUIRED';
  end if;
  select venue_id into v_venue_id
  from public.patogh_events
  where id=p_event_id and published=true and lifecycle_status in ('completed','archived');
  if not found then raise exception 'EVENT_NOT_COMPLETED'; end if;

  v_event_result:=public.upsert_event_rating_v14(p_event_id,p_event_score,p_comment);
  if p_venue_score is not null then
    if v_venue_id is null then raise exception 'EVENT_VENUE_NOT_AVAILABLE'; end if;
    v_venue_result:=public.upsert_verified_venue_feedback_v14(p_event_id,p_venue_score,p_comment);
  end if;
  return jsonb_build_object(
    'event_rating',v_event_result,
    'venue_feedback',v_venue_result,
    'committed',true
  );
end;
$$;
revoke all on function public.submit_event_feedback_bundle_v25(text,integer,integer,text) from public,anon;
grant execute on function public.submit_event_feedback_bundle_v25(text,integer,integer,text) to authenticated;

commit;
