-- Patogh V14 Batch 2: surprise collaboration, secure payment intents and Golrizon settlement.
-- Additive migration. Apply on Staging only after Batch 1 migrations.
begin;

-- ---------------------------------------------------------------------------
-- 1) Surprise plans: normalize member identity, enforce target secrecy, use RPCs.
-- ---------------------------------------------------------------------------
alter table public.surprise_members
  add column if not exists id uuid;
update public.surprise_members set id=gen_random_uuid() where id is null;
alter table public.surprise_members alter column id set default gen_random_uuid();
alter table public.surprise_members alter column id set not null;
alter table public.surprise_members drop constraint if exists surprise_members_pkey;
alter table public.surprise_members alter column user_id drop not null;
alter table public.surprise_members add constraint surprise_members_pkey primary key(id);

alter table public.surprise_members
  drop constraint if exists surprise_members_member_role_check,
  drop constraint if exists surprise_members_status_check;
alter table public.surprise_members
  add constraint surprise_members_member_role_check
    check (member_role in ('cohost','collaborator','guest')),
  add constraint surprise_members_status_check
    check (status in ('invited','accepted','declined'));

create unique index if not exists idx_surprise_members_user_unique_v14
  on public.surprise_members(surprise_id,user_id) where user_id is not null;
create unique index if not exists idx_surprise_members_phone_unique_v14
  on public.surprise_members(surprise_id,public.normalize_phone_v14(invitee_phone))
  where invitee_phone is not null;
create index if not exists idx_surprise_members_user_status_v14
  on public.surprise_members(user_id,status,created_at desc);

alter table public.surprise_plans add column if not exists reveal_at timestamptz;
alter table public.surprise_plans add column if not exists linked_event_id text references public.patogh_events(id) on delete set null;

-- Direct writes are disabled: all state transitions go through audited RPCs.
drop policy if exists surprise_creator_read_write on public.surprise_plans;
drop policy if exists surprise_member_read on public.surprise_plans;
drop policy if exists surprise_creator_read_v14 on public.surprise_plans;
drop policy if exists surprise_related_read_v14 on public.surprise_plans;
create policy surprise_creator_read_v14 on public.surprise_plans
  for select to authenticated using (creator_id=auth.uid() or public.is_admin());
create policy surprise_related_read_v14 on public.surprise_plans
  for select to authenticated using (
    exists(select 1 from public.surprise_members m
      where m.surprise_id=surprise_plans.id and m.user_id=auth.uid() and m.status='accepted')
    or (target_user_id=auth.uid() and status='revealed' and hidden_from_target=false)
  );

drop policy if exists surprise_members_related on public.surprise_members;
drop policy if exists surprise_members_creator_insert on public.surprise_members;
drop policy if exists surprise_members_related_read_v14 on public.surprise_members;
create policy surprise_members_related_read_v14 on public.surprise_members
  for select to authenticated using (
    user_id=auth.uid()
    or exists(select 1 from public.surprise_plans s
      where s.id=surprise_members.surprise_id and s.creator_id=auth.uid())
    or public.is_admin()
  );

drop policy if exists surprise_items_member_read on public.surprise_items;
drop policy if exists surprise_items_member_insert on public.surprise_items;
drop policy if exists surprise_items_related_read_v14 on public.surprise_items;
create policy surprise_items_related_read_v14 on public.surprise_items
  for select to authenticated using (
    exists(select 1 from public.surprise_plans s
      where s.id=surprise_items.surprise_id and s.creator_id=auth.uid())
    or exists(select 1 from public.surprise_members m
      where m.surprise_id=surprise_items.surprise_id and m.user_id=auth.uid() and m.status='accepted')
    or exists(select 1 from public.surprise_plans s
      where s.id=surprise_items.surprise_id and s.target_user_id=auth.uid()
        and s.status='revealed' and s.hidden_from_target=false)
    or public.is_admin()
  );
revoke insert,update,delete on public.surprise_plans,public.surprise_members,public.surprise_items
  from anon,authenticated;
grant select on public.surprise_plans,public.surprise_members,public.surprise_items to authenticated;

create or replace function public.create_surprise_plan_v14(
  p_title text,
  p_occasion text,
  p_target_phone text,
  p_reveal_at timestamptz default null,
  p_linked_event_id text default null
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_phone text:=public.normalize_phone_v14(p_target_phone);
  v_target uuid;
  v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 3 and 120 then raise exception 'INVALID_SURPRISE_TITLE'; end if;
  if char_length(trim(coalesce(p_occasion,''))) not between 2 and 50 then raise exception 'INVALID_SURPRISE_OCCASION'; end if;
  if v_phone is null or v_phone !~ '^[+][0-9]{8,15}$' then raise exception 'INVALID_TARGET_PHONE'; end if;
  select p.id into v_target from public.profiles p
    where public.normalize_phone_v14(p.phone)=v_phone limit 1;
  if v_target is null then raise exception 'SURPRISE_TARGET_NOT_REGISTERED'; end if;
  if v_target=v_uid then raise exception 'SURPRISE_TARGET_CANNOT_BE_CREATOR'; end if;
  if p_linked_event_id is not null and not exists(
    select 1 from public.patogh_events e where e.id=p_linked_event_id
      and (e.host_id=v_uid or e.published=true)
  ) then raise exception 'SURPRISE_EVENT_NOT_AVAILABLE'; end if;
  insert into public.surprise_plans(
    creator_id,target_user_id,target_phone,title,occasion,reveal_at,status,
    hidden_from_target,linked_event_id
  ) values (
    v_uid,v_target,v_phone,trim(p_title),trim(p_occasion),p_reveal_at,'planning',true,p_linked_event_id
  ) returning id into v_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(v_uid,'create_surprise','surprise_plan',v_id::text,jsonb_build_object('occasion',p_occasion));
  return jsonb_build_object('id',v_id,'status','planning');
end;
$$;

create or replace function public.list_my_surprises_v14()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'title',s.title,'occasion',s.occasion,
    'target_label',case when s.creator_id=auth.uid() or s.status='revealed' then coalesce(p.name,s.target_phone,'فرد هدف') else 'فرد هدف' end,
    'reveal_at',s.reveal_at,'status',s.status,'hidden_from_target',s.hidden_from_target,
    'is_creator',s.creator_id=auth.uid(),
    'can_manage',s.creator_id=auth.uid() or exists(select 1 from public.surprise_members cm where cm.surprise_id=s.id and cm.user_id=auth.uid() and cm.status='accepted' and cm.member_role in ('cohost','collaborator')),
    'can_invite',s.creator_id=auth.uid() or exists(select 1 from public.surprise_members cm where cm.surprise_id=s.id and cm.user_id=auth.uid() and cm.status='accepted' and cm.member_role='cohost'),
    'invited_count',(select count(*)::integer from public.surprise_members m where m.surprise_id=s.id and m.status in ('invited','accepted')),
    'joined_count',(select count(*)::integer from public.surprise_members m where m.surprise_id=s.id and m.status='accepted'),
    'audience_label','همراهان دعوت‌شده'
  ) order by s.created_at desc),'[]'::jsonb) into v_rows
  from public.surprise_plans s
  left join public.profiles p on p.id=s.target_user_id
  where s.creator_id=auth.uid()
    or exists(select 1 from public.surprise_members m where m.surprise_id=s.id and m.user_id=auth.uid() and m.status='accepted')
    or (s.target_user_id=auth.uid() and s.status='revealed' and s.hidden_from_target=false);
  return v_rows;
