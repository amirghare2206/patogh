-- Patogh V14: real push delivery, circle occasion reminders, and managed calendar feeds.
-- Additive migration. Apply to Staging only after all prior V14 migrations.
begin;

-- ---------------------------------------------------------------------------
-- Push delivery queue: every durable in-app notification may also be delivered
-- to registered devices through FCM HTTP v1. The queue is service-role only.
-- ---------------------------------------------------------------------------
create table if not exists public.push_delivery_queue (
  id uuid primary key default gen_random_uuid(),
  notification_id uuid not null unique
    references public.notifications(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','processing','sent','failed')),
  attempts integer not null default 0 check (attempts >= 0),
  next_attempt_at timestamptz not null default now(),
  last_error text,
  sent_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_push_delivery_due_v14
  on public.push_delivery_queue(status,next_attempt_at,created_at)
  where status in ('pending','processing');

alter table public.push_delivery_queue enable row level security;
revoke all on public.push_delivery_queue from public, anon, authenticated;
grant all on public.push_delivery_queue to service_role;

-- Device tokens are writable only through the authenticated owner RPC above.
drop policy if exists tokens_self on public.device_tokens;
revoke all on public.device_tokens from public, anon, authenticated;
grant select on public.device_tokens to authenticated;
drop policy if exists tokens_self_read_v14 on public.device_tokens;
create policy tokens_self_read_v14 on public.device_tokens
  for select to authenticated using (auth.uid()=user_id);
grant all on public.device_tokens to service_role;

create or replace function public.enqueue_notification_push_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if new.data ? 'push' and lower(coalesce(new.data->>'push','')) = 'false' then
    return new;
  end if;

  insert into public.push_delivery_queue(notification_id,user_id)
  values(new.id,new.user_id)
  on conflict(notification_id) do nothing;
  return new;
end;
$$;

revoke all on function public.enqueue_notification_push_v14() from public,anon,authenticated;

drop trigger if exists trg_enqueue_notification_push_v14 on public.notifications;
create trigger trg_enqueue_notification_push_v14
after insert on public.notifications
for each row execute function public.enqueue_notification_push_v14();

create or replace function public.register_device_token_v14(
  p_token text,
  p_platform text
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_platform text := lower(trim(coalesce(p_platform,'')));
  v_token text := trim(coalesce(p_token,''));
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if length(v_token) < 40 or length(v_token) > 4096 then
    raise exception 'INVALID_DEVICE_TOKEN';
  end if;
  if v_platform not in ('web','android','ios','macos','windows') then
    raise exception 'INVALID_DEVICE_PLATFORM';
  end if;

  insert into public.device_tokens(token,user_id,platform,updated_at)
  values(v_token,auth.uid(),v_platform,now())
  on conflict(token) do update
    set user_id=excluded.user_id,
        platform=excluded.platform,
        updated_at=now();
  return true;
end;
$$;

create or replace function public.unregister_device_token_v14(p_token text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  delete from public.device_tokens
  where token=trim(coalesce(p_token,'')) and user_id=auth.uid();
  return found;
end;
$$;

revoke all on function public.register_device_token_v14(text,text) from public,anon;
revoke all on function public.unregister_device_token_v14(text) from public,anon;
grant execute on function public.register_device_token_v14(text,text) to authenticated;
grant execute on function public.unregister_device_token_v14(text) to authenticated;

create or replace function public.claim_push_delivery_batch_v14(p_limit integer default 50)
returns table(
  id uuid,
  notification_id uuid,
  user_id uuid,
  attempts integer,
  title text,
  body text,
  data jsonb
)
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if coalesce(auth.role(),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED';
  end if;

  return query
  with candidates as (
    select q.id
    from public.push_delivery_queue q
    where (
      (q.status='pending' and q.next_attempt_at <= now())
      or (q.status='processing' and q.updated_at < now() - interval '10 minutes')
    )
    order by q.created_at
    limit greatest(1,least(coalesce(p_limit,50),200))
    for update skip locked
  ),
  claimed as (
    update public.push_delivery_queue q
    set status='processing',
        attempts=q.attempts+1,
        updated_at=now()
    from candidates c
    where q.id=c.id
    returning q.id,q.notification_id,q.user_id,q.attempts
  )
  select c.id,c.notification_id,c.user_id,c.attempts,n.title,n.body,n.data
  from claimed c
  join public.notifications n on n.id=c.notification_id;
end;
$$;

create or replace function public.finish_push_delivery_v14(
  p_queue_id uuid,
  p_success boolean,
  p_error text default null,
  p_retry_seconds integer default 300
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_attempts integer;
begin
  if coalesce(auth.role(),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED';
  end if;

  select attempts into v_attempts
  from public.push_delivery_queue
  where id=p_queue_id and status='processing'
  for update;

  if not found then return false; end if;

  if coalesce(p_success,false) then
    update public.push_delivery_queue
    set status='sent',sent_at=now(),last_error=null,updated_at=now()
    where id=p_queue_id;
  elsif v_attempts >= 8 then
    update public.push_delivery_queue
    set status='failed',
        last_error=left(coalesce(p_error,'PUSH_DELIVERY_FAILED'),1000),
        updated_at=now()
    where id=p_queue_id;
  else
    update public.push_delivery_queue
    set status='pending',
        next_attempt_at=now()+make_interval(secs=>greatest(30,least(coalesce(p_retry_seconds,300),21600))),
        last_error=left(coalesce(p_error,'PUSH_DELIVERY_FAILED'),1000),
        updated_at=now()
    where id=p_queue_id;
  end if;
  return true;
end;
$$;

revoke all on function public.claim_push_delivery_batch_v14(integer) from public,anon,authenticated;
revoke all on function public.finish_push_delivery_v14(uuid,boolean,text,integer) from public,anon,authenticated;
grant execute on function public.claim_push_delivery_batch_v14(integer) to service_role;
grant execute on function public.finish_push_delivery_v14(uuid,boolean,text,integer) to service_role;

-- ---------------------------------------------------------------------------
-- Circle occasion reminders. Members explicitly opt in; the owner cannot
-- force notifications on members who have not consented.
-- ---------------------------------------------------------------------------
alter table public.circle_members
  add column if not exists notify_on_owner_occasion boolean not null default false;

-- Reconcile any duplicate legacy scheduled reminders before enforcing uniqueness.
with ranked_reminders as (
  select id,
    row_number() over (
      partition by personal_occasion_id,user_id,offset_minutes
      order by created_at,id
    ) as row_number
  from public.occasion_reminders
  where status='scheduled' and personal_occasion_id is not null
)
update public.occasion_reminders r
set status='cancelled'
from ranked_reminders d
where d.id=r.id and d.row_number>1;

create unique index if not exists idx_occasion_reminders_active_unique_v14
  on public.occasion_reminders(personal_occasion_id,user_id,offset_minutes)
  where status='scheduled';

alter table public.circle_members
  drop constraint if exists circle_members_status_check;
alter table public.circle_members
  add constraint circle_members_status_check
  check (status in ('pending','accepted','declined','blocked'));

create or replace function public.create_circle_v14(p_title text default 'حلقه من')
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 2 and 60 then
    raise exception 'INVALID_CIRCLE_TITLE';
  end if;
  if (select count(*) from public.circles c where c.owner_id=auth.uid()) >= 20 then
    raise exception 'CIRCLE_LIMIT_REACHED';
  end if;
  insert into public.circles(owner_id,title)
  values(auth.uid(),trim(p_title))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.invite_circle_member_v14(
  p_circle_id uuid,
  p_phone text,
  p_relation_label text default null
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_phone text := regexp_replace(trim(coalesce(p_phone,'')),'[^0-9+]','','g');
  v_invitee uuid;
  v_existing_status text;
  v_title text;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if left(v_phone,4)='0098' then
    v_phone := '+' || substring(v_phone from 3);
  elsif left(v_phone,2)='09' then
    v_phone := '+98' || substring(v_phone from 2);
  elsif left(v_phone,2)='98' then
    v_phone := '+' || v_phone;
  end if;
  if v_phone !~ '^[+][0-9]{8,15}$' then raise exception 'INVALID_INVITEE_PHONE'; end if;

  select c.title into v_title from public.circles c
  where c.id=p_circle_id and c.owner_id=auth.uid();
  if not found then raise exception 'CIRCLE_OWNER_REQUIRED'; end if;

  select p.id into v_invitee from public.profiles p
  where regexp_replace(coalesce(p.phone,''),'[^0-9+]','','g')=v_phone
  limit 1;
  if v_invitee is null then raise exception 'INVITEE_PROFILE_NOT_FOUND'; end if;
  if v_invitee=auth.uid() then raise exception 'CANNOT_INVITE_SELF'; end if;

  select cm.status into v_existing_status
  from public.circle_members cm
  where cm.circle_id=p_circle_id and cm.member_user_id=v_invitee;

  if v_existing_status='accepted' then raise exception 'ALREADY_CIRCLE_MEMBER'; end if;
  if v_existing_status='blocked' then raise exception 'MEMBER_BLOCKED'; end if;

  insert into public.circle_members(
    circle_id,member_user_id,relation_label,status,
    notify_on_owner_event_join,notify_on_member_event_join,notify_on_owner_occasion
  ) values (
    p_circle_id,v_invitee,nullif(trim(coalesce(p_relation_label,'')),''),
    'pending',false,false,false
  )
  on conflict(circle_id,member_user_id) do update
    set relation_label=excluded.relation_label,status='pending',
        notify_on_owner_event_join=false,
        notify_on_member_event_join=false,
        notify_on_owner_occasion=false;

  insert into public.notifications(user_id,title,body,data)
  values(
    v_invitee,
    'دعوت به حلقه پاتوق',
    'برای عضویت در حلقه «' || v_title || '» دعوت شده‌ای.',
    jsonb_build_object('type','circle_invite','circle_id',p_circle_id,'owner_id',auth.uid())
  );
  return true;
end;
$$;

create or replace function public.respond_circle_invitation_v14(
  p_circle_id uuid,
  p_accept boolean
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_owner uuid; v_title text;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select c.owner_id,c.title into v_owner,v_title
  from public.circles c
  join public.circle_members cm on cm.circle_id=c.id
  where c.id=p_circle_id and cm.member_user_id=auth.uid() and cm.status='pending'
  for update of cm;
  if not found then raise exception 'PENDING_CIRCLE_INVITATION_NOT_FOUND'; end if;

  update public.circle_members
  set status=case when coalesce(p_accept,false) then 'accepted' else 'declined' end,
      notify_on_owner_occasion=false
  where circle_id=p_circle_id and member_user_id=auth.uid() and status='pending';

  insert into public.notifications(user_id,title,body,data)
  values(
    v_owner,
    case when coalesce(p_accept,false) then 'دعوت حلقه پذیرفته شد' else 'دعوت حلقه رد شد' end,
    'وضعیت دعوت حلقه «' || v_title || '» تغییر کرد.',
    jsonb_build_object('type','circle_invitation_response','circle_id',p_circle_id,'member_id',auth.uid())
  );
  return true;
end;
$$;

create or replace function public.list_circle_members_v14(p_circle_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.circles c where c.id=p_circle_id and c.owner_id=auth.uid()) then
    raise exception 'CIRCLE_OWNER_REQUIRED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id',cm.member_user_id::text,
    'name',coalesce(p.name,'کاربر پاتوق'),
    'relation_label',cm.relation_label,
    'status',cm.status,
    'notify_on_owner_event_join',cm.notify_on_owner_event_join,
    'notify_on_owner_occasion',cm.notify_on_owner_occasion
  ) order by cm.created_at),'[]'::jsonb)
  into v_rows
  from public.circle_members cm
  left join public.profiles p on p.id=cm.member_user_id
  where cm.circle_id=p_circle_id;
  return v_rows;
end;
$$;

revoke all on function public.create_circle_v14(text) from public,anon;
revoke all on function public.invite_circle_member_v14(uuid,text,text) from public,anon;
revoke all on function public.respond_circle_invitation_v14(uuid,boolean) from public,anon;
revoke all on function public.list_circle_members_v14(uuid) from public,anon;
grant execute on function public.create_circle_v14(text) to authenticated;
grant execute on function public.invite_circle_member_v14(uuid,text,text) to authenticated;
grant execute on function public.respond_circle_invitation_v14(uuid,boolean) to authenticated;
grant execute on function public.list_circle_members_v14(uuid) to authenticated;

create or replace function public.list_my_circles_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',c.id::text,
    'title',c.title,
    'member_count',(
      select count(*)::integer from public.circle_members cm
      where cm.circle_id=c.id and cm.status='accepted'
    )
  ) order by c.created_at),'[]'::jsonb)
  into v_rows
  from public.circles c
  where c.owner_id=auth.uid();
  return v_rows;
end;
$$;

create or replace function public.set_circle_occasion_notification_preference_v14(
  p_circle_id uuid,
  p_enabled boolean
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.circle_members cm
  set notify_on_owner_occasion=coalesce(p_enabled,false)
  where cm.circle_id=p_circle_id
    and cm.member_user_id=auth.uid()
    and cm.status='accepted';
  if not found then raise exception 'ACCEPTED_CIRCLE_MEMBERSHIP_REQUIRED'; end if;

  if coalesce(p_enabled,false) then
    insert into public.occasion_reminders(
      personal_occasion_id,user_id,audience_type,offset_minutes,
      delivery_channels,status,scheduled_for
    )
    select p.id,auth.uid(),'circle_member',owner_r.offset_minutes,
      array['in_app','push']::text[],'scheduled',owner_r.scheduled_for
    from public.personal_occasions p
    join public.occasion_reminders owner_r
      on owner_r.personal_occasion_id=p.id
     and owner_r.user_id=p.owner_id
     and owner_r.audience_type='owner'
     and owner_r.status='scheduled'
     and owner_r.scheduled_for > now()
    where p.circle_id=p_circle_id
      and p.visibility='circle'
      and p.notify_audience=true
    on conflict do nothing;
  else
    update public.occasion_reminders r
    set status='cancelled'
    where r.user_id=auth.uid()
      and r.audience_type='circle_member'
      and r.status='scheduled'
      and exists(
        select 1 from public.personal_occasions p
        where p.id=r.personal_occasion_id
          and p.circle_id=p_circle_id
      );
  end if;
  return true;
end;
$$;

revoke all on function public.list_my_circles_v14() from public,anon;
revoke all on function public.set_circle_occasion_notification_preference_v14(uuid,boolean) from public,anon;
grant execute on function public.list_my_circles_v14() to authenticated;
grant execute on function public.set_circle_occasion_notification_preference_v14(uuid,boolean) to authenticated;

create or replace function public.list_my_circle_memberships_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'circle_id',c.id::text,
    'circle_title',c.title,
    'owner_id',c.owner_id::text,
    'owner_name',coalesce(p.name,'کاربر پاتوق'),
    'relation_label',cm.relation_label,
    'status',cm.status,
    'notify_on_owner_occasion',cm.notify_on_owner_occasion
  ) order by c.title),'[]'::jsonb)
  into v_rows
  from public.circle_members cm
  join public.circles c on c.id=cm.circle_id
  left join public.profiles p on p.id=c.owner_id
  where cm.member_user_id=auth.uid() and cm.status in ('pending','accepted');
  return v_rows;
end;
$$;
revoke all on function public.list_my_circle_memberships_v14() from public,anon;
grant execute on function public.list_my_circle_memberships_v14() to authenticated;

create or replace function public.list_sports_seasonal_events_v14(
  p_from timestamptz default now(),
  p_to timestamptz default now() + interval '400 days'
) returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_to <= p_from or p_to > p_from + interval '5 years' then
    raise exception 'INVALID_SPORTS_CALENDAR_RANGE';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',e.id::text,
    'title',e.title,
    'event_type',e.event_type,
    'starts_at',e.starts_at,
    'ends_at',e.ends_at,
    'geography',e.geography,
    'participants',e.participants,
    'status',e.status,
    'metadata',e.metadata,
    'source_title',s.title,
    'source_provider',s.provider_name
  ) order by e.starts_at nulls last,e.title),'[]'::jsonb)
  into v_rows
  from public.sports_seasonal_events e
  left join public.calendar_sources s on s.id=e.source_id
  where (e.starts_at is null or e.starts_at between p_from and p_to)
    and (s.enabled is null or s.enabled=true);
  return v_rows;
