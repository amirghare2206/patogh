-- Patogh V14 participant-role audit patch.
-- Staging only. Apply after 20261215090000_v14_cross_role_realtime_and_permissions.sql.
-- Closes direct reservation writes and adds server-backed participant engagement,
-- chat-room discovery, and event history. Does not enable any feature flag.

begin;

-- ---------------------------------------------------------------------------
-- Reservations are read-only to the client. All writes must pass through
-- reserve_event(), payment finalization, or the owner-scoped cancellation RPC.
-- The former reservations_self FOR ALL policy allowed a client to forge
-- confirmed/paid status or bypass capacity and age checks.
-- ---------------------------------------------------------------------------
alter table public.reservations enable row level security;
drop policy if exists reservations_self on public.reservations;
drop policy if exists reservations_self_select_v14 on public.reservations;
create policy reservations_self_select_v14
on public.reservations
for select to authenticated
using (auth.uid() = user_id);
revoke all on public.reservations from public, anon, authenticated;
grant select on public.reservations to authenticated;

-- Enforce public visibility for every new/renewed reservation, including
-- service-role payment-intent creation. A payment settlement already pending
-- may complete even if the event closes while the gateway callback is in flight.
create or replace function public.guard_public_reservation_event_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_event public.patogh_events%rowtype;
begin
  if new.status not in ('reserved','confirmed','waitlist') then
    return new;
  end if;
  if tg_op='UPDATE' then
    if old.payment_status='pending'
       and new.payment_status in ('paid','failed','expired') then
      return new;
    end if;
  end if;

  select * into v_event from public.patogh_events where id=new.event_id;
  if not found
     or v_event.published is not true
     or v_event.lifecycle_status not in ('booking_open','full')
     or coalesce(v_event.visibility,'public') not in ('public','sponsored')
     or coalesce(v_event.access_type,'public') not in ('public','sponsored')
     or coalesce(v_event.event_mode,'community')='private_family' then
    raise exception 'EVENT_NOT_PUBLIC_FOR_BOOKING';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_public_reservation_event_v14() from public, anon, authenticated;

drop trigger if exists trg_guard_public_reservation_event_v14 on public.reservations;
create trigger trg_guard_public_reservation_event_v14
before insert or update of event_id,status,payment_status on public.reservations
for each row execute function public.guard_public_reservation_event_v14();

create or replace function public.guard_public_event_payment_intent_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_event public.patogh_events%rowtype;
begin
  if new.purpose <> 'event_reservation' then return new; end if;
  select * into v_event from public.patogh_events where id=new.event_id;
  if not found
     or v_event.published is not true
     or v_event.lifecycle_status not in ('booking_open','full')
     or coalesce(v_event.visibility,'public') not in ('public','sponsored')
     or coalesce(v_event.access_type,'public') not in ('public','sponsored')
     or coalesce(v_event.event_mode,'community')='private_family' then
    raise exception 'EVENT_NOT_PUBLIC_FOR_PAYMENT';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_public_event_payment_intent_v14() from public, anon, authenticated;

drop trigger if exists trg_guard_public_event_payment_intent_v14 on public.payment_intents_v14;
create trigger trg_guard_public_event_payment_intent_v14
before insert on public.payment_intents_v14
for each row execute function public.guard_public_event_payment_intent_v14();

