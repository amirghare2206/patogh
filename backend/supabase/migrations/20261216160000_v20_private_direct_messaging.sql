-- PATOQ V20: private one-to-one messaging using the shared secure chat engine.
-- Apply to Staging only after V19; no direct client table access is granted.
begin;

create table if not exists public.direct_conversations (
  id uuid primary key default gen_random_uuid(),
  participant_a uuid not null references auth.users(id) on delete cascade,
  participant_b uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check(participant_a<>participant_b),
  check(participant_a<participant_b),
  unique(participant_a,participant_b)
);

create index if not exists direct_conversations_participant_a_v20_idx
  on public.direct_conversations(participant_a,created_at desc);
create index if not exists direct_conversations_participant_b_v20_idx
  on public.direct_conversations(participant_b,created_at desc);

alter table public.direct_conversations enable row level security;
revoke all on public.direct_conversations from public,anon,authenticated;

create or replace function public.can_access_chat_room_v12(
  p_room_id text,p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select p_user_id is not null and p_user_id=auth.uid() and (
    -- Direct messages are strictly participant-only, including for admins.
    (p_room_id like 'dm:%' and exists(select 1 from public.direct_conversations d
      where ('dm:'||d.id::text)=p_room_id and p_user_id in (d.participant_a,d.participant_b)
        and not exists(select 1 from public.user_blocks b where
          (b.blocker_id=d.participant_a and b.blocked_id=d.participant_b)
          or (b.blocker_id=d.participant_b and b.blocked_id=d.participant_a))))
    or
    -- Admin access to operational rooms does not grant access to private DMs.
    (p_room_id not like 'dm:%' and (
      exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and ur.role='admin' and ur.status='active')
      or p_room_id=('support:'||p_user_id::text)
      or exists(select 1 from public.reservations r where r.user_id=p_user_id and r.event_id=p_room_id
        and r.status in ('reserved','confirmed') and r.payment_status in ('not_required','paid')
        and exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and ur.role='participant' and ur.status='active'))
      or exists(
        select 1 from public.patogh_events e
        left join public.organizers o on o.id=e.organizer_id
        left join public.coordinators c on c.id=e.coordinator_id
        left join public.venues v on v.id=e.venue_id
        where e.id=p_room_id and (
          (e.host_id=p_user_id and exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and ur.status='active' and ur.role in ('venue','organizer')))
          or (o.owner_id=p_user_id and exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and ur.role='organizer' and ur.status='active'))
          or (c.user_id=p_user_id and exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and ur.role='coordinator' and ur.status='active'))
          or (v.owner_id=p_user_id and exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and ur.role='venue' and ur.status='active'))
        )
      )
      or exists(select 1 from public.event_staff s join public.user_roles ur
        on ur.user_id=s.user_id and ur.role='coordinator' and ur.status='active'
        where s.event_id=p_room_id and s.user_id=p_user_id and s.staff_role in ('manager','coordinator'))
      or exists(select 1 from public.community_members cm join public.communities c on c.id=cm.community_id
        where cm.community_id::text=p_room_id and cm.user_id=p_user_id
          and not exists(select 1 from public.user_blocks b where
            (b.blocker_id=p_user_id and b.blocked_id=c.owner_id)
            or (b.blocker_id=c.owner_id and b.blocked_id=p_user_id)))
    ))
  );
$$;
revoke all on function public.can_access_chat_room_v12(text,uuid) from public,anon;
grant execute on function public.can_access_chat_room_v12(text,uuid) to authenticated;

create or replace function public.open_direct_conversation_v20(p_other_user_id uuid)
returns text
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_a uuid; v_b uuid; v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_other_user_id is null or p_other_user_id=v_uid then raise exception 'INVALID_DIRECT_MESSAGE_TARGET'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.role='participant' and ur.status='active')
    or not exists(select 1 from public.user_roles ur where ur.user_id=p_other_user_id and ur.role='participant' and ur.status='active') then
    raise exception 'ACTIVE_ACCOUNT_REQUIRED';
  end if;
  if not exists(select 1 from public.profiles p where p.id=p_other_user_id) then raise exception 'DIRECT_MESSAGE_TARGET_NOT_FOUND'; end if;
  if exists(select 1 from public.user_blocks b where
    (b.blocker_id=v_uid and b.blocked_id=p_other_user_id)
    or (b.blocker_id=p_other_user_id and b.blocked_id=v_uid)) then
    raise exception 'DIRECT_MESSAGE_BLOCKED';
  end if;
  v_a:=least(v_uid,p_other_user_id);
  v_b:=greatest(v_uid,p_other_user_id);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(v_a::text),pg_catalog.hashtext(v_b::text));
  insert into public.direct_conversations(participant_a,participant_b)
  values(v_a,v_b) on conflict(participant_a,participant_b) do nothing;
  select id into v_id from public.direct_conversations where participant_a=v_a and participant_b=v_b;
  if v_id is null then raise exception 'DIRECT_CONVERSATION_CREATE_FAILED'; end if;
  return 'dm:'||v_id::text;
end;
$$;
revoke all on function public.open_direct_conversation_v20(uuid) from public,anon;
grant execute on function public.open_direct_conversation_v20(uuid) to authenticated;