end;
$$;
revoke all on function public.list_sports_seasonal_events_v14(timestamptz,timestamptz) from public,anon;
grant execute on function public.list_sports_seasonal_events_v14(timestamptz,timestamptz) to authenticated;

create or replace function public.list_personal_occasions_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.event_date,x.created_at desc),'[]'::jsonb)
  into v_rows
  from (
    select p.id::text as id,p.title,p.occasion_type,p.event_date::text as event_date,
      p.calendar_system,p.repeats_yearly,p.visibility,p.suggest_events,
      p.notify_audience,p.circle_id::text as circle_id,p.created_at,
      coalesce((
        select jsonb_agg(r.offset_minutes order by r.offset_minutes desc)
        from public.occasion_reminders r
        where r.personal_occasion_id=p.id and r.user_id=auth.uid()
          and r.status <> 'cancelled'
      ),'[]'::jsonb) as reminder_offsets
    from public.personal_occasions p
    where p.owner_id=auth.uid()
  ) x;
  return v_rows;
end;
$$;
revoke all on function public.list_personal_occasions_v14() from public,anon;
grant execute on function public.list_personal_occasions_v14() to authenticated;

drop function if exists public.create_personal_occasion_v14(text,text,date,text,boolean,boolean,boolean,int[]);

create or replace function public.create_personal_occasion_v14(
  p_title text,
  p_occasion_type text,
  p_event_date date,
  p_visibility text default 'private',
  p_repeats_yearly boolean default true,
  p_suggest_events boolean default true,
  p_notify_audience boolean default false,
  p_reminder_offsets int[] default array[43200,10080,4320,0],
  p_circle_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid;
  v_next_date date;
  v_offset integer;
  v_visibility text := coalesce(p_visibility,'private');
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 2 and 120 then
    raise exception 'INVALID_OCCASION_TITLE';
  end if;
  if char_length(trim(coalesce(p_occasion_type,''))) not between 2 and 80 then
    raise exception 'INVALID_OCCASION_TYPE';
  end if;
  if p_event_date is null then raise exception 'OCCASION_DATE_REQUIRED'; end if;
  if v_visibility not in ('private','circle') then
    raise exception 'OCCASION_VISIBILITY_NOT_SUPPORTED';
  end if;
  if v_visibility='private' and (p_circle_id is not null or coalesce(p_notify_audience,false)) then
    raise exception 'PRIVATE_OCCASION_CANNOT_NOTIFY_CIRCLE';
  end if;
  if v_visibility='circle' and not exists(
    select 1 from public.circles c where c.id=p_circle_id and c.owner_id=auth.uid()
  ) then
    raise exception 'OWNED_CIRCLE_REQUIRED';
  end if;
  if coalesce(array_length(p_reminder_offsets,1),0) > 8 then
    raise exception 'TOO_MANY_REMINDERS';
  end if;

  insert into public.personal_occasions(
    owner_id,title,occasion_type,event_date,calendar_system,repeats_yearly,
    visibility,suggest_events,notify_audience,circle_id
  ) values (
    auth.uid(),trim(p_title),trim(p_occasion_type),p_event_date,'gregorian',
    coalesce(p_repeats_yearly,true),v_visibility,
    coalesce(p_suggest_events,true),coalesce(p_notify_audience,false),
    case when v_visibility='circle' then p_circle_id else null end
  ) returning id into v_id;

  v_next_date := public._next_personal_occasion_date_v14(
    p_event_date,coalesce(p_repeats_yearly,true)
  );

  foreach v_offset in array coalesce(p_reminder_offsets,array[43200,10080,4320,0]) loop
    if v_offset < 0 or v_offset > 525600 then
      raise exception 'INVALID_REMINDER_OFFSET';
    end if;
    insert into public.occasion_reminders(
      personal_occasion_id,user_id,audience_type,offset_minutes,
      delivery_channels,status,scheduled_for
    ) values (
      v_id,auth.uid(),'owner',v_offset,array['in_app','push']::text[],'scheduled',
      ((v_next_date::timestamp + time '09:00') at time zone 'Asia/Tehran')
        - make_interval(mins => v_offset)
    );

    if v_visibility='circle' and coalesce(p_notify_audience,false) then
      insert into public.occasion_reminders(
        personal_occasion_id,user_id,audience_type,offset_minutes,
        delivery_channels,status,scheduled_for
      )
      select v_id,cm.member_user_id,'circle_member',v_offset,
        array['in_app','push']::text[],'scheduled',
        ((v_next_date::timestamp + time '09:00') at time zone 'Asia/Tehran')
          - make_interval(mins => v_offset)
      from public.circle_members cm
      where cm.circle_id=p_circle_id
        and cm.status='accepted'
        and cm.notify_on_owner_occasion=true
      on conflict do nothing;
    end if;
  end loop;
  return v_id;
end;
$$;

revoke all on function public.create_personal_occasion_v14(text,text,date,text,boolean,boolean,boolean,int[],uuid) from public,anon;
grant execute on function public.create_personal_occasion_v14(text,text,date,text,boolean,boolean,boolean,int[],uuid) to authenticated;

create or replace function public.schedule_personal_occasion_reminders_v14(
  p_personal_occasion_id uuid,
  p_reminder_offsets int[] default array[43200,10080,4320,0]
) returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_occasion public.personal_occasions%rowtype;
  v_next_date date;
  v_offset integer;
  v_count integer := 0;
  v_inserted integer := 0;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_occasion from public.personal_occasions
  where id=p_personal_occasion_id and owner_id=auth.uid()
  for update;
  if not found then raise exception 'OCCASION_NOT_FOUND_OR_FORBIDDEN'; end if;
  if coalesce(array_length(p_reminder_offsets,1),0) > 8 then
    raise exception 'TOO_MANY_REMINDERS';
  end if;

  update public.occasion_reminders
  set status='cancelled'
  where personal_occasion_id=p_personal_occasion_id and status='scheduled';

  v_next_date := public._next_personal_occasion_date_v14(
    v_occasion.event_date,v_occasion.repeats_yearly
  );
  foreach v_offset in array coalesce(p_reminder_offsets,array[43200,10080,4320,0]) loop
    if v_offset < 0 or v_offset > 525600 then
      raise exception 'INVALID_REMINDER_OFFSET';
    end if;

    insert into public.occasion_reminders(
      personal_occasion_id,user_id,audience_type,offset_minutes,
      delivery_channels,status,scheduled_for
    ) values (
      p_personal_occasion_id,auth.uid(),'owner',v_offset,
      array['in_app','push']::text[],'scheduled',
      ((v_next_date::timestamp + time '09:00') at time zone 'Asia/Tehran')
        - make_interval(mins => v_offset)
    );
    v_count := v_count + 1;

    if v_occasion.visibility='circle'
      and v_occasion.notify_audience
      and v_occasion.circle_id is not null then
      insert into public.occasion_reminders(
        personal_occasion_id,user_id,audience_type,offset_minutes,
        delivery_channels,status,scheduled_for
      )
      select p_personal_occasion_id,cm.member_user_id,'circle_member',v_offset,
        array['in_app','push']::text[],'scheduled',
        ((v_next_date::timestamp + time '09:00') at time zone 'Asia/Tehran')
          - make_interval(mins => v_offset)
      from public.circle_members cm
      where cm.circle_id=v_occasion.circle_id
        and cm.status='accepted'
        and cm.notify_on_owner_occasion=true
      on conflict do nothing;
      get diagnostics v_inserted = row_count;
      v_count := v_count + v_inserted;
    end if;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.schedule_personal_occasion_reminders_v14(uuid,int[]) from public,anon;
grant execute on function public.schedule_personal_occasion_reminders_v14(uuid,int[]) to authenticated;

create or replace function public.process_due_occasion_reminders_v14(
  p_limit integer default 200
) returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  if coalesce(auth.role(),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED';
  end if;

  for v_row in
    select r.id,r.user_id,r.personal_occasion_id,r.offset_minutes,
      p.title,p.event_date,r.audience_type
    from public.occasion_reminders r
    join public.personal_occasions p on p.id=r.personal_occasion_id
    where r.status='scheduled' and r.scheduled_for <= now()
    order by r.scheduled_for
    limit greatest(1,least(coalesce(p_limit,200),1000))
    for update of r skip locked
  loop
    insert into public.notifications(user_id,title,body,data)
    values (
      v_row.user_id,
      'یادآور مناسبت',
      'زمان مناسبت «' || v_row.title || '» نزدیک است.',
      jsonb_build_object(
        'type','personal_occasion_reminder',
        'occasion_id',v_row.personal_occasion_id,
        'reminder_id',v_row.id,
        'event_date',v_row.event_date,
        'audience_type',v_row.audience_type
      )
    );
    update public.occasion_reminders
    set status='sent',sent_at=now()
    where id=v_row.id and status='scheduled';
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.process_due_occasion_reminders_v14(integer)
  from public,anon,authenticated;
grant execute on function public.process_due_occasion_reminders_v14(integer)
  to service_role;

-- ---------------------------------------------------------------------------
-- Calendar feed metadata and source management. Feed secrets stay in Edge
-- Function secrets, never in the database or mobile app.
-- ---------------------------------------------------------------------------
alter table public.calendar_sources
  add column if not exists feed_provider text not null default 'manual',
  add column if not exists feed_url text,
  add column if not exists feed_config jsonb not null default '{}'::jsonb,
  add column if not exists feed_enabled boolean not null default false,
  add column if not exists sync_interval_minutes integer not null default 1440,
  add column if not exists last_sync_status text not null default 'never',
  add column if not exists last_sync_error text,
  add column if not exists last_sync_count integer not null default 0;

alter table public.calendar_sources
  drop constraint if exists calendar_sources_feed_provider_v14_check;
alter table public.calendar_sources
  add constraint calendar_sources_feed_provider_v14_check
  check (feed_provider in ('manual','nager_date_v4','timestamp_ir','aladhan_hijri','ics'));

alter table public.calendar_sources
  drop constraint if exists calendar_sources_sync_interval_v14_check;
alter table public.calendar_sources
  add constraint calendar_sources_sync_interval_v14_check
  check (sync_interval_minutes between 15 and 10080);

create table if not exists public.calendar_feed_sync_runs_v14 (
  id uuid primary key default gen_random_uuid(),
  source_id uuid references public.calendar_sources(id) on delete set null,
  provider text not null,
  status text not null check (status in ('running','success','partial','failed')),
  records_count integer not null default 0,
  error_message text,
  started_at timestamptz not null default now(),
  completed_at timestamptz
);

alter table public.calendar_feed_sync_runs_v14 enable row level security;
revoke all on public.calendar_feed_sync_runs_v14 from public,anon,authenticated;
grant all on public.calendar_feed_sync_runs_v14 to service_role;

create or replace function public.list_calendar_sources_v14()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id::text,
    'source_key',s.source_key,
    'title',s.title,
    'source_type',s.source_type,
    'provider_name',s.provider_name,
    'source_version',s.source_version,
    'enabled',s.enabled,
    'feed_provider',s.feed_provider,
    'feed_url',s.feed_url,
    'feed_config',s.feed_config,
    'feed_enabled',s.feed_enabled,
    'sync_interval_minutes',s.sync_interval_minutes,
    'last_synced_at',s.last_synced_at,
    'last_sync_status',s.last_sync_status,
    'last_sync_error',s.last_sync_error,
    'last_sync_count',s.last_sync_count
  ) order by s.title),'[]'::jsonb)
  into v_rows
  from public.calendar_sources s;
  return v_rows;
