-- Patogh V14: server-backed memories, private events and invitations.
-- Additive, fail-closed RPC layer. Apply after 20261214150000 on Staging.
begin;

-- ---------------------------------------------------------------------------
-- Tighten direct table writes. Mutations go through ownership-aware RPCs.
-- ---------------------------------------------------------------------------
alter table public.event_memories
  add column if not exists media_asset_id uuid references public.media_assets(id) on delete set null,
  add column if not exists circle_id uuid references public.circles(id) on delete set null;

revoke insert, update, delete on public.event_memories from anon, authenticated;
revoke insert, update, delete on public.private_event_details from anon, authenticated;
revoke insert, update, delete on public.event_invitations from anon, authenticated;

drop policy if exists invitation_related_update on public.event_invitations;
drop policy if exists invitation_host_insert on public.event_invitations;

create or replace function public.normalize_phone_v14(p_phone text)
returns text
language plpgsql
immutable
set search_path = pg_catalog, public
as $$
declare v text := regexp_replace(trim(coalesce(p_phone,'')),'[^0-9+]','','g');
begin
  if left(v,4)='0098' then v := '+' || substring(v from 3);
  elsif left(v,2)='09' then v := '+98' || substring(v from 2);
  elsif left(v,2)='98' then v := '+' || v;
  end if;
  return nullif(v,'');
end;
$$;
revoke all on function public.normalize_phone_v14(text) from public,anon,authenticated;

-- Link pending phone invitations to a profile after registration/phone update.
create or replace function public.link_pending_phone_invitations_v14()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_phone text := public.normalize_phone_v14(new.phone);
begin
  if v_phone is null then return new; end if;
  update public.event_invitations
  set invitee_user_id=new.id,delivery_channel='patogh'
  where invitee_user_id is null
    and status='invited'
    and public.normalize_phone_v14(invitee_phone)=v_phone;
  return new;
end;
$$;
revoke all on function public.link_pending_phone_invitations_v14() from public,anon,authenticated;
drop trigger if exists trg_link_pending_phone_invitations_v14 on public.profiles;
create trigger trg_link_pending_phone_invitations_v14
after insert or update of phone on public.profiles
for each row execute function public.link_pending_phone_invitations_v14();

-- ---------------------------------------------------------------------------
-- Private events and invitations.
-- ---------------------------------------------------------------------------
create or replace function public.create_private_event_v14(
  p_title text,
  p_event_type text,
  p_date_label text,
  p_location_label text,
  p_invitation_message text default null,
  p_allow_plus_one boolean default false,
  p_plus_one_limit integer default 0,
  p_host_covers_hosting_cost boolean default true
) returns text
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_event_id text := gen_random_uuid()::text;
  v_title text := trim(coalesce(p_title,''));
  v_type text := trim(coalesce(p_event_type,''));
  v_date text := trim(coalesce(p_date_label,''));
  v_location text := trim(coalesce(p_location_label,''));
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_title) not between 2 and 120 then raise exception 'INVALID_EVENT_TITLE'; end if;
  if char_length(v_type) not between 2 and 80 then raise exception 'INVALID_EVENT_TYPE'; end if;
  if char_length(v_date) > 160 or char_length(v_location) > 500 then
    raise exception 'PRIVATE_EVENT_FIELD_TOO_LONG';
  end if;
  if coalesce(p_plus_one_limit,0) < 0 or coalesce(p_plus_one_limit,0) > 10 then
    raise exception 'INVALID_PLUS_ONE_LIMIT';
  end if;
  if not coalesce(p_allow_plus_one,false) and coalesce(p_plus_one_limit,0) > 0 then
    raise exception 'PLUS_ONE_NOT_ENABLED_FOR_EVENT';
  end if;

  insert into public.patogh_events(
    id,host_id,category_id,title,subtitle,date_label,time_label,area,
    exact_location_note,price,capacity,reserved_count,description,published,event_mode,
    anniversary_enabled,default_memory_retention_days,guestbook_enabled
  ) values (
    v_event_id,auth.uid(),'private',v_title,v_type,v_date,'','خصوصی',
    v_location,0,500,0,coalesce(p_invitation_message,''),false,'private_family',
    true,365,true
  );

  insert into public.private_event_details(
    event_id,host_user_id,ceremony_type,invitation_title,invitation_message,
    allow_plus_one,plus_one_limit,host_covers_hosting_cost,
    exact_address_visible_to_confirmed_only
  ) values (
    v_event_id,auth.uid(),v_type,v_title,
    nullif(trim(coalesce(p_invitation_message,'')),''),
    coalesce(p_allow_plus_one,false),
    case when coalesce(p_allow_plus_one,false) then coalesce(p_plus_one_limit,0) else 0 end,
    coalesce(p_host_covers_hosting_cost,true),true
  );

  insert into public.memory_capsules(event_id,created_by,anniversary_enabled)
  values(v_event_id,auth.uid(),true)
  on conflict(event_id) do nothing;
  return v_event_id;
