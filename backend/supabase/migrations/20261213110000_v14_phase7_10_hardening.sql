-- Patogh V14 Phase 7/10 hardening patch.
-- Adds server-backed event requests/support, constrained invitation responses,
-- and fixes reservation-capacity reconciliation when a reservation changes event.
-- Apply to Staging only after schema/history review and backup.

begin;

-- ---------------------------------------------------------------------------
-- Reservation capacity reconciliation: update both OLD and NEW event IDs.
-- reserve_event() already serializes normal reservations by locking the event;
-- this trigger also keeps admin/cancellation/move paths consistent.
-- ---------------------------------------------------------------------------
create or replace function public.reconcile_event_reservation_capacity_v14(p_event_id text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_capacity integer;
  v_count integer;
begin
  if p_event_id is null then return; end if;

  select capacity into v_capacity
  from public.patogh_events
  where id = p_event_id
  for update;

  if not found then return; end if;

  select count(*)::integer into v_count
  from public.reservations r
  where r.event_id = p_event_id
    and r.status in ('reserved','confirmed');

  update public.patogh_events
  set reserved_count = v_count,
      lifecycle_status = case
        when coalesce(v_capacity, 0) > 0
          and v_count >= v_capacity
          and lifecycle_status = 'booking_open' then 'full'
        when coalesce(v_capacity, 0) > 0
          and v_count < v_capacity
          and lifecycle_status = 'full' then 'booking_open'
        else lifecycle_status
      end
  where id = p_event_id;
end;
$$;
revoke all on function public.reconcile_event_reservation_capacity_v14(text) from public, anon, authenticated;

create or replace function public.sync_event_reservation_capacity_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if tg_op = 'DELETE' then
    perform public.reconcile_event_reservation_capacity_v14(old.event_id);
    return old;
  elsif tg_op = 'INSERT' then
    perform public.reconcile_event_reservation_capacity_v14(new.event_id);
    return new;
  else
    if old.event_id is distinct from new.event_id then
      perform public.reconcile_event_reservation_capacity_v14(old.event_id);
    end if;
    perform public.reconcile_event_reservation_capacity_v14(new.event_id);
    return new;
  end if;
end;
$$;
revoke all on function public.sync_event_reservation_capacity_v14() from public, anon, authenticated;

drop trigger if exists trg_sync_event_reservation_capacity_v14 on public.reservations;
create trigger trg_sync_event_reservation_capacity_v14
after insert or update of status, event_id or delete on public.reservations
for each row execute function public.sync_event_reservation_capacity_v14();

-- Reconcile historical counters once, without changing unrelated lifecycle states.
do $$
declare r record;
begin
  for r in select id from public.patogh_events loop
    perform public.reconcile_event_reservation_capacity_v14(r.id);
  end loop;
end $$;

create index if not exists idx_event_requests_public_status_created_v14
  on public.event_requests(status, created_at desc);
create index if not exists idx_event_request_supporters_request_v14
  on public.event_request_supporters(request_id, created_at desc);

-- ---------------------------------------------------------------------------
-- Event requests: public discovery through a field-limited RPC only.
-- Requesters/admins can read full rows; clients cannot directly mutate status.
-- ---------------------------------------------------------------------------
drop policy if exists event_requests_self on public.event_requests;
drop policy if exists event_requests_public_read_v14 on public.event_requests;
drop policy if exists event_requests_owner_delete_pending_v14 on public.event_requests;

create policy event_requests_self_read_v14
on public.event_requests for select to authenticated
using (requester_user_id = auth.uid() or public.is_admin());

create policy event_requests_owner_delete_pending_v14
on public.event_requests for delete to authenticated
using (requester_user_id = auth.uid() and status = 'pending');

revoke all on public.event_requests from public, anon, authenticated;
grant select, delete on public.event_requests to authenticated;

-- Support rows are written through the RPC to avoid clients forging supporter IDs.
drop policy if exists event_request_support_self on public.event_request_supporters;
revoke all on public.event_request_supporters from public, anon, authenticated;

create or replace function public.create_event_request_v14(
  p_title text,
  p_city text,
  p_category text,
  p_age_range text default ''
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 5 and 120 then
    raise exception 'INVALID_REQUEST_TITLE';
  end if;
  if char_length(trim(coalesce(p_city,''))) not between 2 and 80 then
    raise exception 'INVALID_REQUEST_CITY';
  end if;
  if char_length(trim(coalesce(p_category,''))) not between 1 and 80 then
    raise exception 'INVALID_REQUEST_CATEGORY';
  end if;
  if char_length(coalesce(p_age_range,'')) > 80 then
    raise exception 'INVALID_AGE_RANGE';
  end if;

  insert into public.event_requests(
    requester_user_id, title, category_id, city, geographic_level,
    description, status
  ) values (
    v_uid, trim(p_title), trim(p_category), trim(p_city), 'city',
    case when trim(coalesce(p_age_range,'')) = '' then null
         else 'رده سنی پیشنهادی: ' || trim(p_age_range) end,
    'pending'
  ) returning id into v_id;

  insert into public.event_request_supporters(request_id,user_id)
  values(v_id,v_uid)
  on conflict do nothing;

  return v_id;
end;
$$;
revoke all on function public.create_event_request_v14(text,text,text,text) from public, anon;
grant execute on function public.create_event_request_v14(text,text,text,text) to authenticated;

create or replace function public.list_event_requests_v14(p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;

  select coalesce(jsonb_agg(x.row_data order by x.created_at desc),'[]'::jsonb)
  into v_rows
  from (
    select
      jsonb_build_object(
        'id',er.id,
        'title',er.title,
        'city',coalesce(er.city,''),
        'category',coalesce(er.category_id,'سایر'),
        'age_range',coalesce(nullif(er.description,''),''),
        'supporters',coalesce(sc.supporters,0),
        'status',er.status,
        'created_at',er.created_at
      ) as row_data,
      er.created_at
    from public.event_requests er
    left join lateral (
      select count(*)::integer as supporters
      from public.event_request_supporters s
      where s.request_id=er.id
    ) sc on true
    where er.status in ('pending','reviewing','matched')
       or er.requester_user_id=auth.uid()
       or public.is_admin()
    order by er.created_at desc
    limit greatest(1,least(coalesce(p_limit,50),100))
  ) x;

  return v_rows;
end;
$$;
revoke all on function public.list_event_requests_v14(integer) from public, anon;
grant execute on function public.list_event_requests_v14(integer) to authenticated;

create or replace function public.support_event_request_v14(p_request_id uuid)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
  v_count integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  select status into v_status
  from public.event_requests
  where id=p_request_id
  for update;

  if not found then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_status not in ('pending','reviewing','matched') then
    raise exception 'REQUEST_NOT_OPEN';
  end if;

  insert into public.event_request_supporters(request_id,user_id)
  values(p_request_id,v_uid)
  on conflict(request_id,user_id) do nothing;

  select count(*)::integer into v_count
  from public.event_request_supporters
  where request_id=p_request_id;

  return v_count;
end;
$$;
revoke all on function public.support_event_request_v14(uuid) from public, anon;
grant execute on function public.support_event_request_v14(uuid) to authenticated;

create or replace function public.review_event_request_v14(
  p_request_id uuid,
  p_status text,
  p_converted_event_id text default null,
  p_note text default ''
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_status not in ('reviewing','matched','converted','rejected') then
    raise exception 'INVALID_REQUEST_STATUS';
  end if;
  if p_status='converted' and p_converted_event_id is null then
    raise exception 'CONVERTED_EVENT_REQUIRED';
  end if;

  update public.event_requests
  set status=p_status,
      converted_event_id=case when p_status='converted' then p_converted_event_id else converted_event_id end
  where id=p_request_id;

  if not found then raise exception 'REQUEST_NOT_FOUND'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'review_event_request','event_request',p_request_id::text,
    jsonb_build_object('status',p_status,'converted_event_id',p_converted_event_id,
      'note',left(coalesce(p_note,''),1000)));
end;
$$;
revoke all on function public.review_event_request_v14(uuid,text,text,text) from public, anon;
grant execute on function public.review_event_request_v14(uuid,text,text,text) to authenticated;

-- ---------------------------------------------------------------------------
-- Invitations: prevent arbitrary field updates. Responses/revocations are
-- constrained server-side and audited. Phone-only invitations cannot be
-- accepted until associated with an authenticated account.
-- ---------------------------------------------------------------------------
-- Normalize and constrain guest counts before locking down invitation updates.
update public.event_invitations
set plus_one_limit = greatest(coalesce(plus_one_limit,0),0),
    plus_one_count = least(
      greatest(coalesce(plus_one_count,0),0),
      greatest(coalesce(plus_one_limit,0),0)
    )
where plus_one_limit < 0
   or plus_one_count < 0
   or plus_one_count > plus_one_limit;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname='event_invitations_plus_one_limit_nonnegative_v14'
      and conrelid='public.event_invitations'::regclass
  ) then
    alter table public.event_invitations
      add constraint event_invitations_plus_one_limit_nonnegative_v14
      check (plus_one_limit >= 0);
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname='event_invitations_plus_one_count_within_limit_v14'
      and conrelid='public.event_invitations'::regclass
  ) then
    alter table public.event_invitations
      add constraint event_invitations_plus_one_count_within_limit_v14
      check (plus_one_count >= 0 and plus_one_count <= plus_one_limit);
  end if;
end $$;

drop policy if exists invitation_related_update on public.event_invitations;
drop policy if exists invitation_host_insert on public.event_invitations;
revoke insert, update, delete on public.event_invitations from public, anon, authenticated;
grant select on public.event_invitations to authenticated;

create or replace function public.create_event_invitation_v14(
  p_event_id text,
  p_invitee_user_id uuid default null,
  p_invitee_phone text default null,
  p_invitee_username text default null,
  p_delivery_channel text default 'patogh',
  p_plus_one_limit integer default 0,
  p_expires_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_detail public.private_event_details%rowtype;
  v_inv public.event_invitations%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if coalesce(trim(p_event_id),'') = '' then raise exception 'EVENT_REQUIRED'; end if;
  if coalesce(p_delivery_channel,'') not in ('patogh','sms','circle','share_link') then
    raise exception 'INVALID_DELIVERY_CHANNEL';
  end if;
  if p_plus_one_limit is null or p_plus_one_limit < 0 then
    raise exception 'INVALID_PLUS_ONE_LIMIT';
  end if;
  if p_invitee_user_id is null
     and coalesce(trim(p_invitee_phone),'') = ''
     and coalesce(trim(p_invitee_username),'') = '' then
    raise exception 'INVITEE_REQUIRED';
  end if;
  if p_invitee_phone is not null and length(regexp_replace(p_invitee_phone,'[[:space:]]','','g')) > 32 then
    raise exception 'INVALID_INVITEE_PHONE';
  end if;
  if p_invitee_username is not null and length(trim(p_invitee_username)) > 80 then
    raise exception 'INVALID_INVITEE_USERNAME';
  end if;

  select * into v_detail
  from public.private_event_details
  where event_id=p_event_id and host_user_id=v_uid
  for update;
  if not found then raise exception 'PRIVATE_EVENT_ACCESS_DENIED'; end if;
  if not v_detail.allow_plus_one and p_plus_one_limit > 0 then
    raise exception 'PLUS_ONE_NOT_ALLOWED';
  end if;
  if p_plus_one_limit > v_detail.plus_one_limit then
    raise exception 'PLUS_ONE_LIMIT_EXCEEDED';
  end if;
  if p_expires_at is not null and p_expires_at <= now() then
    raise exception 'INVITATION_EXPIRY_MUST_BE_FUTURE';
  end if;

  insert into public.event_invitations(
    event_id,inviter_id,invitee_user_id,invitee_phone,invitee_username,
    delivery_channel,status,plus_one_limit,plus_one_count,expires_at
  ) values (
    p_event_id,v_uid,p_invitee_user_id,
    nullif(trim(coalesce(p_invitee_phone,'')),''),
    nullif(trim(coalesce(p_invitee_username,'')),''),
    p_delivery_channel,'invited',p_plus_one_limit,0,p_expires_at
  )
  returning * into v_inv;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'create_event_invitation','event_invitation',v_inv.id::text,
    jsonb_build_object('event_id',p_event_id,'delivery_channel',p_delivery_channel,
      'invitee_user_id',p_invitee_user_id,'plus_one_limit',p_plus_one_limit));

  if p_invitee_user_id is not null then
    insert into public.notifications(user_id,title,body,data)
    values(p_invitee_user_id,'دعوت‌نامه جدید',
      'برای یک رویداد خصوصی دعوت شده‌ای.',
      jsonb_build_object('type','event_invitation','invitation_id',v_inv.id,'event_id',p_event_id));
  end if;

  return jsonb_build_object(
    'id',v_inv.id,'event_id',v_inv.event_id,'status',v_inv.status,
    'invitation_token',v_inv.invitation_token,'expires_at',v_inv.expires_at
  );
end;
$$;
revoke all on function public.create_event_invitation_v14(text,uuid,text,text,text,integer,timestamptz) from public, anon;
grant execute on function public.create_event_invitation_v14(text,uuid,text,text,text,integer,timestamptz) to authenticated;

create or replace function public.claim_event_invitation_v14(p_invitation_token uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_inv public.event_invitations%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_inv
  from public.event_invitations
  where invitation_token=p_invitation_token
  for update;
  if not found then raise exception 'INVITATION_NOT_FOUND'; end if;
  if v_inv.status <> 'invited' then raise exception 'INVITATION_NOT_CLAIMABLE'; end if;
  if v_inv.expires_at is not null and v_inv.expires_at <= now() then
    update public.event_invitations set status='expired' where id=v_inv.id;
    return jsonb_build_object('id',v_inv.id,'status','expired');
  end if;
  if v_inv.invitee_user_id is not null and v_inv.invitee_user_id <> v_uid then
    raise exception 'INVITATION_ALREADY_CLAIMED';
  end if;
  update public.event_invitations
  set invitee_user_id=v_uid
  where id=v_inv.id;
  return jsonb_build_object('id',v_inv.id,'event_id',v_inv.event_id,'status','invited');
end;
$$;
revoke all on function public.claim_event_invitation_v14(uuid) from public, anon;
grant execute on function public.claim_event_invitation_v14(uuid) to authenticated;

create or replace function public.respond_event_invitation_v14(
  p_invitation_id uuid,
  p_response text,
  p_plus_one_count integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_inv public.event_invitations%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if coalesce(p_response,'') not in ('accepted','declined','maybe') then
    raise exception 'INVALID_INVITATION_RESPONSE';
  end if;
  if coalesce(p_plus_one_count,0) < 0 then raise exception 'INVALID_PLUS_ONE_COUNT'; end if;

  select * into v_inv
  from public.event_invitations
  where id=p_invitation_id
  for update;

  if not found then raise exception 'INVITATION_NOT_FOUND'; end if;
  if v_inv.invitee_user_id is distinct from v_uid then
    raise exception 'INVITATION_ACCESS_DENIED';
  end if;
  if v_inv.status not in ('invited','maybe') then
    raise exception 'INVITATION_NOT_RESPONDABLE';
  end if;
  if v_inv.expires_at is not null and v_inv.expires_at <= now() then
    update public.event_invitations set status='expired' where id=p_invitation_id;
    return jsonb_build_object('id',p_invitation_id,'status','expired');
  end if;
  if p_response='declined' and p_plus_one_count <> 0 then
    raise exception 'DECLINED_INVITATION_CANNOT_HAVE_PLUS_ONES';
  end if;
  if p_plus_one_count > v_inv.plus_one_limit then
    raise exception 'PLUS_ONE_LIMIT_EXCEEDED';
  end if;

  update public.event_invitations
  set status=p_response,
      plus_one_count=coalesce(p_plus_one_count,0),
      responded_at=now()
  where id=p_invitation_id;

  insert into public.notifications(user_id,title,body,data)
  values(v_inv.inviter_id,'پاسخ دعوت‌نامه دریافت شد',
    case p_response
      when 'accepted' then 'دعوت‌نامه رویداد پذیرفته شد.'
      when 'declined' then 'دعوت‌نامه رویداد رد شد.'
      else 'پاسخ شاید برای دعوت‌نامه ثبت شد.'
    end,
    jsonb_build_object('type','event_invitation_response','invitation_id',p_invitation_id,
      'event_id',v_inv.event_id,'status',p_response));

  return jsonb_build_object('id',p_invitation_id,'status',p_response,
    'plus_one_count',p_plus_one_count,'responded_at',now());
end;
$$;
revoke all on function public.respond_event_invitation_v14(uuid,text,integer) from public, anon;
grant execute on function public.respond_event_invitation_v14(uuid,text,integer) to authenticated;

create or replace function public.revoke_event_invitation_v14(p_invitation_id uuid)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_inv public.event_invitations%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_inv from public.event_invitations
  where id=p_invitation_id for update;
  if not found then return false; end if;
  if v_inv.inviter_id <> v_uid and not public.is_admin() then
    raise exception 'INVITATION_ACCESS_DENIED';
  end if;
  if v_inv.status not in ('invited','maybe') then
    raise exception 'INVITATION_NOT_REVOCABLE';
  end if;

  update public.event_invitations set status='revoked' where id=p_invitation_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'revoke_event_invitation','event_invitation',p_invitation_id::text,
    jsonb_build_object('event_id',v_inv.event_id));
  return true;
end;
$$;
revoke all on function public.revoke_event_invitation_v14(uuid) from public, anon;
grant execute on function public.revoke_event_invitation_v14(uuid) to authenticated;


-- Check-in hardening: reject closed events and avoid duplicate notifications
-- when the same attendance state is submitted repeatedly.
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
  v_event public.patogh_events%rowtype;
  v_allowed boolean := false;
  v_previous boolean;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED'; end if;

  select * into v_reservation
  from public.reservations
  where id=p_reservation_id and event_id=p_event_id
  for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND'; end if;
  if v_reservation.status not in ('reserved','confirmed') then
    raise exception 'RESERVATION_NOT_CHECKIN_ELIGIBLE';
  end if;

  select * into v_event
  from public.patogh_events
  where id=p_event_id
  for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_event.lifecycle_status in ('cancelled','completed','archived') then
    raise exception 'EVENT_CHECKIN_CLOSED';
  end if;

  select public.is_admin()
    or (
      exists (select 1 from public.user_roles ur
        where ur.user_id=v_user and ur.role='venue' and ur.status='active')
      and (v_event.host_id=v_user or exists (
        select 1 from public.venues v
        where v.id=v_event.venue_id and v.owner_id=v_user
      ))
    )
    or (
      exists (select 1 from public.user_roles ur
        where ur.user_id=v_user and ur.role='organizer' and ur.status='active')
      and (v_event.host_id=v_user or exists (
        select 1 from public.organizers o
        where o.id=v_event.organizer_id and o.owner_id=v_user
      ))
    )
    or (
      exists (select 1 from public.user_roles ur
        where ur.user_id=v_user and ur.role='coordinator' and ur.status='active')
      and (
        exists (select 1 from public.coordinators c
          where c.id=v_event.coordinator_id and c.user_id=v_user)
        or exists (select 1 from public.event_staff s
          where s.event_id=p_event_id and s.user_id=v_user
            and s.staff_role in ('manager','coordinator','checkin_only'))
      )
    )
  into v_allowed;

  if not coalesce(v_allowed,false) then raise exception 'EVENT_ACCESS_DENIED'; end if;

  select checked_in into v_previous
  from public.event_checkins_v14
  where reservation_id=p_reservation_id
  for update;

  insert into public.event_checkins_v14(
    reservation_id,event_id,checked_in,checked_by,checked_at,note
  )
  values(
    p_reservation_id,p_event_id,coalesce(p_checked_in,true),v_user,now(),
    left(coalesce(p_note,''),500)
  )
  on conflict(reservation_id) do update set
    checked_in=excluded.checked_in,
    checked_by=excluded.checked_by,
    checked_at=excluded.checked_at,
    note=excluded.note;

  insert into public.event_operations_audit_v14(
    actor_id,event_id,action,payload
  )
  values(
    v_user,p_event_id,'checkin_updated',
    jsonb_build_object(
      'reservation_id',p_reservation_id,
      'checked_in',coalesce(p_checked_in,true),
      'previous_checked_in',v_previous
    )
  );

  if v_previous is distinct from coalesce(p_checked_in,true) then
    insert into public.notifications(user_id,title,body,data)
    values(
      v_reservation.user_id,
      case when coalesce(p_checked_in,true)
        then 'حضور شما ثبت شد' else 'وضعیت حضور شما اصلاح شد' end,
      'وضعیت حضور شما برای رویداد «' || v_event.title || '» به‌روزرسانی شد.',
      jsonb_build_object(
        'type','event_checkin',
        'event_id',p_event_id,
        'checked_in',coalesce(p_checked_in,true)
      )
    );
  end if;

  return jsonb_build_object(
    'reservation_id',p_reservation_id,
    'checked_in',coalesce(p_checked_in,true)
  );
end;
$$;
revoke all on function public.record_event_checkin_v14(text,uuid,boolean,text) from public, anon;
grant execute on function public.record_event_checkin_v14(text,uuid,boolean,text) to authenticated;



-- ---------------------------------------------------------------------------
-- Global SECURITY DEFINER execute hardening.
-- PostgreSQL grants EXECUTE to PUBLIC by default. Remove that implicit access
-- from every existing public-schema SECURITY DEFINER function. Trusted backend
-- service_role retains access; only app RPCs are re-granted to authenticated.
-- The allow-listed public-profile RPC remains callable by anonymous visitors.
-- ---------------------------------------------------------------------------
do $$
declare
  v_function record;
  v_authenticated_rpc text[] := array[
    'add_timeline_comment_v14',
    'create_event_request_v14',
    'create_event_invitation_v14',
    'claim_event_invitation_v14',
    'create_game_room_v14',
    'can_access_chat_room_v12',
    'can_invite_for_sponsorship',
    'ensure_profile_v12',
    'get_game_state_v14',
    'get_my_role_operations_v14',
    'join_game_room_v14',
    'leave_game_room_v14',
    'list_active_stories_v12',
    'list_chat_messages_v12',
    'list_communities_v12',
    'list_event_requests_v14',
    'list_game_rooms_v14',
    'list_suggested_profiles_v14',
    'list_timeline_comments_v14',
    'list_timeline_feed_v14',
    'mark_all_notifications_read_v14',
    'mark_notification_read_v14',
    'record_event_checkin_v14',
    'record_timeline_share_v14',
    'reserve_event',
    'respond_event_invitation_v14',
    'review_event_request_v14',
    'resubmit_professional_role_application_v14',
    'review_professional_role_application',
    'revoke_event_invitation_v14',
    'submit_game_action_v14',
    'submit_professional_role_application_v14',
    'support_event_request_v14',
    'toggle_community_membership_v12',
    'toggle_timeline_like_v12',
    'toggle_timeline_save_v14',
    'transition_event_lifecycle_v14',
    'withdraw_professional_role_application'
  ];
begin
  for v_function in
    select p.oid::regprocedure as signature, p.proname
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.prosecdef
  loop
    execute format(
      'revoke all on function %s from public, anon',
      v_function.signature
    );
    execute format(
      'grant execute on function %s to service_role',
      v_function.signature
    );

    if v_function.proname = any(v_authenticated_rpc) then
      execute format(
        'grant execute on function %s to authenticated',
        v_function.signature
      );
    elsif v_function.proname = 'is_admin' then
      execute format(
        'grant execute on function %s to anon, authenticated',
        v_function.signature
      );
    elsif v_function.proname = 'get_public_professional_profile_v14' then
      execute format(
        'grant execute on function %s to anon, authenticated',
        v_function.signature
      );
    end if;
  end loop;
end $$;


commit;