create or replace function public.list_my_chat_rooms_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  with rooms as (
    select 'support:'||v_uid::text as room_id,'support'::text as room_type,
      'پشتیبانی پاتوق'::text as title,true as can_post
    union
    select e.id,'event'::text,'گروه '||e.title,true
    from public.patogh_events e where public.can_access_chat_room_v12(e.id,v_uid)
    union
    select c.id::text,'community'::text,c.title,
      (c.community_type='group' or cm.member_role in ('owner','admin'))
    from public.communities c join public.community_members cm on cm.community_id=c.id
    where cm.user_id=v_uid and public.can_access_chat_room_v12(c.id::text,v_uid)
    union
    select 'dm:'||d.id::text,'direct'::text,
      coalesce(nullif(btrim(p.name),''),'گفت‌وگوی خصوصی'),true
    from public.direct_conversations d
    join public.profiles p on p.id=case when d.participant_a=v_uid then d.participant_b else d.participant_a end
    where v_uid in (d.participant_a,d.participant_b)
      and public.can_access_chat_room_v12('dm:'||d.id::text,v_uid)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'room_id',r.room_id,'room_type',r.room_type,'title',r.title,'can_post',r.can_post,
    'last_message',coalesce(last_msg.text,''),'last_message_at',last_msg.created_at
  ) order by last_msg.created_at desc nulls last,r.title),'[]'::jsonb)
  into v_rows from rooms r
  left join lateral(select m.text,m.created_at from public.chat_messages m
    where m.room_id=r.room_id and m.deleted_at is null and m.moderation_hidden_at is null
      and not exists(select 1 from public.user_blocks b where
        (b.blocker_id=v_uid and b.blocked_id=m.user_id)
        or (b.blocker_id=m.user_id and b.blocked_id=v_uid))
    order by m.created_at desc,m.id desc limit 1) last_msg on true;
  return v_rows;
end;
$$;
revoke all on function public.list_my_chat_rooms_v14() from public,anon;
grant execute on function public.list_my_chat_rooms_v14() to authenticated;

-- Notify only the other participant for direct-message inserts. The existing
-- notifications trigger/FCM pipeline handles delivery; no message body or token
-- is sent to third-party clients beyond the recipient's own notification row.
create or replace function public.notify_direct_message_v20()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_conversation uuid; v_recipient uuid; v_preview text;
begin
  if new.room_id not like 'dm:%' then return new; end if;
  begin v_conversation:=substring(new.room_id from 4)::uuid;
  exception when others then return new; end;
  select case when d.participant_a=new.user_id then d.participant_b else d.participant_a end
    into v_recipient from public.direct_conversations d
    where d.id=v_conversation and new.user_id in (d.participant_a,d.participant_b);
  if v_recipient is null or exists(select 1 from public.user_blocks b where
    (b.blocker_id=new.user_id and b.blocked_id=v_recipient)
    or (b.blocker_id=v_recipient and b.blocked_id=new.user_id)) then return new; end if;
  v_preview:=case when char_length(btrim(coalesce(new.text,'')))=0
    then 'یک رسانه برای شما فرستاده شد.' else left(btrim(new.text),120) end;
  insert into public.notifications(user_id,title,body,data)
  values(v_recipient,'پیام خصوصی جدید',v_preview,
    jsonb_build_object('type','direct_message','room_id',new.room_id,'message_id',new.id,'sender_id',new.user_id));
  return new;
end;
$$;
revoke all on function public.notify_direct_message_v20() from public,anon,authenticated;
drop trigger if exists trg_notify_direct_message_v20 on public.chat_messages;
create trigger trg_notify_direct_message_v20 after insert on public.chat_messages
  for each row execute function public.notify_direct_message_v20();

-- Blocking is an explicit, reversible user-controlled relationship. Direct
-- table writes are replaced with owner-checked RPCs and own-row SELECT only.
alter table public.user_blocks enable row level security;
drop policy if exists blocks_self on public.user_blocks;
drop policy if exists "blocks_self" on public.user_blocks;
drop policy if exists user_blocks_read_v20 on public.user_blocks;
create policy user_blocks_read_v20 on public.user_blocks
  for select to authenticated using(blocker_id=auth.uid());
grant select on public.user_blocks to authenticated;
revoke insert,update,delete on public.user_blocks from public,anon,authenticated;

create or replace function public.block_user_v20(p_blocked_user_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_blocked_user_id is null or p_blocked_user_id=v_uid then raise exception 'INVALID_BLOCK_TARGET'; end if;
  if not exists(select 1 from public.profiles p where p.id=p_blocked_user_id) then raise exception 'BLOCK_TARGET_NOT_FOUND'; end if;
  insert into public.user_blocks(blocker_id,blocked_id)
  values(v_uid,p_blocked_user_id) on conflict(blocker_id,blocked_id) do nothing;
end;
$$;
revoke all on function public.block_user_v20(uuid) from public,anon;
grant execute on function public.block_user_v20(uuid) to authenticated;

create or replace function public.unblock_user_v20(p_blocked_user_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  delete from public.user_blocks where blocker_id=v_uid and blocked_id=p_blocked_user_id;
end;
$$;
revoke all on function public.unblock_user_v20(uuid) from public,anon;
grant execute on function public.unblock_user_v20(uuid) to authenticated;

create or replace function public.list_my_blocked_users_v20()
returns jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id',b.blocked_id,'name',coalesce(nullif(btrim(p.name),''),'کاربر پاتوق'),
    'created_at',b.created_at
  ) order by b.created_at desc),'[]'::jsonb)
  from public.user_blocks b left join public.profiles p on p.id=b.blocked_id
  where b.blocker_id=auth.uid() and auth.uid() is not null;
$$;
revoke all on function public.list_my_blocked_users_v20() from public,anon;
grant execute on function public.list_my_blocked_users_v20() to authenticated;

-- A conversation row is a private authorization boundary; the shared social
-- pulse only reveals that a refresh is needed, never participant identities.
create trigger trg_sync_pulse_social_v20_direct_conversations
  after insert or update or delete on public.direct_conversations
  for each statement execute function public.touch_module_sync_pulse_v14('social');

do $$ begin
  begin alter publication supabase_realtime add table public.user_blocks; exception when duplicate_object then null; end;
end $$;

commit;