end;
$$;

create or replace function public.list_private_events_v14()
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
    'id',e.id,
    'title',e.title,
    'event_type',d.ceremony_type,
    'date_label',e.date_label,
    'location_label',case
      when e.host_id=auth.uid() or exists(
        select 1 from public.event_invitations i
        where i.event_id=e.id and i.invitee_user_id=auth.uid() and i.status='accepted'
      ) then e.exact_location_note
      else 'آدرس پس از پذیرش دعوت نمایش داده می‌شود'
    end,
    'privacy_mode','دعوتی',
    'host_covers_hosting_cost',d.host_covers_hosting_cost,
    'allow_plus_one',d.allow_plus_one,
    'plus_one_limit',d.plus_one_limit,
    'invited_count',(
      select count(*)::integer from public.event_invitations i
      where i.event_id=e.id and i.status not in ('revoked','expired')
    ),
    'accepted_count',(
      select count(*)::integer from public.event_invitations i
      where i.event_id=e.id and i.status='accepted'
    ),
    'is_host',e.host_id=auth.uid(),
    'invitation_status',(
      select i.status from public.event_invitations i
      where i.event_id=e.id and i.invitee_user_id=auth.uid()
        and i.status in ('invited','accepted','maybe')
        and (i.expires_at is null or i.expires_at>now())
      order by i.created_at desc limit 1
    )
  ) order by e.created_at desc),'[]'::jsonb)
  into v_rows
  from public.patogh_events e
  join public.private_event_details d on d.event_id=e.id
  where e.host_id=auth.uid()
     or exists(
       select 1 from public.event_invitations i
       where i.event_id=e.id and i.invitee_user_id=auth.uid()
         and i.status in ('invited','accepted','maybe')
         and (i.expires_at is null or i.expires_at>now())
     );
  return v_rows;
end;
$$;

create or replace function public.list_event_invitations_v14()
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
    'id',i.id::text,
    'event_id',i.event_id,
    'event_title',e.title,
    'invitee',case
      when i.invitee_user_id=auth.uid() then 'دعوت برای من'
      when i.invitee_user_id is not null then coalesce(p.name,'کاربر پاتوق')
      else coalesce(i.invitee_phone,i.invitee_username,'مهمان')
    end,
    'delivery_channel',i.delivery_channel,
    'status',i.status,
    'plus_one_limit',i.plus_one_limit,
    'plus_one_count',i.plus_one_count,
    'is_invitee',i.invitee_user_id=auth.uid()
  ) order by i.created_at desc),'[]'::jsonb)
  into v_rows
  from public.event_invitations i
  join public.patogh_events e on e.id=i.event_id
  left join public.profiles p on p.id=i.invitee_user_id
  where i.inviter_id=auth.uid() or i.invitee_user_id=auth.uid();
  return v_rows;
end;
$$;