create or replace function public.cancel_my_reservation_v14(p_event_id text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_res public.reservations%rowtype;
  v_pending_provider boolean := false;
  v_event_status text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if coalesce(trim(p_event_id),'') = '' then raise exception 'EVENT_REQUIRED'; end if;

  select * into v_res
  from public.reservations
  where user_id = v_uid and event_id = p_event_id
  for update;

  if not found then
    return jsonb_build_object('status','not_found','event_id',p_event_id);
  end if;
  if v_res.status = 'cancelled' then
    return jsonb_build_object('status','cancelled','event_id',p_event_id,'idempotent',true);
  end if;

  select lifecycle_status into v_event_status
  from public.patogh_events where id=p_event_id;
  if v_event_status is null or v_event_status not in ('booking_open','full','cancelled') then
    raise exception 'EVENT_CANCELLATION_CLOSED';
  end if;

  if v_res.payment_status = 'paid'
     or exists (
       select 1 from public.payment_ledger_v14 l
       join public.payment_intents_v14 i on i.id = l.intent_id
       where i.reservation_id = v_res.id and l.entry_type = 'capture'
     ) then
    raise exception 'PAID_RESERVATION_CANCELLATION_REQUIRES_REFUND';
  end if;

  select exists (
    select 1 from public.payment_intents_v14 i
    where i.reservation_id = v_res.id
      and i.status = 'pending'
      and i.provider_reference is not null
  ) into v_pending_provider;

  if v_pending_provider then
    raise exception 'PAYMENT_RECONCILIATION_REQUIRED';
  end if;

  update public.payment_intents_v14
  set status='expired', failure_reason='USER_CANCELLED_RESERVATION', updated_at=now()
  where reservation_id=v_res.id
    and status='pending'
    and provider_reference is null;

  update public.reservations
  set status='cancelled',
      payment_status=case when payment_status='pending' then 'failed' else payment_status end
  where id=v_res.id and user_id=v_uid;

  insert into public.notifications(user_id,title,body,data)
  values (
    v_uid,
    'رزرو لغو شد',
    'رزرو شما برای رویداد «' || coalesce((select title from public.patogh_events where id=p_event_id),'پاتوق') || '» لغو شد.',
    jsonb_build_object('type','reservation_cancelled','event_id',p_event_id)
  );

  return jsonb_build_object('status','cancelled','event_id',p_event_id);
end;
$$;
revoke all on function public.cancel_my_reservation_v14(text) from public, anon;
grant execute on function public.cancel_my_reservation_v14(text) to authenticated;

-- Tighten the shared chat authorization check: a pending/failed paid booking
-- is not enough to enter the event room. Free reservations and paid bookings
-- remain eligible, including after the event leaves the public feed.
create or replace function public.can_access_chat_room_v12(
  p_room_id text,
  p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select
    p_user_id is not null
    and (
      exists (
        select 1 from public.user_roles ur
        where ur.user_id=p_user_id and ur.role='admin' and ur.status='active'
      )
      or p_room_id=('support:' || p_user_id::text)
      or exists (
        select 1 from public.reservations r
        where r.user_id=p_user_id and r.event_id=p_room_id
          and r.status in ('reserved','confirmed')
          and r.payment_status in ('not_required','paid')
      )
      or exists (
        select 1
        from public.patogh_events e
        left join public.organizers o on o.id=e.organizer_id
        left join public.coordinators c on c.id=e.coordinator_id
        left join public.venues v on v.id=e.venue_id
        where e.id=p_room_id
          and (e.host_id=p_user_id or o.owner_id=p_user_id or c.user_id=p_user_id or v.owner_id=p_user_id)
      )
      or exists (
        select 1 from public.community_members cm
        where cm.community_id::text=p_room_id and cm.user_id=p_user_id
      )
    );
$$;
revoke all on function public.can_access_chat_room_v12(text,uuid) from public, anon;
grant execute on function public.can_access_chat_room_v12(text,uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Participant chat room discovery. Chat access remains enforced again by
-- can_access_chat_room_v12() and the existing chat_messages RLS policies.
-- ---------------------------------------------------------------------------
create or replace function public.list_my_chat_rooms_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  with rooms as (
    select
      'support:' || v_uid::text as room_id,
      'support'::text as room_type,
      'پشتیبانی پاتوق'::text as title
    union
    select e.id, 'event'::text, 'گروه ' || e.title
    from public.patogh_events e
    where public.can_access_chat_room_v12(e.id, v_uid)
    union
    select c.id::text, 'community'::text, c.title
    from public.communities c
    where public.can_access_chat_room_v12(c.id::text, v_uid)
  )
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'room_id', r.room_id,
      'room_type', r.room_type,
      'title', r.title,
      'last_message', coalesce(last_msg.text,''),
      'last_message_at', last_msg.created_at
    ) order by last_msg.created_at desc nulls last, r.title
  ), '[]'::jsonb)
  into v_rows
  from rooms r
  left join lateral (
    select m.text, m.created_at
    from public.chat_messages m
    where m.room_id = r.room_id
    order by m.created_at desc
    limit 1
  ) last_msg on true;

  return v_rows;
