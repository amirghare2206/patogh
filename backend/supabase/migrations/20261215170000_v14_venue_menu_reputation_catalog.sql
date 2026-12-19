-- PATOQ V14: venue menu, reservation-linked preorders, verified venue feedback,
-- computed reputation and database-backed venue-type catalog.
-- Staging only: review schema and take a backup before applying.
begin;

alter table public.event_orders
  add column if not exists payment_status text not null default 'unpaid'
    check (payment_status in ('unpaid','pending','paid','failed','refunded')),
  add column if not exists payment_method text not null default 'cash_at_venue'
    check (payment_method in ('cash_at_venue','online')),
  add column if not exists payment_confirmed_by uuid references auth.users(id),
  add column if not exists payment_confirmed_at timestamptz;

create index if not exists idx_venue_menu_items_venue_active_v14
  on public.venue_menu_items(venue_id,active,created_at desc);
create index if not exists idx_event_orders_event_created_v14
  on public.event_orders(event_id,created_at desc);
create index if not exists idx_feedback_reviews_venue_verified_v14
  on public.feedback_reviews(target_ref,created_at desc)
  where target_type='venue' and verified_attendance=true;

-- Keep raw menu/order tables inaccessible; all writes go through ownership-aware RPCs.
revoke all on public.venue_menu_items,public.event_orders,public.event_order_items
  from public,anon,authenticated;
grant select on public.venue_menu_items to anon,authenticated;

create or replace function public.list_my_venue_menu_v14()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_venue uuid; v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select id into v_venue from public.venues
    where owner_id=v_uid and approved=true order by created_at limit 1;
  if v_venue is null then raise exception 'APPROVED_VENUE_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,'title',m.title,'description',coalesce(m.description,''),
    'price',m.price,'category_id',m.category_id,'active',m.active,
    'stock_limit',m.stock_limit,'preparation_minutes',m.preparation_minutes
  ) order by m.created_at desc),'[]'::jsonb)
  into v_result from public.venue_menu_items m where m.venue_id=v_venue;
  return v_result;
end $$;

create or replace function public.list_public_event_venue_menu_v14(p_event_id text)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_venue uuid; v_result jsonb;
begin
  select venue_id into v_venue from public.patogh_events
  where id=p_event_id and published=true and lifecycle_status in ('published','booking_open','full');
  if v_venue is null then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,'title',m.title,'description',coalesce(m.description,''),
    'price',m.price,'stock_limit',m.stock_limit,'preparation_minutes',m.preparation_minutes
  ) order by m.created_at desc),'[]'::jsonb)
  into v_result from public.venue_menu_items m
  where m.venue_id=v_venue and m.active=true
    and (m.stock_limit is null or m.stock_limit>0);
  return v_result;
end $$;