end;
$$;

create or replace function public.list_my_surprise_invites_v14()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'member_id',m.id,'surprise_id',s.id,'title',s.title,'occasion',s.occasion,
    'member_role',m.member_role,'status',m.status,'creator_name',coalesce(p.name,'کاربر پاتوق')
  ) order by m.created_at desc),'[]'::jsonb) into v_rows
  from public.surprise_members m
  join public.surprise_plans s on s.id=m.surprise_id
  left join public.profiles p on p.id=s.creator_id
  where m.status='invited' and (
    m.user_id=auth.uid()
    or (m.user_id is null and public.normalize_phone_v14(m.invitee_phone)=
      (select public.normalize_phone_v14(me.phone) from public.profiles me where me.id=auth.uid()))
  );
  return v_rows;
end;
$$;

create or replace function public.invite_surprise_companion_v14(
  p_surprise_id uuid,
  p_phone text,
  p_member_role text default 'collaborator'
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_phone text:=public.normalize_phone_v14(p_phone);
  v_plan public.surprise_plans%rowtype; v_invitee uuid; v_member_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_member_role not in ('cohost','collaborator','guest') then raise exception 'INVALID_SURPRISE_MEMBER_ROLE'; end if;
  select * into v_plan from public.surprise_plans where id=p_surprise_id for update;
  if not found then raise exception 'SURPRISE_NOT_FOUND'; end if;
  if v_plan.creator_id<>v_uid and not exists(
    select 1 from public.surprise_members m where m.surprise_id=p_surprise_id
      and m.user_id=v_uid and m.status='accepted' and m.member_role='cohost'
  ) then raise exception 'SURPRISE_MANAGEMENT_DENIED'; end if;
  if v_plan.status in ('revealed','cancelled') then raise exception 'SURPRISE_CLOSED'; end if;
  if v_phone is null or v_phone !~ '^[+][0-9]{8,15}$' then raise exception 'INVALID_INVITEE_PHONE'; end if;
  if v_phone=public.normalize_phone_v14(v_plan.target_phone) then raise exception 'SURPRISE_TARGET_CANNOT_BE_INVITED'; end if;
  select id into v_invitee from public.profiles where public.normalize_phone_v14(phone)=v_phone limit 1;
  if v_invitee=v_plan.target_user_id or v_invitee=v_plan.creator_id then raise exception 'INVALID_SURPRISE_COMPANION'; end if;
  if exists(select 1 from public.surprise_members m where m.surprise_id=p_surprise_id and m.status in ('invited','accepted') and (
    (v_invitee is not null and m.user_id=v_invitee)
    or (m.invitee_phone is not null and public.normalize_phone_v14(m.invitee_phone)=v_phone)
  )) then raise exception 'SURPRISE_COMPANION_ALREADY_INVITED'; end if;
  insert into public.surprise_members(surprise_id,user_id,invitee_phone,member_role,status)
  values(p_surprise_id,v_invitee,v_phone,p_member_role,'invited') returning id into v_member_id;
  update public.surprise_plans set status='inviting',updated_at=now() where id=p_surprise_id;
  if v_invitee is not null then
    insert into public.notifications(user_id,title,body,data)
    values(v_invitee,'دعوت به سورپرایز','برای همکاری در یک سورپرایز دعوت شده‌ای.',
      jsonb_build_object('type','surprise_invitation','surprise_id',p_surprise_id,'member_id',v_member_id));
  end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(v_uid,'invite_surprise_companion','surprise_plan',p_surprise_id::text,
      jsonb_build_object('member_id',v_member_id,'member_role',p_member_role));
  return jsonb_build_object('member_id',v_member_id,'invitee_registered',v_invitee is not null,'status','invited');
end;
$$;


create or replace function public.list_surprise_members_v14(p_surprise_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.surprise_plans s where s.id=p_surprise_id and (
    s.creator_id=auth.uid() or exists(select 1 from public.surprise_members m where m.surprise_id=s.id and m.user_id=auth.uid() and m.status='accepted' and m.member_role='cohost')
  )) then raise exception 'SURPRISE_MANAGEMENT_DENIED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,'user_id',m.user_id,'display_name',coalesce(p.name,m.invitee_phone,'کاربر دعوت‌شده'),
    'member_role',m.member_role,'status',m.status,'created_at',m.created_at
  ) order by m.created_at),'[]'::jsonb) into v_rows
  from public.surprise_members m left join public.profiles p on p.id=m.user_id
  where m.surprise_id=p_surprise_id;
  return v_rows;
end;
$$;

create or replace function public.remove_surprise_companion_v14(p_surprise_id uuid,p_member_id uuid)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_user uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.surprise_plans s where s.id=p_surprise_id and s.creator_id=auth.uid() and s.status<>'revealed') then
    raise exception 'SURPRISE_CREATOR_REQUIRED';
  end if;
  select user_id into v_user from public.surprise_members where id=p_member_id and surprise_id=p_surprise_id for update;
  if not found then return false; end if;
  delete from public.surprise_members where id=p_member_id and surprise_id=p_surprise_id;
  if v_user is not null then
    insert into public.notifications(user_id,title,body,data)
      values(v_user,'حذف از همراهان سورپرایز','دسترسی همکاری تو به یک سورپرایز لغو شد.',jsonb_build_object('type','surprise_member_removed','surprise_id',p_surprise_id));
  end if;
  return true;
end;
$$;

create or replace function public.update_surprise_companion_role_v14(p_surprise_id uuid,p_member_id uuid,p_member_role text)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_member_role not in ('cohost','collaborator','guest') then raise exception 'INVALID_SURPRISE_MEMBER_ROLE'; end if;
  if not exists(select 1 from public.surprise_plans s where s.id=p_surprise_id and s.creator_id=auth.uid() and s.status<>'revealed') then
    raise exception 'SURPRISE_CREATOR_REQUIRED';
  end if;
  update public.surprise_members set member_role=p_member_role
    where id=p_member_id and surprise_id=p_surprise_id and status in ('invited','accepted');
  return found;
end;
$$;

create or replace function public.respond_surprise_invite_v14(p_member_id uuid,p_accept boolean)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_member public.surprise_members%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_member from public.surprise_members where id=p_member_id for update;
  if not found then raise exception 'SURPRISE_INVITE_NOT_FOUND'; end if;
  if v_member.status<>'invited' then raise exception 'SURPRISE_INVITE_ALREADY_ANSWERED'; end if;
  if v_member.user_id is distinct from v_uid and not (
    v_member.user_id is null and public.normalize_phone_v14(v_member.invitee_phone)=
      (select public.normalize_phone_v14(phone) from public.profiles where id=v_uid)
  ) then raise exception 'SURPRISE_INVITE_ACCESS_DENIED'; end if;
  update public.surprise_members set user_id=v_uid,
    status=case when p_accept then 'accepted' else 'declined' end
  where id=p_member_id;
  if p_accept then
    insert into public.notifications(user_id,title,body,data)
    select s.creator_id,'پاسخ دعوت سورپرایز',
      coalesce(p.name,'یکی از همراهان') || ' دعوت سورپرایز را پذیرفت.',
      jsonb_build_object('type','surprise_invite_response','surprise_id',s.id,'member_id',p_member_id)
    from public.surprise_plans s join public.profiles p on p.id=v_uid
    where s.id=v_member.surprise_id;
  end if;
  return jsonb_build_object('status',case when p_accept then 'accepted' else 'declined' end);