end;
$$;
revoke all on function public.list_my_chat_rooms_v14() from public, anon;
grant execute on function public.list_my_chat_rooms_v14() to authenticated;

-- A paid reservation cannot be checked in while its payment is still pending.
-- Preserve the existing staff authorization and allow staff to undo a check-in.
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
  if p_checked_in and v_reservation.payment_status not in ('not_required','paid') then
    raise exception 'RESERVATION_PAYMENT_NOT_SETTLED';
  end if;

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
revoke all on function public.record_event_checkin_v14(text,uuid,boolean,text) from public, anon;
grant execute on function public.record_event_checkin_v14(text,uuid,boolean,text) to authenticated;

-- ---------------------------------------------------------------------------
-- Public event discussion and verified-attendance ratings.
-- Discussion is available for published public events. Ratings require both
-- a completed event and a server-recorded check-in for the current account.
-- ---------------------------------------------------------------------------
create table if not exists public.event_discussions_v14 (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  author_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1500),
  status text not null default 'visible' check (status in ('visible','hidden')),
  created_at timestamptz not null default now()
);
create index if not exists idx_event_discussions_v14_event_created
  on public.event_discussions_v14(event_id, created_at desc)
  where status='visible';
alter table public.event_discussions_v14 enable row level security;
revoke all on public.event_discussions_v14 from public, anon, authenticated;

create table if not exists public.event_ratings_v14 (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.patogh_events(id) on delete cascade,
  author_id uuid not null references auth.users(id) on delete cascade,
  score smallint not null check (score between 1 and 5),
  comment text not null default '' check (char_length(comment) <= 1200),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(event_id, author_id)
);
create index if not exists idx_event_ratings_v14_event_created
  on public.event_ratings_v14(event_id, created_at desc);
alter table public.event_ratings_v14 enable row level security;
revoke all on public.event_ratings_v14 from public, anon, authenticated;

create or replace function public.list_event_engagement_v14(p_event_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_event public.patogh_events%rowtype;
  v_comments jsonb;
  v_ratings jsonb;
  v_my_rating jsonb;
  v_can_rate boolean := false;
  v_average numeric(3,2);
  v_rating_count integer := 0;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event
  from public.patogh_events
  where id=p_event_id and published=true
    and lifecycle_status in ('published','booking_open','full','in_progress','completed','archived')
    and coalesce(visibility,'public') in ('public','sponsored')
    and coalesce(access_type,'public') in ('public','sponsored')
    and coalesce(event_mode,'community') <> 'private_family';
  if not found then raise exception 'EVENT_NOT_AVAILABLE'; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',d.id,
    'author_name',coalesce(nullif(trim(p.name),''),'کاربر پاتوق'),
    'body',d.body,
    'created_at',d.created_at,
    'is_mine',d.author_id=v_uid
  ) order by d.created_at asc),'[]'::jsonb)
  into v_comments
  from public.event_discussions_v14 d
  left join public.profiles p on p.id=d.author_id
  where d.event_id=p_event_id and d.status='visible'
    and not exists (
      select 1 from public.user_blocks b
      where (b.blocker_id=v_uid and b.blocked_id=d.author_id)
         or (b.blocker_id=d.author_id and b.blocked_id=v_uid)
    );

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,
    'author_name',coalesce(nullif(trim(p.name),''),'شرکت‌کننده'),
    'score',r.score,
    'comment',r.comment,
    'created_at',r.created_at,
    'is_mine',r.author_id=v_uid,
    'verified_attendance',true
  ) order by r.created_at desc),'[]'::jsonb),
  coalesce(avg(r.score)::numeric(3,2),0),count(*)::integer
  into v_ratings,v_average,v_rating_count
  from public.event_ratings_v14 r
  left join public.profiles p on p.id=r.author_id
  where r.event_id=p_event_id
    and not exists (
      select 1 from public.user_blocks b
      where (b.blocker_id=v_uid and b.blocked_id=r.author_id)
         or (b.blocker_id=r.author_id and b.blocked_id=v_uid)
    );

  select exists (
    select 1
    from public.reservations r
    join public.event_checkins_v14 ci on ci.reservation_id=r.id and ci.event_id=r.event_id
    where r.user_id=v_uid and r.event_id=p_event_id
      and r.status in ('reserved','confirmed')
      and r.payment_status in ('not_required','paid')
      and ci.checked_in=true
      and v_event.lifecycle_status in ('completed','archived')
  ) into v_can_rate;

  select jsonb_build_object('id',r.id,'score',r.score,'comment',r.comment,'updated_at',r.updated_at)
  into v_my_rating
  from public.event_ratings_v14 r
  where r.event_id=p_event_id and r.author_id=v_uid;

  return jsonb_build_object(
    'event_id',p_event_id,
    'comments',v_comments,
    'ratings',v_ratings,
    'average_score',v_average,
    'rating_count',v_rating_count,
    'can_rate',v_can_rate,
    'my_rating',v_my_rating
  );