create or replace function public.save_my_venue_menu_item_v14(
  p_item_id uuid,p_title text,p_description text,p_price bigint,
  p_active boolean default true,p_stock_limit integer default null,
  p_preparation_minutes integer default null
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_venue uuid; v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select id into v_venue from public.venues
    where owner_id=v_uid and approved=true order by created_at limit 1;
  if v_venue is null then raise exception 'APPROVED_VENUE_REQUIRED'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 2 and 120 then raise exception 'INVALID_MENU_TITLE'; end if;
  if coalesce(p_price,-1)<0 or p_price>100000000000 then raise exception 'INVALID_MENU_PRICE'; end if;
  if p_stock_limit is not null and p_stock_limit<0 then raise exception 'INVALID_MENU_STOCK'; end if;
  if p_preparation_minutes is not null and p_preparation_minutes not between 0 and 1440 then raise exception 'INVALID_PREPARATION_TIME'; end if;
  if p_item_id is null then
    insert into public.venue_menu_items(venue_id,title,description,price,active,stock_limit,preparation_minutes)
    values(v_venue,trim(p_title),left(coalesce(p_description,''),1000),p_price,coalesce(p_active,true),p_stock_limit,p_preparation_minutes)
    returning id into v_id;
  else
    update public.venue_menu_items set title=trim(p_title),
      description=left(coalesce(p_description,''),1000),price=p_price,
      active=coalesce(p_active,true),stock_limit=p_stock_limit,
      preparation_minutes=p_preparation_minutes
    where id=p_item_id and venue_id=v_venue returning id into v_id;
    if v_id is null then raise exception 'MENU_ITEM_NOT_FOUND_OR_FORBIDDEN'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.create_event_preorder_v14(
  p_event_id text,p_reservation_id uuid,p_items jsonb,p_participant_user_id uuid default null,
  p_payment_method text default 'cash_at_venue'
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_event public.patogh_events%rowtype;
  v_res public.reservations%rowtype; v_order uuid; v_total bigint:=0;
  v_item jsonb; v_menu public.venue_menu_items%rowtype; v_qty integer;
  v_unit bigint; v_existing uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_payment_method is null or p_payment_method not in ('cash_at_venue','online') then raise exception 'INVALID_PREORDER_PAYMENT_METHOD'; end if;
  -- Online is deliberately blocked until the payment gateway supports venue_order intents.
  if p_payment_method='online' then raise exception 'ONLINE_MENU_PAYMENT_NOT_CONFIGURED'; end if;
  if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 or jsonb_array_length(p_items)>30 then
    raise exception 'INVALID_PREORDER_ITEMS';
  end if;
  select * into v_event from public.patogh_events
    where id=p_event_id and published=true and venue_id is not null;
  if not found then raise exception 'EVENT_OR_VENUE_NOT_FOUND'; end if;
  select * into v_res from public.reservations
    where id=p_reservation_id and event_id=p_event_id and user_id=v_uid
      and status in ('reserved','confirmed')
      and payment_status in ('paid','not_required');
  if not found then raise exception 'VALID_PAID_RESERVATION_REQUIRED'; end if;
  if p_participant_user_id is not null and p_participant_user_id<>v_uid then
    raise exception 'PARTICIPANT_MISMATCH';
  end if;
  -- Serialize retries for the same reservation to avoid duplicate orders.
  perform pg_advisory_xact_lock(hashtext(p_reservation_id::text)::bigint);
  -- Idempotency: a buyer may have only one non-cancelled preorder per reservation.
  select id into v_existing from public.event_orders
    where reservation_id=p_reservation_id and buyer_user_id=v_uid
      and status not in ('cancelled','refunded') order by created_at desc limit 1;
  if v_existing is not null then
    select total_amount into v_total from public.event_orders where id=v_existing;
    return jsonb_build_object('order_id',v_existing,'event_id',p_event_id,
      'reservation_id',p_reservation_id,'total_amount',v_total,
      'status','existing','payment_status','unpaid','payment_method',p_payment_method);
  end if;

  insert into public.event_orders(event_id,reservation_id,buyer_user_id,participant_user_id,total_amount,status,payment_status,payment_method)
  values(p_event_id,p_reservation_id,v_uid,v_uid,0,'pending','unpaid',p_payment_method)
  returning id into v_order;

  for v_item in select value from jsonb_array_elements(p_items) loop
    if coalesce((v_item->>'quantity')::integer,0) not between 1 and 20 then
      raise exception 'INVALID_PREORDER_QUANTITY';
    end if;
    v_qty:=(v_item->>'quantity')::integer;
    select * into v_menu from public.venue_menu_items
      where id=(v_item->>'menu_item_id')::uuid and venue_id=v_event.venue_id and active=true
      for update;
    if not found then raise exception 'MENU_ITEM_UNAVAILABLE'; end if;
    if v_menu.stock_limit is not null and v_menu.stock_limit<v_qty then
      raise exception 'MENU_ITEM_STOCK_LIMIT';
    end if;
    v_unit:=v_menu.price;
    v_total:=v_total+(v_unit*v_qty);
    if v_total>1000000000000 then raise exception 'PREORDER_AMOUNT_LIMIT'; end if;
    insert into public.event_order_items(order_id,menu_item_id,quantity,unit_price,note)
    values(v_order,v_menu.id,v_qty,v_unit,left(coalesce(v_item->>'note',''),500));
    if v_menu.stock_limit is not null then
      update public.venue_menu_items set stock_limit=stock_limit-v_qty where id=v_menu.id;
    end if;
  end loop;
  update public.event_orders set total_amount=v_total where id=v_order;
  return jsonb_build_object('order_id',v_order,'event_id',p_event_id,
    'reservation_id',p_reservation_id,'total_amount',v_total,
    'status','pending','payment_status','unpaid','payment_method',p_payment_method,
    'payment_notice','ONLINE_MENU_PAYMENT_NOT_CONFIGURED');
end $$;

create or replace function public.list_my_venue_orders_v14()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.venues where owner_id=v_uid and approved=true) then
    raise exception 'APPROVED_VENUE_REQUIRED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',o.id,'event_id',o.event_id,'reservation_id',o.reservation_id,
    'buyer_user_id',o.buyer_user_id,'total_amount',o.total_amount,
    'status',o.status,'payment_status',o.payment_status,'payment_method',o.payment_method,'created_at',o.created_at,
    'items',(select coalesce(jsonb_agg(jsonb_build_object(
      'title',m.title,'quantity',i.quantity,'unit_price',i.unit_price,'note',i.note
    )),'[]'::jsonb) from public.event_order_items i
      join public.venue_menu_items m on m.id=i.menu_item_id where i.order_id=o.id)
  ) order by o.created_at desc),'[]'::jsonb)
  into v_result from public.event_orders o
  join public.patogh_events e on e.id=o.event_id
  join public.venues v on v.id=e.venue_id
  where v.owner_id=v_uid;
  return v_result;