create or replace function public.invite_private_event_guest_v14(
  p_event_id text,
  p_phone text,
  p_plus_one_limit integer default 0
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_phone text := public.normalize_phone_v14(p_phone);
  v_invitee uuid;
  v_details public.private_event_details%rowtype;
  v_invitation public.event_invitations%rowtype;
  v_capacity integer;
  v_invited_count integer;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_phone is null or v_phone !~ '^[+][0-9]{8,15}$' then raise exception 'INVALID_INVITEE_PHONE'; end if;
  if coalesce(p_plus_one_limit,0) < 0 or coalesce(p_plus_one_limit,0) > 10 then raise exception 'INVALID_PLUS_ONE_LIMIT';
  end if;
  select * into v_details from public.private_event_details d
  where d.event_id=p_event_id and d.host_user_id=auth.uid()
  for update;
  if not found then raise exception 'PRIVATE_EVENT_HOST_REQUIRED'; end if;
  if p_plus_one_limit > 0 and not v_details.allow_plus_one then
    raise exception 'PLUS_ONE_NOT_ENABLED_FOR_EVENT';
  end if;
  if p_plus_one_limit > coalesce(v_details.plus_one_limit,0) then
    raise exception 'PLUS_ONE_LIMIT_EXCEEDS_EVENT_POLICY';
  end if;

  select p.id into v_invitee from public.profiles p
  where public.normalize_phone_v14(p.phone)=v_phone
  limit 1;
  if v_invitee is null then raise exception 'INVITEE_PROFILE_NOT_FOUND'; end if;

  select * into v_invitation from public.event_invitations i
  where i.event_id=p_event_id and i.invitee_user_id=v_invitee
    and i.status in ('invited','accepted','maybe')
    and (i.expires_at is null or i.expires_at>now())
  order by i.created_at desc limit 1 for update;
  if found then
    return jsonb_build_object(
      'id',v_invitation.id,
      'invitation_token',v_invitation.invitation_token,
      'delivery_channel',v_invitation.delivery_channel,
      'invitee_user_id',v_invitation.invitee_user_id,
      'status','already_invited'
    );
  end if;

  select e.capacity into v_capacity from public.patogh_events e where e.id=p_event_id;
  select coalesce(sum(
    case when i.status='accepted' then 1+coalesce(i.plus_one_count,0)
         else 1+coalesce(i.plus_one_limit,0) end
  ),0)::integer into v_invited_count
  from public.event_invitations i
  where i.event_id=p_event_id and i.status in ('invited','accepted','maybe');
  if v_invited_count + 1 + coalesce(p_plus_one_limit,0) > coalesce(v_capacity,0) then
    raise exception 'PRIVATE_EVENT_CAPACITY_REACHED';
  end if;

  insert into public.event_invitations(
    event_id,inviter_id,invitee_user_id,invitee_phone,delivery_channel,
    status,plus_one_limit,expires_at
  ) values (
    p_event_id,auth.uid(),v_invitee,v_phone,
    'patogh',
    'invited',coalesce(p_plus_one_limit,0),null
  ) returning * into v_invitation;

  if v_invitee is not null then
    insert into public.notifications(user_id,title,body,data)
    select v_invitee,'دعوت به مراسم خصوصی',
      'برای حضور در مراسم «' || e.title || '» دعوت شده‌ای.',
      jsonb_build_object('type','private_event_invitation','event_id',p_event_id,'invitation_id',v_invitation.id)
    from public.patogh_events e where e.id=p_event_id;
  end if;

  return jsonb_build_object(
    'id',v_invitation.id,
    'invitation_token',v_invitation.invitation_token,
    'delivery_channel',v_invitation.delivery_channel,
    'invitee_user_id',v_invitation.invitee_user_id
  );
end;
$$;

create or replace function public.invite_private_event_circle_v14(
  p_event_id text,
  p_circle_id uuid,
  p_plus_one_limit integer default 0
) returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_details public.private_event_details%rowtype;
  v_circle public.circles%rowtype;
  v_member record;
  v_invitation_id uuid;
  v_count integer := 0;
  v_title text;
  v_capacity integer;
  v_reserved_count integer;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if coalesce(p_plus_one_limit,0) < 0 or coalesce(p_plus_one_limit,0) > 10 then
    raise exception 'INVALID_PLUS_ONE_LIMIT';
  end if;
  select * into v_details from public.private_event_details d
  where d.event_id=p_event_id and d.host_user_id=auth.uid()
  for update;
  if not found then raise exception 'PRIVATE_EVENT_HOST_REQUIRED'; end if;
  if p_plus_one_limit > 0 and not v_details.allow_plus_one then
    raise exception 'PLUS_ONE_NOT_ENABLED_FOR_EVENT';
  end if;
  if p_plus_one_limit > coalesce(v_details.plus_one_limit,0) then
    raise exception 'PLUS_ONE_LIMIT_EXCEEDS_EVENT_POLICY';
  end if;
  select * into v_circle from public.circles c
  where c.id=p_circle_id and c.owner_id=auth.uid();
  if not found then raise exception 'CIRCLE_OWNER_REQUIRED'; end if;
  select e.title,e.capacity into v_title,v_capacity
  from public.patogh_events e where e.id=p_event_id;
  if v_title is null then raise exception 'PRIVATE_EVENT_NOT_FOUND'; end if;
  select coalesce(sum(
    case when i.status='accepted' then 1+coalesce(i.plus_one_count,0)
         else 1+coalesce(i.plus_one_limit,0) end
  ),0)::integer into v_reserved_count
  from public.event_invitations i
  where i.event_id=p_event_id and i.status in ('invited','accepted','maybe');

  for v_member in
    select cm.member_user_id
    from public.circle_members cm
    where cm.circle_id=p_circle_id and cm.status='accepted'
      and cm.member_user_id<>auth.uid()
      and not exists (
        select 1 from public.event_invitations existing
        where existing.event_id=p_event_id
          and existing.invitee_user_id=cm.member_user_id
          and existing.status in ('invited','accepted','maybe')
          and (existing.expires_at is null or existing.expires_at>now())
      )
  loop
    if v_reserved_count + 1 + coalesce(p_plus_one_limit,0) > coalesce(v_capacity,0) then
      raise exception 'PRIVATE_EVENT_CAPACITY_REACHED';
    end if;
    insert into public.event_invitations(
      event_id,inviter_id,invitee_user_id,delivery_channel,status,
      plus_one_limit,expires_at
    ) values (
      p_event_id,auth.uid(),v_member.member_user_id,'circle','invited',
      coalesce(p_plus_one_limit,0),null
    ) returning id into v_invitation_id;

    insert into public.notifications(user_id,title,body,data)
    values(
      v_member.member_user_id,
      'دعوت به مراسم خصوصی',
      'برای حضور در مراسم «' || v_title || '» از طرف حلقه «' || v_circle.title || '» دعوت شده‌ای.',
      jsonb_build_object(
        'type','private_event_invitation',
        'event_id',p_event_id,
        'invitation_id',v_invitation_id
      )
    );
    v_count := v_count + 1;
    v_reserved_count := v_reserved_count + 1 + coalesce(p_plus_one_limit,0);
  end loop;
  return v_count;
end;
$$;

create or replace function public.respond_private_event_invitation_v14(
  p_invitation_id uuid,
  p_status text,
  p_plus_one_count integer default 0
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare v_row public.event_invitations%rowtype;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_status not in ('accepted','declined','maybe') then raise exception 'INVALID_RSVP_STATUS'; end if;
  select * into v_row from public.event_invitations
  where id=p_invitation_id and invitee_user_id=auth.uid()
    and status in ('invited','maybe') and (expires_at is null or expires_at>now())
  for update;
  if not found then raise exception 'INVITATION_NOT_FOUND_OR_EXPIRED'; end if;
  if coalesce(p_plus_one_count,0) < 0 or coalesce(p_plus_one_count,0) > v_row.plus_one_limit then
    raise exception 'PLUS_ONE_LIMIT_EXCEEDED';
  end if;
  if p_status='declined' and coalesce(p_plus_one_count,0) <> 0 then
    raise exception 'DECLINED_INVITATION_CANNOT_HAVE_PLUS_ONES';
  end if;
  update public.event_invitations
  set status=p_status,plus_one_count=coalesce(p_plus_one_count,0),responded_at=now()
  where id=p_invitation_id;
  insert into public.notifications(user_id,title,body,data)
  values(
    v_row.inviter_id,'پاسخ دعوت‌نامه',
    case p_status when 'accepted' then 'دعوت مراسم پذیرفته شد.'
      when 'declined' then 'دعوت مراسم رد شد.' else 'پاسخ شاید برای دعوت ثبت شد.' end,
    jsonb_build_object('type','private_event_rsvp','event_id',v_row.event_id,'invitation_id',v_row.id)
  );
  return true;
end;
$$;

create or replace function public.revoke_event_invitation_v14(p_invitation_id uuid)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.event_invitations i
  set status='revoked'
  where i.id=p_invitation_id and i.status='invited'
    and exists(
      select 1 from public.private_event_details d
      where d.event_id=i.event_id and d.host_user_id=auth.uid()
    );
  if not found then raise exception 'INVITATION_NOT_FOUND_OR_FORBIDDEN'; end if;
  return true;
end;
$$;

revoke all on function public.create_private_event_v14(text,text,text,text,text,boolean,integer,boolean) from public,anon;
revoke all on function public.list_private_events_v14() from public,anon;
revoke all on function public.list_event_invitations_v14() from public,anon;
revoke all on function public.invite_private_event_guest_v14(text,text,integer) from public,anon;
revoke all on function public.invite_private_event_circle_v14(text,uuid,integer) from public,anon;
revoke all on function public.respond_private_event_invitation_v14(uuid,text,integer) from public,anon;
revoke all on function public.revoke_event_invitation_v14(uuid) from public,anon;
grant execute on function public.create_private_event_v14(text,text,text,text,text,boolean,integer,boolean) to authenticated;
grant execute on function public.list_private_events_v14() to authenticated;
grant execute on function public.list_event_invitations_v14() to authenticated;
grant execute on function public.invite_private_event_guest_v14(text,text,integer) to authenticated;
grant execute on function public.invite_private_event_circle_v14(text,uuid,integer) to authenticated;
grant execute on function public.respond_private_event_invitation_v14(uuid,text,integer) to authenticated;
grant execute on function public.revoke_event_invitation_v14(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Event memories and capsules.
-- ---------------------------------------------------------------------------
create or replace function public.list_memory_capsules_v14()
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
    'event_id',e.id,
    'event_title',e.title,
    'event_date_label',e.date_label,
    'event_type',e.category_id,
    'participant_count',case when e.host_id=auth.uid()
      or exists(select 1 from public.reservations r where r.event_id=e.id
        and r.user_id=auth.uid() and r.status in ('reserved','confirmed'))
      or exists(select 1 from public.event_invitations i where i.event_id=e.id
        and i.invitee_user_id=auth.uid() and i.status='accepted')
      then
        (select count(*)::integer from public.reservations r
         where r.event_id=e.id and r.status in ('reserved','confirmed'))
        +
        (select count(*)::integer from public.event_invitations i
         where i.event_id=e.id and i.status='accepted')
      else 0 end,
    'memory_count',(
      select count(*)::integer
      from public.event_memories m
      where m.event_id=e.id
        and (m.moderation_status='visible' or m.author_id=auth.uid() or public.is_admin())
        and (m.retention_until is null or m.retention_until>now()
          or (m.author_id=auth.uid() and m.keep_personal_copy=true))
        and (
          m.author_id=auth.uid()
          or public.is_admin()
          or (m.visibility='public_timeline' and m.moderation_status='visible')
          or (m.visibility='event_members' and (
            e.host_id=auth.uid()
            or exists(select 1 from public.reservations r where r.event_id=m.event_id
              and r.user_id=auth.uid() and r.status in ('reserved','confirmed'))
            or exists(select 1 from public.event_invitations i where i.event_id=m.event_id
              and i.invitee_user_id=auth.uid() and i.status='accepted')
          ))
          or (m.visibility='circle' and exists(
            select 1 from public.circle_members cm
            where cm.circle_id=m.circle_id and cm.member_user_id=auth.uid()
              and cm.status='accepted'
          ))
          or exists(select 1 from public.memory_access_grants g
            where g.memory_id=m.id and g.grantee_user_id=auth.uid())
        )
    ),
    'anniversary_enabled',coalesce(mc.anniversary_enabled,e.anniversary_enabled,false),
    'next_anniversary_label',e.date_label
  ) order by e.created_at desc),'[]'::jsonb)
  into v_rows
  from public.patogh_events e
  left join public.memory_capsules mc on mc.event_id=e.id
  where e.host_id=auth.uid()
    or exists(
      select 1 from public.reservations r
      where r.event_id=e.id and r.user_id=auth.uid()
        and r.status in ('reserved','confirmed')
    )
    or exists(
      select 1 from public.event_invitations i
      where i.event_id=e.id and i.invitee_user_id=auth.uid()
        and i.status='accepted'
    )
    or exists(
      select 1
      from public.event_memories m
      join public.circle_members cm on cm.circle_id=m.circle_id
      where m.event_id=e.id and m.visibility='circle'
        and cm.member_user_id=auth.uid() and cm.status='accepted'
        and (m.moderation_status='visible' or m.author_id=auth.uid() or public.is_admin())
        and (m.retention_until is null or m.retention_until>now())
    );
  return v_rows;