end;
$$;

create or replace function public.add_surprise_item_v14(
  p_surprise_id uuid,p_item_type text,p_body text default null
) returns uuid
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_item uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_item_type not in ('message','gift_idea','task') then raise exception 'INVALID_SURPRISE_ITEM_TYPE'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 2000 then raise exception 'INVALID_SURPRISE_ITEM'; end if;
  if not exists(select 1 from public.surprise_plans s where s.id=p_surprise_id and s.status in ('planning','inviting','ready') and (
    s.creator_id=v_uid or exists(select 1 from public.surprise_members m where m.surprise_id=s.id and m.user_id=v_uid and m.status='accepted' and m.member_role in ('cohost','collaborator'))
  )) then raise exception 'SURPRISE_ITEM_ACCESS_DENIED'; end if;
  insert into public.surprise_items(surprise_id,author_id,item_type,body)
  values(p_surprise_id,v_uid,p_item_type,trim(p_body)) returning id into v_item;
  return v_item;
end;
$$;

create or replace function public.list_surprise_items_v14(p_surprise_id uuid)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.surprise_plans s where s.id=p_surprise_id and (
    s.creator_id=auth.uid()
    or exists(select 1 from public.surprise_members m where m.surprise_id=s.id and m.user_id=auth.uid() and m.status='accepted')
    or (s.target_user_id=auth.uid() and s.status='revealed' and s.hidden_from_target=false)
  )) then raise exception 'SURPRISE_ITEM_ACCESS_DENIED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'item_type',i.item_type,'body',i.body,'completed',i.completed,'author_id',i.author_id,'created_at',i.created_at) order by i.created_at),'[]'::jsonb)
  into v_rows from public.surprise_items i where i.surprise_id=p_surprise_id;
  return v_rows;
end;
$$;

create or replace function public.reveal_surprise_v14(p_surprise_id uuid)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_plan public.surprise_plans%rowtype;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_plan from public.surprise_plans where id=p_surprise_id for update;
  if not found then raise exception 'SURPRISE_NOT_FOUND'; end if;
  if v_plan.creator_id<>auth.uid() then raise exception 'SURPRISE_CREATOR_REQUIRED'; end if;
  if v_plan.status='cancelled' then raise exception 'SURPRISE_CANCELLED'; end if;
  update public.surprise_plans set status='revealed',hidden_from_target=false,updated_at=now() where id=p_surprise_id;
  insert into public.notifications(user_id,title,body,data)
  values(v_plan.target_user_id,'وقت سورپرایز رسید!',
    'یک سورپرایز برای تو آماده شده است.',jsonb_build_object('type','surprise_revealed','surprise_id',p_surprise_id));
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(auth.uid(),'reveal_surprise','surprise_plan',p_surprise_id::text,'{}'::jsonb);
  return true;
end;
$$;

create or replace function public.cancel_surprise_v14(p_surprise_id uuid)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.surprise_plans set status='cancelled',updated_at=now()
    where id=p_surprise_id and creator_id=auth.uid() and status<>'revealed';
  if not found then raise exception 'SURPRISE_CANCEL_NOT_ALLOWED'; end if;
  return true;
end;
$$;


-- Paid private-event publication quotes are server-owned; clients may read only.
revoke insert,update,delete on public.private_event_publications from anon,authenticated;
grant select on public.private_event_publications to authenticated;

create or replace function public.list_private_events_v14()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',e.id,'title',e.title,'event_type',d.ceremony_type,'date_label',e.date_label,
    'location_label',case when e.host_id=auth.uid() or exists(
      select 1 from public.event_invitations i where i.event_id=e.id and i.invitee_user_id=auth.uid() and i.status='accepted'
    ) then e.exact_location_note else 'آدرس پس از پذیرش دعوت نمایش داده می‌شود' end,
    'privacy_mode','دعوتی','host_covers_hosting_cost',d.host_covers_hosting_cost,
    'allow_plus_one',d.allow_plus_one,'plus_one_limit',d.plus_one_limit,
    'invited_count',(select count(*)::integer from public.event_invitations i where i.event_id=e.id and i.status not in ('revoked','expired')),
    'accepted_count',(select count(*)::integer from public.event_invitations i where i.event_id=e.id and i.status='accepted'),
    'is_host',e.host_id=auth.uid(),
    'publication_status',coalesce(pub.publication_status,'draft'),
    'publication_payment_status',coalesce(pub.payment_status,'unpaid'),
    'publication_amount',coalesce(pub.total_amount,0),
    'invitation_status',(select i.status from public.event_invitations i where i.event_id=e.id
      and i.invitee_user_id=auth.uid() and i.status in ('invited','accepted','maybe')
      and (i.expires_at is null or i.expires_at>now()) order by i.created_at desc limit 1)
  ) order by e.created_at desc),'[]'::jsonb) into v_rows
  from public.patogh_events e
  join public.private_event_details d on d.event_id=e.id
  left join public.private_event_publications pub on pub.event_id=e.id
  where e.host_id=auth.uid() or exists(
    select 1 from public.event_invitations i where i.event_id=e.id and i.invitee_user_id=auth.uid()
      and i.status in ('invited','accepted','maybe') and (i.expires_at is null or i.expires_at>now())
  );
  return v_rows;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2) Secure payment ledger and provider-verified intent finalization.
--    The app never writes paid states. Only service-role Edge Functions do.
-- ---------------------------------------------------------------------------
create table if not exists public.payment_intents_v14 (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  purpose text not null check (purpose in ('event_reservation','golrizon_contribution','private_event_publication')),
  event_id text references public.patogh_events(id) on delete restrict,
  reservation_id uuid references public.reservations(id) on delete set null,
  campaign_id uuid references public.golrizon_campaigns(id) on delete restrict,
  contribution_id uuid references public.golrizon_contributions(id) on delete set null,
  amount bigint not null check (amount>0),
  currency text not null default 'IRT' check (currency='IRT'),
  provider text not null,
  provider_reference text,
  provider_transaction_id text,
  payment_url text,
  status text not null default 'pending' check (status in ('pending','paid','failed','expired','refunded')),
  idempotency_key text not null,
  failure_reason text,
  provider_metadata jsonb not null default '{}'::jsonb,
  expires_at timestamptz not null default now()+interval '30 minutes',
  created_at timestamptz not null default now(),
  verified_at timestamptz,
  updated_at timestamptz not null default now(),
  unique(user_id,idempotency_key),
  check ((purpose='event_reservation' and event_id is not null and reservation_id is not null and campaign_id is null and contribution_id is null)
      or (purpose='golrizon_contribution' and campaign_id is not null and contribution_id is not null and event_id is null and reservation_id is null)
      or (purpose='private_event_publication' and event_id is not null and reservation_id is null and campaign_id is null and contribution_id is null))
);
create unique index if not exists idx_payment_provider_reference_v14
  on public.payment_intents_v14(provider,provider_reference) where provider_reference is not null;
create index if not exists idx_payment_intents_user_created_v14
  on public.payment_intents_v14(user_id,created_at desc);