end $$;

create or replace function public.update_my_venue_order_status_v14(
  p_order_id uuid,p_status text
) returns void language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_status not in ('preparing','ready','delivered','cancelled') then
    raise exception 'INVALID_ORDER_STATUS';
  end if;
  update public.event_orders o set status=p_status
  from public.patogh_events e join public.venues v on v.id=e.venue_id
  where o.id=p_order_id and o.event_id=e.id and v.owner_id=v_uid
    and o.payment_status='paid'
    and (
      (o.status='pending' and p_status in ('preparing','cancelled'))
      or (o.status='preparing' and p_status in ('ready','cancelled'))
      or (o.status='ready' and p_status='delivered')
    )
    and (p_status<>'cancelled' or o.payment_status<>'paid');
  if not found then raise exception 'ORDER_NOT_FOUND_OR_TRANSITION_INVALID'; end if;
  if p_status='cancelled' then
    update public.venue_menu_items m set stock_limit=m.stock_limit+i.quantity
    from public.event_order_items i
    where i.menu_item_id=m.id
      and i.order_id=p_order_id and m.stock_limit is not null;
  end if;
end $$;

create or replace function public.confirm_my_venue_order_cash_payment_v14(
  p_order_id uuid
) returns void language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.event_orders o set payment_status='paid',payment_confirmed_by=v_uid,payment_confirmed_at=now()
  from public.patogh_events e join public.venues v on v.id=e.venue_id
  where o.id=p_order_id and o.event_id=e.id and v.owner_id=v_uid
    and o.payment_method='cash_at_venue' and o.payment_status='unpaid'
    and o.status='pending';
  if not found then raise exception 'CASH_PAYMENT_CONFIRMATION_NOT_ALLOWED'; end if;
end $$;