end;
$$;

create or replace function public.list_event_memories_v14(p_event_id text)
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
    'id',m.id::text,
    'event_id',m.event_id,
    'event_title',e.title,
    'author',coalesce(p.name,'کاربر پاتوق'),
    'caption',coalesce(m.body,''),
    'memory_type',m.memory_type,
    'visibility',m.visibility,
    'retention_days',case when m.retention_until is null then 0
      else greatest(0,ceil(extract(epoch from (m.retention_until-now()))/86400)::integer) end,
    'verified_attendance',m.verified_attendance,
    'shared_to_timeline',m.shared_to_timeline,
    'moderation_status',m.moderation_status,
    'media_asset_id',m.media_asset_id::text,
    'circle_id',m.circle_id::text,
    'created_at',m.created_at
  ) order by m.created_at desc),'[]'::jsonb)
  into v_rows
  from public.event_memories m
  join public.patogh_events e on e.id=m.event_id
  left join public.profiles p on p.id=m.author_id
  where m.event_id=p_event_id
    and (m.retention_until is null or m.retention_until>now()
      or (m.author_id=auth.uid() and m.keep_personal_copy=true))
    and (m.moderation_status='visible' or m.author_id=auth.uid() or public.is_admin())
    and (
      m.author_id=auth.uid()
      or public.is_admin()
      or (m.visibility='public_timeline' and m.moderation_status='visible')
      or (m.visibility='event_members' and (
        e.host_id=auth.uid()
        or exists(select 1 from public.reservations r where r.event_id=m.event_id
          and r.user_id=auth.uid() and r.status in ('reserved','confirmed'))
        or exists(select 1 from public.event_invitations i where i.event_id=m.event_id
          and i.invitee_user_id=auth.uid() and i.status='accepted')
      ))
      or (m.visibility='circle' and exists(
        select 1 from public.circle_members cm
        where cm.circle_id=m.circle_id
          and cm.member_user_id=auth.uid()
          and cm.status='accepted'
      ))
      or exists(select 1 from public.memory_access_grants g
        where g.memory_id=m.id and g.grantee_user_id=auth.uid())
    );
  return v_rows;