create index if not exists idx_payment_intents_pending_v14
  on public.payment_intents_v14(status,expires_at) where status='pending';
create unique index if not exists idx_payment_event_pending_unique_v14
  on public.payment_intents_v14(reservation_id) where purpose='event_reservation' and status='pending';
create unique index if not exists idx_payment_private_publication_pending_unique_v14
  on public.payment_intents_v14(event_id) where purpose='private_event_publication' and status='pending';

create table if not exists public.payment_ledger_v14 (
  id bigint generated by default as identity primary key,
  intent_id uuid not null unique references public.payment_intents_v14(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  entry_type text not null check (entry_type in ('capture','refund')),
  amount bigint not null check (amount>0),
  currency text not null default 'IRT',
  provider text not null,
  provider_transaction_id text,
  created_at timestamptz not null default now()
);

alter table public.golrizon_contributions
  add column if not exists intent_id uuid references public.payment_intents_v14(id) on delete set null;
create unique index if not exists idx_golrizon_contribution_intent_v14
  on public.golrizon_contributions(intent_id) where intent_id is not null;

alter table public.payment_intents_v14 enable row level security;
alter table public.payment_ledger_v14 enable row level security;
revoke all on public.payment_intents_v14,public.payment_ledger_v14 from public,anon,authenticated;
grant select on public.payment_intents_v14,public.payment_ledger_v14 to authenticated;
create policy payment_intents_owner_read_v14 on public.payment_intents_v14
  for select to authenticated using (user_id=auth.uid() or public.is_admin());
create policy payment_ledger_owner_read_v14 on public.payment_ledger_v14
  for select to authenticated using (user_id=auth.uid() or public.is_admin());
grant all on public.payment_intents_v14,public.payment_ledger_v14 to service_role;

create or replace function public.create_payment_intent_v14(
  p_user_id uuid,p_purpose text,p_idempotency_key text,
  p_event_id text default null,p_campaign_id uuid default null,
  p_amount bigint default null,p_seat_count integer default 1,p_provider text default 'configured',p_anonymous boolean default false,
  p_send_sms boolean default false,p_boost boolean default false,p_premium_template boolean default false
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare
  v_event public.patogh_events%rowtype;
  v_campaign public.golrizon_campaigns%rowtype;
  v_reservation_id uuid; v_contribution_id uuid; v_intent public.payment_intents_v14%rowtype;
  v_amount bigint; v_existing text; v_res_status text; v_pending bigint;
  v_invite_count integer; v_pricing public.private_event_pricing_settings%rowtype;
begin
  if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED'; end if;
  if p_user_id is null or p_idempotency_key is null or length(trim(p_idempotency_key)) not between 16 and 100 then raise exception 'INVALID_PAYMENT_REQUEST'; end if;
  select * into v_intent from public.payment_intents_v14 where user_id=p_user_id and idempotency_key=p_idempotency_key;
  if found then
    return jsonb_build_object('intent_id',v_intent.id,'amount',v_intent.amount,'status',v_intent.status,
      'provider_reference',v_intent.provider_reference,'payment_url',v_intent.payment_url);
  end if;

  if p_purpose='event_reservation' then
    if p_event_id is null or coalesce(p_seat_count,1)<>1 then raise exception 'UNSUPPORTED_EVENT_SEAT_COUNT'; end if;
    select * into v_event from public.patogh_events where id=p_event_id for update;
    if not found or v_event.published is not true then raise exception 'EVENT_NOT_AVAILABLE'; end if;
    if coalesce(v_event.price,0)<=0 then raise exception 'EVENT_PAYMENT_NOT_REQUIRED'; end if;
    if coalesce(v_event.discounted,false) then
      v_amount := (v_event.price * (100-greatest(0,least(coalesce(v_event.discount_percent,0),100))))/100;
    else v_amount:=v_event.price; end if;
    if v_amount<=0 then raise exception 'INVALID_EVENT_AMOUNT'; end if;
    select id,payment_status,status into v_reservation_id,v_existing,v_res_status
      from public.reservations where user_id=p_user_id and event_id=p_event_id for update;
    if v_reservation_id is not null then
      if exists(select 1 from public.payment_intents_v14 where reservation_id=v_reservation_id
        and status='pending' and expires_at<=now() and provider_reference is not null) then
        raise exception 'PAYMENT_INTENT_REQUIRES_PROVIDER_RECONCILIATION';
      end if;
      update public.payment_intents_v14 set status='expired',failure_reason='PAYMENT_INTENT_EXPIRED',updated_at=now()
        where reservation_id=v_reservation_id and status='pending' and expires_at<=now() and provider_reference is null;
      if v_existing in ('paid','not_required') then
        raise exception 'EVENT_ALREADY_PAID_OR_RESERVED';
      end if;
      select * into v_intent from public.payment_intents_v14
        where reservation_id=v_reservation_id and status='pending' and expires_at>now()
        order by created_at desc limit 1;
      if found then
        return jsonb_build_object('intent_id',v_intent.id,'amount',v_intent.amount,'status',v_intent.status,
          'provider_reference',v_intent.provider_reference,'payment_url',v_intent.payment_url);
      end if;
    else
      if (select count(*) from public.reservations r where r.event_id=p_event_id and r.status in ('reserved','confirmed')) >= v_event.capacity then
        raise exception 'EVENT_CAPACITY_REACHED';
      end if;
      insert into public.reservations(user_id,event_id,status,payment_status,amount)
        values(p_user_id,p_event_id,'reserved','pending',v_amount)
        returning id into v_reservation_id;
    end if;
    if v_res_status in ('cancelled','waitlist') and
       (select count(*) from public.reservations r where r.event_id=p_event_id and r.id<>v_reservation_id and r.status in ('reserved','confirmed')) >= v_event.capacity then
      raise exception 'EVENT_CAPACITY_REACHED';
    end if;
    update public.reservations set status='reserved',payment_status='pending',amount=v_amount
      where id=v_reservation_id;
    insert into public.payment_intents_v14(user_id,purpose,event_id,reservation_id,amount,provider,idempotency_key)
      values(p_user_id,p_purpose,p_event_id,v_reservation_id,v_amount,p_provider,p_idempotency_key)
      returning * into v_intent;
  elsif p_purpose='private_event_publication' then
    if p_event_id is null then raise exception 'PRIVATE_EVENT_REQUIRED'; end if;
    if coalesce(p_send_sms,false) then raise exception 'PRIVATE_EVENT_SMS_NOT_CONFIGURED'; end if;
    if coalesce(p_boost,false) then raise exception 'PRIVATE_EVENT_BOOST_NOT_AVAILABLE'; end if;
    perform 1 from public.private_event_details d where d.event_id=p_event_id and d.host_user_id=p_user_id for update;
    if not found then raise exception 'PRIVATE_EVENT_HOST_REQUIRED'; end if;
    select count(*)::integer into v_invite_count from public.event_invitations i
      where i.event_id=p_event_id and i.status not in ('revoked','expired');
    select * into v_pricing from public.private_event_pricing_settings where id='default';
    if not found then raise exception 'PRIVATE_EVENT_PRICING_NOT_CONFIGURED'; end if;
    v_amount := v_pricing.base_publish_fee +
      greatest(0,v_invite_count-v_pricing.included_invites)*v_pricing.extra_invite_fee +
      case when coalesce(p_premium_template,false) then v_pricing.premium_template_fee else 0 end;
    if v_amount<=0 then raise exception 'INVALID_PRIVATE_EVENT_PUBLICATION_AMOUNT'; end if;
    if exists(select 1 from public.payment_intents_v14 where user_id=p_user_id and event_id=p_event_id
      and purpose='private_event_publication' and status='pending' and expires_at<=now() and provider_reference is not null) then
      raise exception 'PAYMENT_INTENT_REQUIRES_PROVIDER_RECONCILIATION';
    end if;
    update public.payment_intents_v14 set status='expired',failure_reason='PAYMENT_INTENT_EXPIRED',updated_at=now()
      where user_id=p_user_id and event_id=p_event_id and purpose='private_event_publication'
        and status='pending' and expires_at<=now() and provider_reference is null;
    select * into v_intent from public.payment_intents_v14
      where user_id=p_user_id and event_id=p_event_id and purpose='private_event_publication'
        and status='pending' and expires_at>now() order by created_at desc limit 1;
    if found then
      return jsonb_build_object('intent_id',v_intent.id,'amount',v_intent.amount,'status',v_intent.status,
        'provider_reference',v_intent.provider_reference,'payment_url',v_intent.payment_url);
    end if;
    if exists(select 1 from public.private_event_publications p where p.event_id=p_event_id and p.host_user_id=p_user_id and p.payment_status='paid') then
      raise exception 'PRIVATE_EVENT_ALREADY_PUBLISHED';
    end if;
    insert into public.private_event_publications(
      event_id,host_user_id,invite_count,sms_count,base_fee,extra_invite_cost,sms_cost,boost_cost,
      premium_template_cost,total_amount,payment_status,publication_status,boost_enabled,premium_template_enabled
    ) values (
      p_event_id,p_user_id,v_invite_count,0,v_pricing.base_publish_fee,
      greatest(0,v_invite_count-v_pricing.included_invites)*v_pricing.extra_invite_fee,0,0,
      case when coalesce(p_premium_template,false) then v_pricing.premium_template_fee else 0 end,
      v_amount,'pending','ready',false,coalesce(p_premium_template,false)
    ) on conflict(event_id) do update set
      invite_count=excluded.invite_count,sms_count=0,base_fee=excluded.base_fee,
      extra_invite_cost=excluded.extra_invite_cost,sms_cost=0,boost_cost=0,
      premium_template_cost=excluded.premium_template_cost,total_amount=excluded.total_amount,
      payment_status='pending',publication_status='ready',boost_enabled=false,
      premium_template_enabled=excluded.premium_template_enabled,updated_at=now()
    where public.private_event_publications.host_user_id=p_user_id
      and public.private_event_publications.payment_status<>'paid';
    if not found then raise exception 'PRIVATE_EVENT_PUBLICATION_UPDATE_DENIED'; end if;
    insert into public.payment_intents_v14(user_id,purpose,event_id,amount,provider,idempotency_key)
      values(p_user_id,p_purpose,p_event_id,v_amount,p_provider,p_idempotency_key)
      returning * into v_intent;
  elsif p_purpose='golrizon_contribution' then
    if p_campaign_id is null or coalesce(p_amount,0)<=0 then raise exception 'INVALID_GOLRIZON_AMOUNT'; end if;
    select * into v_campaign from public.golrizon_campaigns where id=p_campaign_id for update;
    if not found or v_campaign.status<>'active' or not v_campaign.beneficiary_verified or not v_campaign.public_listing then
      raise exception 'GOLRIZON_NOT_AVAILABLE';
    end if;
    if v_campaign.deadline_at is not null and v_campaign.deadline_at<=now() then raise exception 'GOLRIZON_CAMPAIGN_EXPIRED'; end if;
    select coalesce(sum(c.amount),0) into v_pending from public.golrizon_contributions c
      where c.campaign_id=p_campaign_id and c.payment_status='pending';
    v_amount:=p_amount;
    if v_amount>greatest(0,v_campaign.goal_amount-v_campaign.raised_amount-v_pending) then
      raise exception 'GOLRIZON_AMOUNT_EXCEEDS_REMAINING';
    end if;
    insert into public.golrizon_contributions(campaign_id,contributor_id,amount,anonymous,payment_status)
      values(p_campaign_id,p_user_id,v_amount,coalesce(p_anonymous,false),'pending') returning id into v_contribution_id;
    insert into public.payment_intents_v14(user_id,purpose,campaign_id,contribution_id,amount,provider,idempotency_key)
      values(p_user_id,p_purpose,p_campaign_id,v_contribution_id,v_amount,p_provider,p_idempotency_key)
      returning * into v_intent;
    update public.golrizon_contributions set intent_id=v_intent.id where id=v_contribution_id;
  else raise exception 'UNSUPPORTED_PAYMENT_PURPOSE'; end if;

  return jsonb_build_object('intent_id',v_intent.id,'amount',v_intent.amount,'status',v_intent.status,
    'reservation_id',v_intent.reservation_id,'contribution_id',v_intent.contribution_id);
end;
$$;

create or replace function public.attach_payment_provider_v14(
  p_intent_id uuid,p_provider_reference text,p_payment_url text,p_provider_metadata jsonb default '{}'::jsonb
) returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED'; end if;
  if p_provider_reference is null or length(trim(p_provider_reference))<2 then raise exception 'INVALID_PROVIDER_REFERENCE'; end if;
  if p_payment_url is null or p_payment_url !~ '^https://' then raise exception 'INVALID_PAYMENT_URL'; end if;
  update public.payment_intents_v14 set provider_reference=trim(p_provider_reference),payment_url=p_payment_url,
    provider_metadata=coalesce(p_provider_metadata,'{}'::jsonb),updated_at=now()
  where id=p_intent_id and status='pending' and expires_at>now();
  return found;
end;
$$;

create or replace function public.finalize_payment_intent_v14(
  p_intent_id uuid,p_provider_reference text,p_provider_transaction_id text,
  p_verified boolean,p_failure_reason text default null
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_intent public.payment_intents_v14%rowtype; v_raised bigint;
begin
  if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED'; end if;
  select * into v_intent from public.payment_intents_v14 where id=p_intent_id for update;
  if not found then raise exception 'PAYMENT_INTENT_NOT_FOUND'; end if;
  if v_intent.status='paid' then return jsonb_build_object('status','paid','intent_id',v_intent.id,'idempotent',true); end if;
  if v_intent.status<>'pending' then return jsonb_build_object('status',v_intent.status,'intent_id',v_intent.id,'idempotent',true); end if;
  if v_intent.provider_reference is null or v_intent.provider_reference is distinct from p_provider_reference then
    raise exception 'PAYMENT_PROVIDER_REFERENCE_MISMATCH';
  end if;
  if coalesce(p_verified,false) then
    update public.payment_intents_v14 set status='paid',provider_transaction_id=p_provider_transaction_id,
      verified_at=now(),updated_at=now() where id=p_intent_id;
    insert into public.payment_ledger_v14(intent_id,user_id,entry_type,amount,currency,provider,provider_transaction_id)
      values(v_intent.id,v_intent.user_id,'capture',v_intent.amount,v_intent.currency,v_intent.provider,p_provider_transaction_id)
      on conflict(intent_id) do nothing;
    if v_intent.purpose='event_reservation' then
      update public.reservations set status='confirmed',payment_status='paid',amount=v_intent.amount
        where id=v_intent.reservation_id and user_id=v_intent.user_id;
      update public.patogh_events e set reserved_count=(
        select count(*)::integer from public.reservations r where r.event_id=e.id and r.status in ('reserved','confirmed')
      ) where e.id=v_intent.event_id;
    elsif v_intent.purpose='private_event_publication' then
      update public.private_event_publications set payment_status='paid',publication_status='published',
        payment_reference=v_intent.provider_reference,paid_at=now(),published_at=now(),updated_at=now()
      where event_id=v_intent.event_id and host_user_id=v_intent.user_id and payment_status='pending';
    elsif v_intent.purpose='golrizon_contribution' then
      update public.golrizon_contributions set payment_status='paid',payment_reference=v_intent.provider_reference,
        paid_at=now() where id=v_intent.contribution_id and intent_id=v_intent.id;
      update public.golrizon_campaigns c set
        raised_amount=(select coalesce(sum(gc.amount),0) from public.golrizon_contributions gc where gc.campaign_id=c.id and gc.payment_status='paid'),
        status=case when (select coalesce(sum(gc.amount),0) from public.golrizon_contributions gc where gc.campaign_id=c.id and gc.payment_status='paid')>=c.goal_amount then 'funded' when c.status='closed' then 'closed' else 'active' end,
        updated_at=now()
      where c.id=v_intent.campaign_id;
      insert into public.golrizon_allocations(campaign_id,destination_type,destination_reference,amount,status)
      select c.id,
        case when c.purpose='event_seat' then 'event_reservation'
             when c.purpose='charity' then 'verified_charity_partner'
             else 'verified_beneficiary' end,
        case when c.purpose='event_seat' then coalesce(c.linked_event_id,'')
             else coalesce(c.beneficiary_user_id::text,c.id::text) end,
        v_intent.amount,'reserved'
      from public.golrizon_campaigns c where c.id=v_intent.campaign_id;
    end if;
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
      values(v_intent.user_id,'payment_captured','payment_intent',v_intent.id::text,
        jsonb_build_object('purpose',v_intent.purpose,'amount',v_intent.amount,'provider',v_intent.provider));
    return jsonb_build_object('status','paid','intent_id',v_intent.id,'amount',v_intent.amount);
  else
    update public.payment_intents_v14 set status='failed',failure_reason=left(coalesce(p_failure_reason,'PAYMENT_NOT_VERIFIED'),500),updated_at=now()
      where id=p_intent_id;
    if v_intent.reservation_id is not null then
      update public.reservations set status='cancelled',payment_status='failed'
        where id=v_intent.reservation_id and payment_status='pending'
          and not exists(select 1 from public.payment_intents_v14 other where other.reservation_id=v_intent.reservation_id
            and other.id<>v_intent.id and other.status='pending' and other.expires_at>now());
    end if;
    if v_intent.contribution_id is not null then
      update public.golrizon_contributions set payment_status='failed'
        where id=v_intent.contribution_id and payment_status='pending';
    end if;
    if v_intent.purpose='private_event_publication' then
      update public.private_event_publications set payment_status='failed',publication_status='ready',updated_at=now()
        where event_id=v_intent.event_id and host_user_id=v_intent.user_id and payment_status='pending'
        and not exists(select 1 from public.payment_intents_v14 other where other.event_id=v_intent.event_id
          and other.purpose='private_event_publication' and other.id<>v_intent.id and other.status='pending' and other.expires_at>now());
    end if;
    return jsonb_build_object('status','failed','intent_id',v_intent.id);
  end if;
end;
$$;


create or replace function public.fail_payment_intent_v14(p_intent_id uuid,p_failure_reason text default 'PAYMENT_CREATE_FAILED')
returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_intent public.payment_intents_v14%rowtype;
begin
  if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED'; end if;
  select * into v_intent from public.payment_intents_v14 where id=p_intent_id for update;
  if not found or v_intent.status<>'pending' then return false; end if;
  update public.payment_intents_v14 set status='failed',failure_reason=left(coalesce(p_failure_reason,'PAYMENT_CREATE_FAILED'),500),updated_at=now()
    where id=p_intent_id;
  if v_intent.reservation_id is not null then
    update public.reservations set status='cancelled',payment_status='failed'
      where id=v_intent.reservation_id and payment_status='pending'
          and not exists(select 1 from public.payment_intents_v14 other where other.reservation_id=v_intent.reservation_id
            and other.id<>v_intent.id and other.status='pending' and other.expires_at>now());
  end if;
  if v_intent.contribution_id is not null then
    update public.golrizon_contributions set payment_status='failed'
      where id=v_intent.contribution_id and payment_status='pending';
  end if;
  if v_intent.purpose='private_event_publication' then
    update public.private_event_publications set payment_status='failed',publication_status='ready',updated_at=now()
      where event_id=v_intent.event_id and host_user_id=v_intent.user_id and payment_status='pending'
        and not exists(select 1 from public.payment_intents_v14 other where other.event_id=v_intent.event_id
          and other.purpose='private_event_publication' and other.id<>v_intent.id and other.status='pending' and other.expires_at>now());
  end if;
  return true;
end;
$$;

create or replace function public.expire_payment_intents_v14(p_limit integer default 200)
returns integer language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_count integer;
begin
  if coalesce(auth.role(),'')<>'service_role' then raise exception 'SERVICE_ROLE_REQUIRED'; end if;
  with expired as (
    select id,reservation_id,contribution_id from public.payment_intents_v14
    where status='pending' and expires_at<=now() and provider_reference is null
    order by expires_at limit greatest(1,least(coalesce(p_limit,200),1000))
    for update skip locked
  ), changed as (
    update public.payment_intents_v14 p set status='expired',failure_reason='PAYMENT_INTENT_EXPIRED',updated_at=now()
    from expired e where p.id=e.id returning p.id,e.reservation_id,e.contribution_id
  )
  select count(*)::integer into v_count from changed;
  update public.reservations r set status='cancelled',payment_status='failed'
    where r.id in (select reservation_id from public.payment_intents_v14 where status='expired' and reservation_id is not null)
      and r.payment_status='pending'
      and not exists(select 1 from public.payment_intents_v14 other where other.reservation_id=r.id
        and other.status='pending' and other.expires_at>now());
  update public.golrizon_contributions c set payment_status='failed'
    where c.intent_id in (select id from public.payment_intents_v14 where status='expired') and c.payment_status='pending';
  update public.private_event_publications p set payment_status='failed',publication_status='ready',updated_at=now()
    where p.event_id in (select event_id from public.payment_intents_v14 where status='expired' and purpose='private_event_publication')
      and p.payment_status='pending'
      and not exists(select 1 from public.payment_intents_v14 other where other.event_id=p.event_id
        and other.purpose='private_event_publication' and other.status='pending' and other.expires_at>now());
  return coalesce(v_count,0);
end;
$$;

revoke all on function public.create_payment_intent_v14(uuid,text,text,text,uuid,bigint,integer,text,boolean,boolean,boolean,boolean) from public,anon,authenticated;
revoke all on function public.fail_payment_intent_v14(uuid,text) from public,anon,authenticated;
revoke all on function public.expire_payment_intents_v14(integer) from public,anon,authenticated;
revoke all on function public.attach_payment_provider_v14(uuid,text,text,jsonb) from public,anon,authenticated;
revoke all on function public.finalize_payment_intent_v14(uuid,text,text,boolean,text) from public,anon,authenticated;
grant execute on function public.create_payment_intent_v14(uuid,text,text,text,uuid,bigint,integer,text,boolean,boolean,boolean,boolean) to service_role;
grant execute on function public.fail_payment_intent_v14(uuid,text) to service_role;
grant execute on function public.expire_payment_intents_v14(integer) to service_role;
grant execute on function public.attach_payment_provider_v14(uuid,text,text,jsonb) to service_role;
grant execute on function public.finalize_payment_intent_v14(uuid,text,text,boolean,text) to service_role;


-- Realtime subscriptions are enabled only for the durable rows the app observes.
do $$
declare v_table text;
begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    foreach v_table in array array['surprise_plans','surprise_members','surprise_items',
      'golrizon_campaigns','golrizon_contributions','golrizon_allocations',
      'payment_intents_v14','payment_ledger_v14','private_event_publications'] loop
      if to_regclass('public.'||v_table) is not null and not exists(
        select 1 from pg_publication_tables where pubname='supabase_realtime'
          and schemaname='public' and tablename=v_table
      ) then
        execute format('alter publication supabase_realtime add table public.%I',v_table);
      end if;
    end loop;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3) Golrizon campaign management, verified contribution listing and settlement.
-- ---------------------------------------------------------------------------
create table if not exists public.golrizon_settlements_v14 (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.golrizon_campaigns(id) on delete restrict,
  amount bigint not null check (amount>0),
  destination_type text not null check (destination_type in ('verified_beneficiary','verified_charity_partner')),
  destination_reference text not null,
  status text not null default 'requested' check (status in ('requested','approved','paid','rejected')),
  requested_by uuid not null references auth.users(id),
  reviewed_by uuid references auth.users(id),
  transfer_reference text,
  review_note text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  paid_at timestamptz,
  updated_at timestamptz not null default now()
);
create index if not exists idx_golrizon_settlements_campaign_v14
  on public.golrizon_settlements_v14(campaign_id,created_at desc);
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists(
    select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='golrizon_settlements_v14'
  ) then alter publication supabase_realtime add table public.golrizon_settlements_v14; end if;
end; $$;
revoke insert,update,delete on public.golrizon_campaigns from anon,authenticated;
grant select on public.golrizon_campaigns to authenticated;
alter table public.golrizon_settlements_v14 enable row level security;
revoke all on public.golrizon_settlements_v14 from public,anon,authenticated;
grant select on public.golrizon_settlements_v14 to authenticated;
create policy golrizon_settlements_admin_or_creator_read_v14 on public.golrizon_settlements_v14
  for select to authenticated using (public.is_admin() or exists(
    select 1 from public.golrizon_campaigns c where c.id=campaign_id and c.creator_id=auth.uid()
  ));

create or replace function public.create_golrizon_campaign_v14(
  p_purpose text,p_title text,p_description text,p_beneficiary_label text,
  p_goal_amount bigint,p_deadline_at timestamptz default null,
  p_linked_event_id text default null,p_public_listing boolean default true
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_purpose not in ('event_seat','charity','personal_help','community_cause') then raise exception 'INVALID_GOLRIZON_PURPOSE'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 5 and 120 then raise exception 'INVALID_GOLRIZON_TITLE'; end if;
  if coalesce(p_goal_amount,0)<=0 or p_goal_amount>100000000000 then raise exception 'INVALID_GOLRIZON_GOAL'; end if;
  if p_purpose='event_seat' and (p_linked_event_id is null or not exists(
    select 1 from public.patogh_events e where e.id=p_linked_event_id and e.published=true
  )) then raise exception 'GOLRIZON_EVENT_REQUIRED'; end if;
  if p_deadline_at is not null and p_deadline_at<=now() then raise exception 'INVALID_GOLRIZON_DEADLINE'; end if;
  insert into public.golrizon_campaigns(
    creator_id,purpose,title,public_description,beneficiary_display_name,
    linked_event_id,goal_amount,deadline_at,public_listing,status,beneficiary_verified
  ) values (
    auth.uid(),p_purpose,trim(p_title),left(coalesce(p_description,''),4000),left(coalesce(p_beneficiary_label,''),160),
    p_linked_event_id,p_goal_amount,p_deadline_at,coalesce(p_public_listing,true),'pending_approval',false
  ) returning id into v_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(auth.uid(),'create_golrizon_campaign','golrizon_campaign',v_id::text,jsonb_build_object('purpose',p_purpose,'goal_amount',p_goal_amount));
  return v_id;
end;
$$;

create or replace function public.review_golrizon_campaign_v14(p_campaign_id uuid,p_approve boolean,p_review_note text default null)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  update public.golrizon_campaigns set status=case when p_approve then 'active' else 'rejected' end,
    beneficiary_verified=coalesce(p_approve,false),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now()
  where id=p_campaign_id and status='pending_approval';
  if not found then raise exception 'GOLRIZON_REVIEW_NOT_ALLOWED'; end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(auth.uid(),case when p_approve then 'approve_golrizon' else 'reject_golrizon' end,
      'golrizon_campaign',p_campaign_id::text,jsonb_build_object('note',left(coalesce(p_review_note,''),1000)));
  return true;
end;
$$;


create or replace function public.close_golrizon_campaign_v14(p_campaign_id uuid)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  update public.golrizon_campaigns set status='closed',updated_at=now()
    where id=p_campaign_id and status in ('active','funded') and beneficiary_verified=true;
  if not found then raise exception 'GOLRIZON_CLOSE_NOT_ALLOWED'; end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(auth.uid(),'close_golrizon_campaign','golrizon_campaign',p_campaign_id::text,'{}'::jsonb);
  return true;
end;
$$;

create or replace function public.list_golrizon_campaigns_v14(p_admin boolean default false)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_admin and not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',c.id,'title',c.title,'purpose',c.purpose,
    'beneficiary_label',case when c.beneficiary_verified then coalesce(c.beneficiary_display_name,'ذی‌نفع تأییدشده') else 'ذی‌نفع پس از بررسی اعلام می‌شود' end,
    'goal_amount',c.goal_amount,'raised_amount',c.raised_amount,'deadline_at',c.deadline_at,
    'event_id',c.linked_event_id,'event_title',e.title,'beneficiary_verified',c.beneficiary_verified,
    'public_listing',c.public_listing,'status',c.status,
    'contributor_count',(select count(distinct gc.contributor_id)::integer from public.golrizon_contributions gc where gc.campaign_id=c.id and gc.payment_status='paid')
  ) order by c.created_at desc),'[]'::jsonb) into v_rows
  from public.golrizon_campaigns c left join public.patogh_events e on e.id=c.linked_event_id
  where (p_admin and public.is_admin()) or c.creator_id=auth.uid()
    or (c.public_listing=true and c.status in ('active','funded','closed'));
  return v_rows;