end;
$$;
revoke all on function public.list_event_engagement_v14(text) from public, anon;
grant execute on function public.list_event_engagement_v14(text) to authenticated;

create or replace function public.add_event_discussion_v14(p_event_id text,p_body text)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_host uuid;
  v_body text := btrim(coalesce(p_body,''));
  v_id uuid;
  v_author text;
  v_title text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_body) not between 1 and 1500 then raise exception 'INVALID_DISCUSSION_LENGTH'; end if;

  select host_id,title into v_host,v_title
  from public.patogh_events
  where id=p_event_id and published=true
    and lifecycle_status in ('published','booking_open','full','in_progress','completed')
    and coalesce(visibility,'public') in ('public','sponsored')
    and coalesce(access_type,'public') in ('public','sponsored')
    and coalesce(event_mode,'community') <> 'private_family';
  if not found then raise exception 'EVENT_NOT_AVAILABLE'; end if;

  if v_host is not null and exists (
    select 1 from public.user_blocks b
    where (b.blocker_id=v_uid and b.blocked_id=v_host)
       or (b.blocker_id=v_host and b.blocked_id=v_uid)
  ) then raise exception 'EVENT_DISCUSSION_UNAVAILABLE'; end if;

  if exists (
    select 1 from public.event_discussions_v14 d
    where d.event_id=p_event_id and d.author_id=v_uid
      and d.created_at > now() - interval '20 seconds'
  ) then raise exception 'DISCUSSION_RATE_LIMIT'; end if;

  select coalesce(nullif(trim(name),''),'کاربر پاتوق') into v_author
  from public.profiles where id=v_uid;
  v_author := coalesce(v_author,'کاربر پاتوق');

  insert into public.event_discussions_v14(event_id,author_id,body)
  values(p_event_id,v_uid,v_body)
  returning id into v_id;

  if v_host is not null and v_host <> v_uid then
    insert into public.notifications(user_id,title,body,data)
    values(v_host,'دیدگاه تازه درباره رویداد',v_author || ' درباره رویداد «' || v_title || '» پیامی ثبت کرد.',
      jsonb_build_object('type','event_discussion','event_id',p_event_id,'discussion_id',v_id));
  end if;

  return v_id;
end;
$$;
revoke all on function public.add_event_discussion_v14(text,text) from public, anon;
grant execute on function public.add_event_discussion_v14(text,text) to authenticated;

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

  if not exists (
    select 1
    from public.reservations r
    join public.event_checkins_v14 ci on ci.reservation_id=r.id and ci.event_id=r.event_id
    where r.user_id=v_uid and r.event_id=p_event_id
      and r.status in ('reserved','confirmed')
      and r.payment_status in ('not_required','paid')
      and ci.checked_in=true
  ) then raise exception 'VERIFIED_ATTENDANCE_REQUIRED'; end if;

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
revoke all on function public.upsert_event_rating_v14(text,integer,text) from public, anon;
grant execute on function public.upsert_event_rating_v14(text,integer,text) to authenticated;