end;
$$;

create or replace function public.create_event_memory_v14(
  p_event_id text,
  p_memory_type text,
  p_body text default null,
  p_media_asset_id uuid default null,
  p_visibility text default 'event_members',
  p_retention_days integer default 365,
  p_keep_personal_copy boolean default true,
  p_shared_to_timeline boolean default false,
  p_circle_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_event public.patogh_events%rowtype;
  v_verified boolean := false;
  v_member boolean := false;
  v_media public.media_assets%rowtype;
  v_id uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_memory_type not in ('image','video','text','audio','guestbook') then
    raise exception 'INVALID_MEMORY_TYPE';
  end if;
  if p_visibility not in ('private','event_members','circle','public_timeline') then
    raise exception 'INVALID_MEMORY_VISIBILITY';
  end if;
  if p_visibility='public_timeline' or coalesce(p_shared_to_timeline,false) then
    raise exception 'MEMORY_TIMELINE_PUBLICATION_NOT_ENABLED';
  end if;
  if p_retention_days not in (0,30,365) then raise exception 'INVALID_RETENTION_DAYS'; end if;
  select * into v_event from public.patogh_events where id=p_event_id;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;

  v_verified := v_event.host_id=auth.uid()
    or exists(select 1 from public.attendance_records a where a.event_id=p_event_id
      and a.user_id=auth.uid() and a.status in ('checked_in','attended'));
  v_member := v_verified
    or exists(select 1 from public.reservations r where r.event_id=p_event_id
      and r.user_id=auth.uid() and r.status in ('reserved','confirmed'))
    or exists(select 1 from public.event_invitations i where i.event_id=p_event_id
      and i.invitee_user_id=auth.uid() and i.status='accepted');
  if not v_member then raise exception 'EVENT_PARTICIPANT_REQUIRED'; end if;
  if p_visibility='circle' and not exists(
    select 1 from public.circles c where c.id=p_circle_id and c.owner_id=auth.uid()
  ) then raise exception 'OWNED_CIRCLE_REQUIRED_FOR_MEMORY'; end if;
  if p_visibility<>'circle' and p_circle_id is not null then
    raise exception 'CIRCLE_ID_NOT_ALLOWED_FOR_VISIBILITY';
  end if;

  if p_memory_type in ('image','video','audio') then
    if p_media_asset_id is null then raise exception 'MEMORY_MEDIA_REQUIRED'; end if;
    select * into v_media from public.media_assets
    where id=p_media_asset_id and owner_id=auth.uid()
      and scope='memory' and status='approved';
    if not found then raise exception 'APPROVED_OWNED_MEMORY_MEDIA_REQUIRED'; end if;
  elsif nullif(trim(coalesce(p_body,'')),'') is null then
    raise exception 'MEMORY_TEXT_REQUIRED';
  elsif p_media_asset_id is not null then
    raise exception 'TEXT_MEMORY_CANNOT_HAVE_MEDIA';
  end if;

  if p_visibility='public_timeline' and not coalesce(p_shared_to_timeline,false) then
    raise exception 'PUBLIC_TIMELINE_CONSENT_REQUIRED';
  end if;

  insert into public.event_memories(
    event_id,author_id,memory_type,object_key,media_asset_id,circle_id,body,visibility,
    retention_until,keep_personal_copy,shared_to_timeline,verified_attendance,moderation_status
  ) values (
    p_event_id,auth.uid(),p_memory_type,
    case when p_media_asset_id is null then null else v_media.storage_path end,
    p_media_asset_id,case when p_visibility='circle' then p_circle_id else null end,
    nullif(trim(coalesce(p_body,'')),''),
    p_visibility,
    case when p_retention_days=0 then null else now()+make_interval(days=>p_retention_days) end,
    coalesce(p_keep_personal_copy,true),coalesce(p_shared_to_timeline,false),
    v_verified,
    case when coalesce(p_shared_to_timeline,false) then 'pending' else 'visible' end
  ) returning id into v_id;

  insert into public.memory_capsules(event_id,created_by,anniversary_enabled,memory_count)
  values(p_event_id,auth.uid(),coalesce(v_event.anniversary_enabled,false),1)
  on conflict(event_id) do update
    set memory_count=public.memory_capsules.memory_count+1;
  return v_id;
end;
$$;

create or replace function public.set_anniversary_subscription_v14(
  p_event_id text,
  p_enabled boolean
) returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(
    select 1 from public.patogh_events e
    where e.id=p_event_id and (
      e.host_id=auth.uid()
      or exists(select 1 from public.reservations r where r.event_id=e.id
        and r.user_id=auth.uid() and r.status in ('reserved','confirmed'))
      or exists(select 1 from public.event_invitations i where i.event_id=e.id
        and i.invitee_user_id=auth.uid() and i.status='accepted')
    )
  ) then raise exception 'EVENT_MEMBERSHIP_REQUIRED'; end if;
  insert into public.anniversary_subscriptions(event_id,user_id,enabled)
  values(p_event_id,auth.uid(),coalesce(p_enabled,true))
  on conflict(event_id,user_id) do update set enabled=excluded.enabled;
  return true;
end;
$$;

revoke all on function public.list_memory_capsules_v14() from public,anon;
revoke all on function public.list_event_memories_v14(text) from public,anon;
revoke all on function public.create_event_memory_v14(text,text,text,uuid,text,integer,boolean,boolean,uuid) from public,anon;
revoke all on function public.set_anniversary_subscription_v14(text,boolean) from public,anon;
grant execute on function public.list_memory_capsules_v14() to authenticated;
grant execute on function public.list_event_memories_v14(text) to authenticated;
grant execute on function public.create_event_memory_v14(text,text,text,uuid,text,integer,boolean,boolean,uuid) to authenticated;
grant execute on function public.set_anniversary_subscription_v14(text,boolean) to authenticated;

commit;