end;
$$;


create or replace function public.list_golrizon_settlements_v14()
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'campaign_id',s.campaign_id,'campaign_title',c.title,'amount',s.amount,
    'destination_type',s.destination_type,'destination_reference',s.destination_reference,
    'status',s.status,'transfer_reference',s.transfer_reference,'review_note',s.review_note,
    'created_at',s.created_at,'paid_at',s.paid_at
  ) order by s.created_at desc),'[]'::jsonb) into v_rows
  from public.golrizon_settlements_v14 s join public.golrizon_campaigns c on c.id=s.campaign_id;
  return v_rows;
end;
$$;

create or replace function public.create_golrizon_settlement_v14(
  p_campaign_id uuid,p_amount bigint,p_destination_type text,p_destination_reference text
) returns uuid language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_campaign public.golrizon_campaigns%rowtype; v_available bigint; v_id uuid;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select * into v_campaign from public.golrizon_campaigns where id=p_campaign_id for update;
  if not found then raise exception 'GOLRIZON_NOT_FOUND'; end if;
  if v_campaign.purpose='event_seat' then raise exception 'EVENT_SEAT_FUNDS_ARE_EARMARKED'; end if;
  if v_campaign.status not in ('funded','closed') or not v_campaign.beneficiary_verified then raise exception 'GOLRIZON_BENEFICIARY_NOT_VERIFIED_OR_NOT_CLOSED'; end if;
  if p_destination_type not in ('verified_beneficiary','verified_charity_partner') then raise exception 'INVALID_SETTLEMENT_DESTINATION'; end if;
  if char_length(trim(coalesce(p_destination_reference,''))) not between 4 and 160 then raise exception 'INVALID_SETTLEMENT_DESTINATION_REFERENCE'; end if;
  select coalesce(sum(c.amount),0)-coalesce((select sum(s.amount) from public.golrizon_settlements_v14 s where s.campaign_id=p_campaign_id and s.status in ('requested','approved','paid')),0)
    into v_available from public.golrizon_contributions c where c.campaign_id=p_campaign_id and c.payment_status='paid';
  if p_amount<=0 or p_amount>v_available then raise exception 'SETTLEMENT_AMOUNT_EXCEEDS_AVAILABLE'; end if;
  insert into public.golrizon_settlements_v14(campaign_id,amount,destination_type,destination_reference,status,requested_by)
    values(p_campaign_id,p_amount,p_destination_type,trim(p_destination_reference),'requested',auth.uid()) returning id into v_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(auth.uid(),'request_golrizon_settlement','golrizon_settlement',v_id::text,jsonb_build_object('campaign_id',p_campaign_id,'amount',p_amount));
  return v_id;