-- ---------------------------------------------------------------------------
-- Public event reads must never expose exact addresses, host-internal IDs, or
-- participant rosters. Keep only the public feed columns selectable through
-- PostgREST; authorized users obtain the exact venue note through a scoped RPC.
-- ---------------------------------------------------------------------------
drop policy if exists events_public_read on public.patogh_events;
drop policy if exists "events_public_read" on public.patogh_events;
create policy events_public_read_v14
on public.patogh_events
for select to authenticated
using (
  published = true
  and lifecycle_status in ('booking_open','full')
  and coalesce(visibility,'public') in ('public','sponsored')
  and coalesce(access_type,'public') in ('public','sponsored')
  and coalesce(event_mode,'community') <> 'private_family'
);

revoke select on public.patogh_events from public, anon, authenticated;
grant select (
  id, category_id, title, subtitle, date_label, time_label, area,
  price, capacity, reserved_count, women_only, discounted, discount_percent,
  description, tags, published, created_at, lifecycle_status,
  visibility, access_type, event_mode
) on public.patogh_events to authenticated;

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
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_event from public.patogh_events where id=p_event_id;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  select
    public.is_admin()
    or v_event.host_id = v_uid
    or exists (
      select 1 from public.user_roles ur
      join public.venues v on v.owner_id=ur.user_id
      where ur.user_id=v_uid and ur.role='venue' and ur.status='active'
        and v.id=v_event.venue_id
    )
    or exists (
      select 1 from public.user_roles ur
      join public.organizers o on o.owner_id=ur.user_id
      where ur.user_id=v_uid and ur.role='organizer' and ur.status='active'
        and o.id=v_event.organizer_id
    )
    or exists (
      select 1 from public.user_roles ur
      join public.coordinators c on c.user_id=ur.user_id
      where ur.user_id=v_uid and ur.role='coordinator' and ur.status='active'
        and c.id=v_event.coordinator_id
    )
    or exists (
      select 1 from public.reservations r
      where r.user_id=v_uid and r.event_id=p_event_id
        and r.status in ('reserved','confirmed')
        and r.payment_status in ('not_required','paid')
        and v_event.lifecycle_status in ('booking_open','full','in_progress','completed','archived')
        and (v_event.address_reveal_at is null or v_event.address_reveal_at <= now())
    )
  into v_allowed;

  if not coalesce(v_allowed,false) then raise exception 'EVENT_LOCATION_ACCESS_DENIED'; end if;
  return coalesce(nullif(btrim(v_event.exact_address),''),v_event.exact_location_note,'');
end;
$$;
revoke all on function public.get_my_event_private_location_v14(text) from public, anon;
grant execute on function public.get_my_event_private_location_v14(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Participant archive: historical reservations remain discoverable even when
-- an event is no longer in the public booking feed. Private event details are
-- not returned by this RPC.
-- ---------------------------------------------------------------------------
create or replace function public.list_my_event_history_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_reservations jsonb;
  v_favorites jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',e.id,
    'category_id',e.category_id,
    'title',e.title,
    'subtitle',e.subtitle,
    'date_label',e.date_label,
    'time_label',e.time_label,
    'area',e.area,
    'exact_location_note',case
      when r.status in ('reserved','confirmed')
       and r.payment_status in ('not_required','paid')
       and e.lifecycle_status in ('booking_open','full','in_progress','completed','archived')
       and (e.address_reveal_at is null or e.address_reveal_at <= now())
      then coalesce(nullif(btrim(e.exact_address),''),e.exact_location_note)
      else 'نشانی دقیق پس از تأیید رزرو نمایش داده می‌شود'
    end,
    'price',e.price,
    'capacity',e.capacity,
    'reserved_count',e.reserved_count,
    'women_only',e.women_only,
    'discounted',e.discounted,
    'discount_percent',e.discount_percent,
    'description',e.description,
    'tags',e.tags,
    'published',e.published,
    'lifecycle_status',e.lifecycle_status,
    'reservation_id',r.id,
    'reservation_status',r.status,
    'payment_status',r.payment_status,
    'amount',r.amount,
    'checked_in',coalesce(ci.checked_in,false),
    'my_rating_score',er.score,
    'my_rating_comment',er.comment,
    'my_rating_updated_at',er.updated_at,
    'reserved_at',r.created_at
  ) order by r.created_at desc),'[]'::jsonb)
  into v_reservations
  from public.reservations r
  join public.patogh_events e on e.id=r.event_id
  left join public.event_checkins_v14 ci on ci.reservation_id=r.id
  left join public.event_ratings_v14 er on er.event_id=r.event_id and er.author_id=v_uid
  where r.user_id=v_uid;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',e.id,
    'category_id',e.category_id,
    'title',e.title,
    'subtitle',e.subtitle,
    'date_label',e.date_label,
    'time_label',e.time_label,
    'area',e.area,
    'exact_location_note','نشانی دقیق پس از تأیید رزرو نمایش داده می‌شود',
    'price',e.price,
    'capacity',e.capacity,
    'reserved_count',e.reserved_count,
    'women_only',e.women_only,
    'discounted',e.discounted,
    'discount_percent',e.discount_percent,
    'description',e.description,
    'tags',e.tags,
    'published',e.published,
    'lifecycle_status',e.lifecycle_status
  ) order by f.created_at desc),'[]'::jsonb)
  into v_favorites
  from public.favorites f
  join public.patogh_events e on e.id=f.event_id
  where f.user_id=v_uid and e.published=true
    and coalesce(e.visibility,'public') in ('public','sponsored')
    and coalesce(e.access_type,'public') in ('public','sponsored')
    and coalesce(e.event_mode,'community') <> 'private_family';

  return jsonb_build_object('reservations',v_reservations,'favorites',v_favorites);