end;
$$;

create or replace function public.upsert_calendar_source_v14(
  p_source_key text,
  p_title text,
  p_source_type text,
  p_provider_name text,
  p_feed_provider text,
  p_feed_url text default null,
  p_feed_config jsonb default '{}'::jsonb,
  p_feed_enabled boolean default false,
  p_sync_interval_minutes integer default 1440
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid;
  v_provider text := lower(trim(coalesce(p_feed_provider,'manual')));
  v_url text := nullif(trim(coalesce(p_feed_url,'')),'');
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if trim(coalesce(p_source_key,'')) !~ '^[a-z0-9][a-z0-9_-]{1,63}$' then
    raise exception 'INVALID_SOURCE_KEY';
  end if;
  if char_length(trim(coalesce(p_title,''))) not between 2 and 120 then
    raise exception 'INVALID_SOURCE_TITLE';
  end if;
  if p_source_type not in ('official','religious','heritage','global','sports','seasonal','manual','organization') then
    raise exception 'INVALID_SOURCE_TYPE';
  end if;
  if v_provider not in ('manual','nager_date_v4','timestamp_ir','aladhan_hijri','ics') then
    raise exception 'INVALID_FEED_PROVIDER';
  end if;
  if p_source_type='official' and v_provider not in ('manual','ics') then
    raise exception 'OFFICIAL_SOURCE_REQUIRES_VERIFIED_MANUAL_OR_ICS';
  end if;
  if p_source_type in ('sports','seasonal') and v_provider not in ('manual','ics') then
    raise exception 'SPORTS_SEASONAL_FEED_REQUIRES_ICS_OR_MANUAL';
  end if;
  if v_provider='nager_date_v4'
    and upper(coalesce(p_feed_config->>'country_code','')) !~ '^[A-Z]{2}$' then
    raise exception 'NAGER_COUNTRY_CODE_REQUIRED';
  end if;
  if v_provider='ics' and (v_url is null or left(v_url,8)<>'https://') then
    raise exception 'HTTPS_ICS_URL_REQUIRED';
  end if;
  if coalesce(p_sync_interval_minutes,1440) not between 15 and 10080 then
    raise exception 'INVALID_SYNC_INTERVAL';
  end if;

  insert into public.calendar_sources(
    source_key,title,source_type,provider_name,feed_provider,feed_url,
    feed_config,feed_enabled,sync_interval_minutes,enabled
  ) values (
    lower(trim(p_source_key)),trim(p_title),p_source_type,
    nullif(trim(coalesce(p_provider_name,'')),''),
    v_provider,v_url,coalesce(p_feed_config,'{}'::jsonb),
    coalesce(p_feed_enabled,false),coalesce(p_sync_interval_minutes,1440),
    true
  )
  on conflict(source_key) do update
    set title=excluded.title,
        source_type=excluded.source_type,
        provider_name=excluded.provider_name,
        feed_provider=excluded.feed_provider,
        feed_url=excluded.feed_url,
        feed_config=excluded.feed_config,
        feed_enabled=excluded.feed_enabled,
        sync_interval_minutes=excluded.sync_interval_minutes,
        enabled=true
  returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.list_calendar_sources_v14() from public,anon;
revoke all on function public.upsert_calendar_source_v14(text,text,text,text,text,text,jsonb,boolean,integer) from public,anon;
grant execute on function public.list_calendar_sources_v14() to authenticated;
grant execute on function public.upsert_calendar_source_v14(text,text,text,text,text,text,jsonb,boolean,integer) to authenticated;

commit;