end;
$$;

create or replace function public.transition_golrizon_settlement_v14(
  p_settlement_id uuid,p_action text,p_transfer_reference text default null,p_review_note text default null
) returns boolean language plpgsql security definer
set search_path=pg_catalog,public
as $$
declare v_settlement public.golrizon_settlements_v14%rowtype; v_status text;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select * into v_settlement from public.golrizon_settlements_v14 where id=p_settlement_id for update;
  if not found then raise exception 'SETTLEMENT_NOT_FOUND'; end if;
  if p_action='approve' and v_settlement.status='requested' then v_status:='approved';
  elsif p_action='reject' and v_settlement.status='requested' then v_status:='rejected';
  elsif p_action='mark_paid' and v_settlement.status='approved' then
    if char_length(trim(coalesce(p_transfer_reference,''))) not between 4 and 160 then raise exception 'TRANSFER_REFERENCE_REQUIRED'; end if;
    v_status:='paid';
  else raise exception 'SETTLEMENT_TRANSITION_NOT_ALLOWED'; end if;
  update public.golrizon_settlements_v14 set status=v_status,reviewed_by=auth.uid(),reviewed_at=case when p_action in ('approve','reject') then now() else reviewed_at end,
    transfer_reference=case when p_action='mark_paid' then trim(p_transfer_reference) else transfer_reference end,
    paid_at=case when p_action='mark_paid' then now() else paid_at end,
    review_note=left(coalesce(p_review_note,review_note,''),1000),updated_at=now()
  where id=p_settlement_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(auth.uid(),'golrizon_settlement_'||p_action,'golrizon_settlement',p_settlement_id::text,
      jsonb_build_object('status',v_status,'transfer_reference',case when p_action='mark_paid' then p_transfer_reference else null end));
  return true;