end;
$$;
revoke all on function public.list_my_event_history_v14() from public, anon;
grant execute on function public.list_my_event_history_v14() to authenticated;

-- Add event engagement to the existing low-information realtime pulse channel.
alter table public.module_sync_pulses_v14
  drop constraint if exists module_sync_pulses_v14_key_check;
alter table public.module_sync_pulses_v14
  add constraint module_sync_pulses_v14_key_check check (module_key in (
    'event_requests', 'event_operations', 'circles', 'memorials', 'calendar', 'memories',
    'private_events', 'clubs', 'conferences', 'enterprise', 'sponsorship',
    'surprises', 'golrizon', 'discovery', 'roles', 'event_feed', 'event_engagement'
  ));

create or replace function public.touch_module_sync_pulse_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_module_key text := coalesce(TG_ARGV[0], '');
begin
  if v_module_key not in (
    'event_requests', 'event_operations', 'circles', 'memorials', 'calendar', 'memories',
    'private_events', 'clubs', 'conferences', 'enterprise', 'sponsorship',
    'surprises', 'golrizon', 'discovery', 'roles', 'event_feed', 'event_engagement'
  ) then
    raise exception 'INVALID_SYNC_MODULE';
  end if;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values(v_module_key,1,now())
  on conflict(module_key) do update
    set revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return null;
end;
$$;
revoke all on function public.touch_module_sync_pulse_v14() from public, anon, authenticated;

insert into public.module_sync_pulses_v14(module_key)
values('event_feed'),('event_engagement') on conflict(module_key) do nothing;

-- Exact event location columns are sensitive. Do not publish the event table
-- itself to Realtime; clients receive only the event_feed pulse above.
do $$
begin
  if exists (
    select 1 from pg_publication p
    where p.pubname='supabase_realtime' and p.puballtables=false
  ) and exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='patogh_events'
  ) then
    execute 'alter publication supabase_realtime drop table public.patogh_events';
  end if;
end $$;

drop trigger if exists trg_sync_pulse_patogh_events_v14 on public.patogh_events;
create trigger trg_sync_pulse_patogh_events_v14
after insert or update or delete on public.patogh_events
for each statement execute function public.touch_module_sync_pulse_v14('event_feed');

drop trigger if exists trg_sync_pulse_event_discussions_v14 on public.event_discussions_v14;
create trigger trg_sync_pulse_event_discussions_v14
after insert or update or delete on public.event_discussions_v14
for each statement execute function public.touch_module_sync_pulse_v14('event_engagement');

drop trigger if exists trg_sync_pulse_event_ratings_v14 on public.event_ratings_v14;
create trigger trg_sync_pulse_event_ratings_v14
after insert or update or delete on public.event_ratings_v14
for each statement execute function public.touch_module_sync_pulse_v14('event_engagement');

commit;