-- Submit venue-specific review only after a completed event and verified check-in.
create or replace function public.upsert_verified_venue_feedback_v14(
  p_event_id text,p_score integer,p_comment text default ''
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_venue uuid; v_id uuid; v_title text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_score not between 1 and 5 or char_length(coalesce(p_comment,''))>1200 then
    raise exception 'INVALID_VENUE_FEEDBACK';
  end if;
  select venue_id,title into v_venue,v_title from public.patogh_events
    where id=p_event_id and lifecycle_status in ('completed','archived')
      and published=true and venue_id is not null;
  if not found then raise exception 'EVENT_NOT_COMPLETED_OR_VENUE_MISSING'; end if;
  if not exists(
    select 1 from public.reservations r
    join public.event_checkins_v14 ci on ci.reservation_id=r.id and ci.event_id=r.event_id
    where r.user_id=v_uid and r.event_id=p_event_id
      and r.status in ('reserved','confirmed')
      and r.payment_status in ('paid','not_required') and ci.checked_in=true
  ) then raise exception 'VERIFIED_ATTENDANCE_REQUIRED'; end if;

  insert into public.feedback_reviews(
    event_id,reviewer_user_id,target_type,target_ref,overall_score,
    public_comment,verified_attendance
  ) values(p_event_id,v_uid,'venue',v_venue::text,p_score,p_comment,true)
  on conflict(event_id,reviewer_user_id,target_type,target_ref)
  do update set overall_score=excluded.overall_score,
    public_comment=excluded.public_comment,verified_attendance=true
  returning id into v_id;
  return jsonb_build_object('id',v_id,'venue_id',v_venue,'event_id',p_event_id,
    'score',p_score,'verified_attendance',true);
end $$;

create or replace function public.get_venue_reputation_v14(p_venue_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_avg numeric(3,2); v_count integer; v_reviews jsonb;
begin
  select round(avg(f.overall_score),2),count(*)::integer into v_avg,v_count
  from public.feedback_reviews f
  where f.target_type='venue' and f.target_ref=p_venue_id::text
    and f.verified_attendance=true;
  select coalesce(jsonb_agg(jsonb_build_object(
    'score',f.overall_score,'comment',coalesce(f.public_comment,''),
    'event_id',f.event_id,'created_at',f.created_at
  ) order by f.created_at desc),'[]'::jsonb)
  into v_reviews from (
    select * from public.feedback_reviews
    where target_type='venue' and target_ref=p_venue_id::text
      and verified_attendance=true order by created_at desc limit 50
  ) f;
  return jsonb_build_object('venue_id',p_venue_id,'average_score',coalesce(v_avg,0),
    'verified_reviews',v_count,'confidence_score',least(100,v_count*5),
    'reviews',v_reviews);
end $$;

create or replace function public.sync_venue_catalog_type_v14()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_type_id text;
begin
  if exists(select 1 from public.user_roles
    where user_id=new.user_id and role='venue' and status='active') then
    perform public.ensure_venue_entity_v14(new.user_id);
    select id into v_type_id from public.venue_types
    where is_active=true and (id=new.business_type or title=new.business_type)
    order by case when id=new.business_type then 0 else 1 end limit 1;
    update public.venues set venue_type_id=v_type_id
    where owner_id=new.user_id;
  end if;
  return new;
end $$;
revoke all on function public.sync_venue_catalog_type_v14() from public,anon,authenticated;
drop trigger if exists trg_sync_venue_catalog_type_v14 on public.venue_profiles;
create trigger trg_sync_venue_catalog_type_v14
after insert or update of business_type on public.venue_profiles
for each row execute function public.sync_venue_catalog_type_v14();

-- Venue type catalog is already protected by venue_types_admin_write RLS policy.
-- Explicitly revoke anonymous writes and preserve authenticated admin RLS checks.
revoke insert,update,delete on public.venue_types from anon;
grant select on public.venue_types to anon,authenticated;
grant insert,update,delete on public.venue_types to authenticated;

revoke all on function public.list_my_venue_menu_v14() from public,anon;
revoke all on function public.list_public_event_venue_menu_v14(text) from public;
revoke all on function public.save_my_venue_menu_item_v14(uuid,text,text,bigint,boolean,integer,integer) from public,anon;
revoke all on function public.create_event_preorder_v14(text,uuid,jsonb,uuid,text) from public,anon;
revoke all on function public.list_my_venue_orders_v14() from public,anon;
revoke all on function public.update_my_venue_order_status_v14(uuid,text) from public,anon;
revoke all on function public.confirm_my_venue_order_cash_payment_v14(uuid) from public,anon;
revoke all on function public.upsert_verified_venue_feedback_v14(text,integer,text) from public,anon;
revoke all on function public.get_venue_reputation_v14(uuid) from public,anon;
grant execute on function public.list_my_venue_menu_v14() to authenticated;
grant execute on function public.list_public_event_venue_menu_v14(text) to anon,authenticated;
grant execute on function public.save_my_venue_menu_item_v14(uuid,text,text,bigint,boolean,integer,integer) to authenticated;
grant execute on function public.create_event_preorder_v14(text,uuid,jsonb,uuid,text) to authenticated;
grant execute on function public.list_my_venue_orders_v14() to authenticated;
grant execute on function public.update_my_venue_order_status_v14(uuid,text) to authenticated;
grant execute on function public.confirm_my_venue_order_cash_payment_v14(uuid) to authenticated;
grant execute on function public.upsert_verified_venue_feedback_v14(text,integer,text) to authenticated;
grant execute on function public.get_venue_reputation_v14(uuid) to authenticated;

-- Low-information realtime pulses let each client refresh its own authorized RPC view.
drop trigger if exists trg_sync_pulse_venue_menu_v14 on public.venue_menu_items;
create trigger trg_sync_pulse_venue_menu_v14
after insert or update or delete on public.venue_menu_items
for each statement execute function public.touch_module_sync_pulse_v14('event_operations');

drop trigger if exists trg_sync_pulse_event_orders_v14 on public.event_orders;
create trigger trg_sync_pulse_event_orders_v14
after insert or update or delete on public.event_orders
for each statement execute function public.touch_module_sync_pulse_v14('event_operations');

drop trigger if exists trg_sync_pulse_venue_feedback_v14 on public.feedback_reviews;
create trigger trg_sync_pulse_venue_feedback_v14
after insert or update or delete on public.feedback_reviews
for each statement execute function public.touch_module_sync_pulse_v14('discovery');

drop trigger if exists trg_sync_pulse_venue_types_v14 on public.venue_types;
create trigger trg_sync_pulse_venue_types_v14
after insert or update or delete on public.venue_types
for each statement execute function public.touch_module_sync_pulse_v14('discovery');

commit;