end;
$$;

revoke all on function public.create_surprise_plan_v14(text,text,text,timestamptz,text) from public,anon;
revoke all on function public.list_my_surprises_v14() from public,anon;
revoke all on function public.list_my_surprise_invites_v14() from public,anon;
revoke all on function public.invite_surprise_companion_v14(uuid,text,text) from public,anon;
revoke all on function public.list_surprise_members_v14(uuid) from public,anon;
revoke all on function public.remove_surprise_companion_v14(uuid,uuid) from public,anon;
revoke all on function public.update_surprise_companion_role_v14(uuid,uuid,text) from public,anon;
revoke all on function public.respond_surprise_invite_v14(uuid,boolean) from public,anon;
revoke all on function public.add_surprise_item_v14(uuid,text,text) from public,anon;
revoke all on function public.list_surprise_items_v14(uuid) from public,anon;
revoke all on function public.reveal_surprise_v14(uuid) from public,anon;
revoke all on function public.cancel_surprise_v14(uuid) from public,anon;
revoke all on function public.create_golrizon_campaign_v14(text,text,text,text,bigint,timestamptz,text,boolean) from public,anon;
revoke all on function public.review_golrizon_campaign_v14(uuid,boolean,text) from public,anon;
revoke all on function public.close_golrizon_campaign_v14(uuid) from public,anon;
revoke all on function public.list_golrizon_campaigns_v14(boolean) from public,anon;
revoke all on function public.list_golrizon_settlements_v14() from public,anon;
revoke all on function public.create_golrizon_settlement_v14(uuid,bigint,text,text) from public,anon;
revoke all on function public.transition_golrizon_settlement_v14(uuid,text,text,text) from public,anon;

grant execute on function public.create_surprise_plan_v14(text,text,text,timestamptz,text) to authenticated;
grant execute on function public.list_my_surprises_v14() to authenticated;
grant execute on function public.list_my_surprise_invites_v14() to authenticated;
grant execute on function public.invite_surprise_companion_v14(uuid,text,text) to authenticated;
grant execute on function public.list_surprise_members_v14(uuid) to authenticated;
grant execute on function public.remove_surprise_companion_v14(uuid,uuid) to authenticated;
grant execute on function public.update_surprise_companion_role_v14(uuid,uuid,text) to authenticated;
grant execute on function public.respond_surprise_invite_v14(uuid,boolean) to authenticated;
grant execute on function public.add_surprise_item_v14(uuid,text,text) to authenticated;
grant execute on function public.list_surprise_items_v14(uuid) to authenticated;
grant execute on function public.reveal_surprise_v14(uuid) to authenticated;
grant execute on function public.cancel_surprise_v14(uuid) to authenticated;
grant execute on function public.create_golrizon_campaign_v14(text,text,text,text,bigint,timestamptz,text,boolean) to authenticated;
grant execute on function public.review_golrizon_campaign_v14(uuid,boolean,text) to authenticated;
grant execute on function public.close_golrizon_campaign_v14(uuid) to authenticated;
grant execute on function public.list_golrizon_campaigns_v14(boolean) to authenticated;
grant execute on function public.list_golrizon_settlements_v14() to authenticated;
grant execute on function public.create_golrizon_settlement_v14(uuid,bigint,text,text) to authenticated;
grant execute on function public.transition_golrizon_settlement_v14(uuid,text,text,text) to authenticated;

commit;
