-- PATOQ V19: close the remaining social-policy, Realtime and moderation gaps.
-- Apply to Staging only after V17 and V18; take DB + Storage backups first.
begin;

-- ---------------------------------------------------------------------------
-- 1) Distinguish moderator-hidden content from user-deleted content.
-- ---------------------------------------------------------------------------
alter table public.timeline_posts
  add column if not exists moderation_hidden_at timestamptz,
  add column if not exists moderation_hidden_by uuid references auth.users(id);
alter table public.timeline_comments
  add column if not exists moderation_hidden_at timestamptz,
  add column if not exists moderation_hidden_by uuid references auth.users(id);
alter table public.stories
  add column if not exists moderation_hidden_at timestamptz,
  add column if not exists moderation_hidden_by uuid references auth.users(id);
alter table public.chat_messages
  add column if not exists moderation_hidden_at timestamptz,
  add column if not exists moderation_hidden_by uuid references auth.users(id);
alter table public.event_discussions_v14
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid references auth.users(id),
  add column if not exists moderation_hidden_at timestamptz,
  add column if not exists moderation_hidden_by uuid references auth.users(id);
alter table public.event_ratings_v14
  add column if not exists moderation_hidden_at timestamptz,
  add column if not exists moderation_hidden_by uuid references auth.users(id);

create or replace function public.can_view_timeline_post_v18(
  p_post_id uuid,
  p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select p_user_id is not null
    and p_user_id=auth.uid()
    and exists(
      select 1 from public.timeline_posts p
      where p.id=p_post_id
        and p.deleted_at is null
        and p.moderation_hidden_at is null
        and not exists(select 1 from public.user_blocks b
          where (b.blocker_id=p_user_id and b.blocked_id=p.user_id)
             or (b.blocker_id=p.user_id and b.blocked_id=p_user_id))
        and (
          p.event_id is null
          or exists(select 1 from public.patogh_events e where e.id=p.event_id and (
            (e.published=true
              and coalesce(e.visibility,'public') in ('public','sponsored')
              and coalesce(e.access_type,'public') in ('public','sponsored')
              and coalesce(e.event_mode,'community') not in ('private_family','private','conference'))
            or e.host_id=p_user_id
            or public.can_access_chat_room_v12(e.id,p_user_id)
            or exists(select 1 from public.event_invitations i where i.event_id=e.id
              and i.invitee_user_id=p_user_id and i.status='accepted'
              and (i.expires_at is null or i.expires_at>now()))
          ))
        )
    );
$$;
revoke all on function public.can_view_timeline_post_v18(uuid,uuid) from public,anon;
grant execute on function public.can_view_timeline_post_v18(uuid,uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2) Safe SELECT-only Realtime visibility for RPC-owned social tables.
-- ---------------------------------------------------------------------------
alter table public.timeline_comments enable row level security;
drop policy if exists timeline_comments_read on public.timeline_comments;
drop policy if exists timeline_comments_read_v19 on public.timeline_comments;
create policy timeline_comments_read_v19 on public.timeline_comments
  for select to authenticated
  using(
    public.can_view_timeline_post_v18(post_id,auth.uid())
    and timeline_comments.moderation_hidden_at is null
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=timeline_comments.user_id)
         or (b.blocker_id=timeline_comments.user_id and b.blocked_id=auth.uid()))
  );
grant select on public.timeline_comments to authenticated;
revoke insert,update,delete on public.timeline_comments from public,anon,authenticated;

alter table public.timeline_likes enable row level security;
drop policy if exists timeline_like_self on public.timeline_likes;
drop policy if exists timeline_likes_read_v19 on public.timeline_likes;
create policy timeline_likes_read_v19 on public.timeline_likes
  for select to authenticated
  using(
    public.can_view_timeline_post_v18(post_id,auth.uid())
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=timeline_likes.user_id)
         or (b.blocker_id=timeline_likes.user_id and b.blocked_id=auth.uid()))
  );
grant select on public.timeline_likes to authenticated;
revoke insert,update,delete on public.timeline_likes from public,anon,authenticated;

alter table public.stories enable row level security;
drop policy if exists stories_read_live on public.stories;
drop policy if exists stories_read_v19 on public.stories;
create policy stories_read_v19 on public.stories
  for select to authenticated
  using(
    expires_at>now() and deleted_at is null and moderation_hidden_at is null
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=stories.user_id)
         or (b.blocker_id=stories.user_id and b.blocked_id=auth.uid()))
  );
grant select on public.stories to authenticated;
revoke insert,update,delete on public.stories from public,anon,authenticated;

alter table public.story_media enable row level security;
drop policy if exists story_media_read_v19 on public.story_media;
create policy story_media_read_v19 on public.story_media
  for select to authenticated
  using(exists(select 1 from public.stories s where s.id=story_media.story_id
    and s.expires_at>now() and s.deleted_at is null and s.moderation_hidden_at is null
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=s.user_id)
         or (b.blocker_id=s.user_id and b.blocked_id=auth.uid()))));
grant select on public.story_media to authenticated;
revoke insert,update,delete on public.story_media from public,anon,authenticated;

alter table public.timeline_post_media enable row level security;
drop policy if exists timeline_post_media_read_v19 on public.timeline_post_media;
create policy timeline_post_media_read_v19 on public.timeline_post_media
  for select to authenticated
  using(public.can_view_timeline_post_v18(post_id,auth.uid()));
grant select on public.timeline_post_media to authenticated;
revoke insert,update,delete on public.timeline_post_media from public,anon,authenticated;

-- Realtime rows for chat must obey the same block policy as RPC history.
drop policy if exists chat_messages_read_v18 on public.chat_messages;
create policy chat_messages_read_v19 on public.chat_messages
  for select to authenticated
  using(
    public.can_access_chat_room_v12(room_id,auth.uid())
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=chat_messages.user_id)
         or (b.blocker_id=chat_messages.user_id and b.blocked_id=auth.uid()))
    and moderation_hidden_at is null
    and (deleted_at is null or text='')
  );

-- Read-only media link visibility follows the parent message's room policy.
alter table public.chat_message_media enable row level security;
drop policy if exists chat_message_media_read_v19 on public.chat_message_media;
create policy chat_message_media_read_v19 on public.chat_message_media
  for select to authenticated
  using(exists(select 1 from public.chat_messages m
    where m.id=chat_message_media.message_id
      and public.can_access_chat_room_v12(m.room_id,auth.uid())
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=auth.uid() and b.blocked_id=m.user_id)
           or (b.blocker_id=m.user_id and b.blocked_id=auth.uid()))
      and m.deleted_at is null and m.moderation_hidden_at is null));
grant select on public.chat_message_media to authenticated;
revoke insert,update,delete on public.chat_message_media from public,anon,authenticated;

-- Keep feed counters and comment rows aligned with the moderator visibility state.
create or replace function public.list_timeline_comments_v14(p_post_id uuid)
returns setof jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select jsonb_build_object(
    'id',c.id,'post_id',c.post_id,'user_id',case when c.deleted_at is null then c.user_id else null end,
    'author_name',case when c.deleted_at is null then c.author_name else 'کاربر حذف‌شده' end,
    'text',case when c.deleted_at is null then c.text else 'این دیدگاه حذف شده است.' end,
    'created_at',c.created_at,'edited_at',c.edited_at,
    'parent_comment_id',c.parent_comment_id,'is_deleted',c.deleted_at is not null,
    'can_reply',c.parent_comment_id is null and c.deleted_at is null
  )
  from public.timeline_comments c
  where c.post_id=p_post_id and c.moderation_hidden_at is null
    and public.can_view_timeline_post_v18(p_post_id,auth.uid())
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=c.user_id)
         or (b.blocker_id=c.user_id and b.blocked_id=auth.uid()))
  order by c.created_at asc,c.id asc;
$$;
revoke all on function public.list_timeline_comments_v14(uuid) from public,anon;
grant execute on function public.list_timeline_comments_v14(uuid) to authenticated;

create or replace function public.list_timeline_feed_v14()
returns setof jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select jsonb_build_object(
    'id',p.id,'user_id',p.user_id,'author_name',p.author_name,
    'role_label',p.role_label,'event_title',p.event_title,'event_id',p.event_id,
    'text',p.text,'created_at',p.created_at,'edited_at',p.edited_at,
    'likes_count',(select count(*) from public.timeline_likes l where l.post_id=p.id),
    'liked_by_me',exists(select 1 from public.timeline_likes l where l.post_id=p.id and l.user_id=auth.uid()),
    'comments_count',(select count(*) from public.timeline_comments c where c.post_id=p.id
      and c.deleted_at is null and c.moderation_hidden_at is null
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=auth.uid() and b.blocked_id=c.user_id)
           or (b.blocker_id=c.user_id and b.blocked_id=auth.uid()))),
    'shares_count',(select count(*) from public.timeline_shares s where s.post_id=p.id),
    'saved_by_me',exists(select 1 from public.timeline_saved_posts sp where sp.post_id=p.id and sp.user_id=auth.uid()),
    'media',coalesce((select jsonb_agg(jsonb_build_object(
      'id',m.id,'media_type',m.media_type,'mime_type',m.mime_type,
      'size_bytes',m.size_bytes,'duration_ms',m.duration_ms,'storage_path',m.storage_path
    ) order by pm.sort_order) from public.timeline_post_media pm
      join public.media_assets m on m.id=pm.media_id
      where pm.post_id=p.id and m.status='approved'),'[]'::jsonb)
  )
  from public.timeline_posts p
  where public.can_view_timeline_post_v18(p.id,auth.uid())
  order by p.created_at desc,p.id desc limit 100;
$$;
revoke all on function public.list_timeline_feed_v14() from public,anon;
grant execute on function public.list_timeline_feed_v14() to authenticated;

create or replace function public.list_active_stories_v12()
returns setof jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select jsonb_build_object(
    'id',s.id,'user_id',s.user_id,'owner_name',s.owner_name,'owner_role',s.owner_role,
    'title',s.title,'subtitle',s.subtitle,'created_at',s.created_at,'expires_at',s.expires_at,
    'media',coalesce((select jsonb_agg(jsonb_build_object(
      'id',m.id,'media_type',m.media_type,'mime_type',m.mime_type,
      'size_bytes',m.size_bytes,'duration_ms',m.duration_ms,'storage_path',m.storage_path
    ) order by sm.sort_order) from public.story_media sm join public.media_assets m on m.id=sm.media_id
      where sm.story_id=s.id and m.status='approved'),'[]'::jsonb)
  )
  from public.stories s
  where auth.uid() is not null and s.expires_at>now() and s.deleted_at is null and s.moderation_hidden_at is null
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=s.user_id)
         or (b.blocker_id=s.user_id and b.blocked_id=auth.uid()))
  order by s.created_at desc;
$$;
revoke all on function public.list_active_stories_v12() from public,anon;
grant execute on function public.list_active_stories_v12() to authenticated;

-- ---------------------------------------------------------------------------
-- 3) Make community membership transitions respect block relationships.
-- ---------------------------------------------------------------------------
create or replace function public.toggle_community_membership_v12(p_community_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_public boolean; v_owner uuid; v_role text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.status='active') then
    raise exception 'ACTIVE_ACCOUNT_REQUIRED';
  end if;
  select is_public,owner_id into v_public,v_owner
  from public.communities where id=p_community_id for update;
  if not found then raise exception 'COMMUNITY_NOT_FOUND'; end if;
  select member_role into v_role from public.community_members
    where community_id=p_community_id and user_id=v_uid for update;
  if found then
    if v_role='owner' then raise exception 'OWNER_CANNOT_LEAVE_WITH_THIS_ACTION'; end if;
    delete from public.community_members where community_id=p_community_id and user_id=v_uid;
  else
    if not v_public then raise exception 'INVITE_REQUIRED'; end if;
    if exists(select 1 from public.user_blocks b
      where (b.blocker_id=v_uid and b.blocked_id=v_owner)
         or (b.blocker_id=v_owner and b.blocked_id=v_uid)) then
      raise exception 'COMMUNITY_OWNER_BLOCKED';
    end if;
    insert into public.community_members(community_id,user_id,member_role)
    values(p_community_id,v_uid,'member') on conflict(community_id,user_id) do nothing;
  end if;
  update public.communities c set member_count=(
    select count(*)::integer from public.community_members cm where cm.community_id=p_community_id
  ) where c.id=p_community_id;
end;
$$;
revoke all on function public.toggle_community_membership_v12(uuid) from public,anon;
grant execute on function public.toggle_community_membership_v12(uuid) to authenticated;

-- The chat-room authorization helper must agree with community privacy: a
-- member blocked by the community owner (or blocking that owner) cannot keep
-- reading the room through an old membership row.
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
    exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and ur.role='admin' and ur.status='active')
    or p_room_id=('support:'||p_user_id::text)
    or exists(select 1 from public.reservations r where r.user_id=p_user_id and r.event_id=p_room_id
      and r.status in ('reserved','confirmed') and r.payment_status in ('not_required','paid'))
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
  );
$$;
revoke all on function public.can_access_chat_room_v12(text,uuid) from public,anon;
grant execute on function public.can_access_chat_room_v12(text,uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 4) Consistent block/deletion/moderation filtering in chat history + rooms.
-- ---------------------------------------------------------------------------
create or replace function public.list_chat_messages_v12(p_room_id text)
returns setof jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select jsonb_build_object(
    'id',m.id,'user_id',m.user_id,
    'text',case when m.deleted_at is not null or m.moderation_hidden_at is not null
      then 'این پیام حذف شده است.' else m.text end,
    'created_at',m.created_at,'edited_at',m.edited_at,
    'is_deleted',m.deleted_at is not null or m.moderation_hidden_at is not null,
    'media',case when m.deleted_at is not null or m.moderation_hidden_at is not null then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('id',a.id,'media_type',a.media_type,'mime_type',a.mime_type,
        'size_bytes',a.size_bytes,'duration_ms',a.duration_ms,'storage_path',a.storage_path) order by mm.sort_order)
      from public.chat_message_media mm join public.media_assets a on a.id=mm.media_id
      where mm.message_id=m.id and a.status='approved'),'[]'::jsonb) end
  )
  from public.chat_messages m
  where m.room_id=p_room_id and m.moderation_hidden_at is null
    and public.can_access_chat_room_v12(p_room_id,auth.uid())
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=m.user_id)
         or (b.blocker_id=m.user_id and b.blocked_id=auth.uid()))
  order by m.created_at asc,m.id asc limit 500;
$$;
revoke all on function public.list_chat_messages_v12(text) from public,anon;
grant execute on function public.list_chat_messages_v12(text) to authenticated;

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
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'room_id',r.room_id,'room_type',r.room_type,'title',r.title,'can_post',r.can_post,
    'last_message',coalesce(last_msg.text,''),'last_message_at',last_msg.created_at
  ) order by last_msg.created_at desc nulls last,r.title),'[]'::jsonb)
  into v_rows from rooms r
  left join lateral(select m.text,m.created_at from public.chat_messages m
    where m.room_id=r.room_id and m.deleted_at is null and m.moderation_hidden_at is null
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id=v_uid and b.blocked_id=m.user_id)
           or (b.blocker_id=m.user_id and b.blocked_id=v_uid))
    order by m.created_at desc,m.id desc limit 1) last_msg on true;
  return v_rows;
end;
$$;
revoke all on function public.list_my_chat_rooms_v14() from public,anon;
grant execute on function public.list_my_chat_rooms_v14() to authenticated;

-- Author deletion is distinct from administrator moderation and cannot be
-- used as an unaudited admin bypass.
create or replace function public.delete_timeline_post_v18(p_post_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.timeline_posts set deleted_at=now(),deleted_by=v_uid
  where id=p_post_id and user_id=v_uid and deleted_at is null;
  if not found then raise exception 'POST_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;
revoke all on function public.delete_timeline_post_v18(uuid) from public,anon;
grant execute on function public.delete_timeline_post_v18(uuid) to authenticated;

-- Harden comment replies against hidden/deleted parents and block races.
create or replace function public.add_timeline_comment_v18(
  p_post_id uuid,p_text text,p_parent_comment_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_text text:=btrim(coalesce(p_text,''));
  v_name text; v_comment_id uuid; v_post_owner uuid; v_parent_owner uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_text) not between 1 and 2000 then raise exception 'INVALID_COMMENT_LENGTH'; end if;
  if not public.can_view_timeline_post_v18(p_post_id,v_uid) then raise exception 'POST_NOT_AVAILABLE'; end if;
  select user_id into v_post_owner from public.timeline_posts
    where id=p_post_id and deleted_at is null and moderation_hidden_at is null;
  if not found then raise exception 'POST_NOT_AVAILABLE'; end if;
  if p_parent_comment_id is not null then
    select user_id into v_parent_owner from public.timeline_comments
    where id=p_parent_comment_id and post_id=p_post_id and deleted_at is null
      and moderation_hidden_at is null and parent_comment_id is null for update;
    if not found then raise exception 'COMMENT_REPLY_PARENT_INVALID'; end if;
    if exists(select 1 from public.user_blocks b where
      (b.blocker_id=v_uid and b.blocked_id=v_parent_owner)
      or (b.blocker_id=v_parent_owner and b.blocked_id=v_uid)) then raise exception 'COMMENT_AUTHOR_BLOCKED'; end if;
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(v_uid::text),pg_catalog.hashtext('timeline-comment:'||p_post_id::text));
  if exists(select 1 from public.timeline_comments c where c.user_id=v_uid
    and c.post_id=p_post_id and c.created_at>now()-interval '3 seconds' and c.deleted_at is null) then
    raise exception 'COMMENT_RATE_LIMIT';
  end if;
  select coalesce(nullif(btrim(p.name),''),'کاربر پاتوق') into v_name from public.profiles p where p.id=v_uid;
  insert into public.timeline_comments(post_id,user_id,author_name,text,parent_comment_id)
  values(p_post_id,v_uid,coalesce(v_name,'کاربر پاتوق'),v_text,p_parent_comment_id)
  returning id into v_comment_id;
  insert into public.notifications(user_id,title,body,data)
  select recipients.user_id,'دیدگاه جدید',
    case when p_parent_comment_id is null then 'برای پست شما دیدگاه تازه‌ای ثبت شد.' else 'به دیدگاه شما پاسخ داده شد.' end,
    jsonb_build_object('type','timeline_comment','post_id',p_post_id,'comment_id',v_comment_id)
  from (select distinct x.user_id from unnest(array[v_post_owner,v_parent_owner]) x(user_id)
    where x.user_id is not null and x.user_id<>v_uid) recipients
  where not exists(select 1 from public.user_blocks b where
    (b.blocker_id=v_uid and b.blocked_id=recipients.user_id)
    or (b.blocker_id=recipients.user_id and b.blocked_id=v_uid));
  return v_comment_id;
end;
$$;
revoke all on function public.add_timeline_comment_v18(uuid,text,uuid) from public,anon;
grant execute on function public.add_timeline_comment_v18(uuid,text,uuid) to authenticated;

create or replace function public.edit_timeline_comment_v18(p_comment_id uuid,p_text text)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_text text:=btrim(coalesce(p_text,''));
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_text) not between 1 and 2000 then raise exception 'INVALID_COMMENT_LENGTH'; end if;
  update public.timeline_comments set text=v_text,edited_at=now()
  where id=p_comment_id and user_id=v_uid and deleted_at is null and moderation_hidden_at is null;
  if not found then raise exception 'COMMENT_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;
revoke all on function public.edit_timeline_comment_v18(uuid,text) from public,anon;
grant execute on function public.edit_timeline_comment_v18(uuid,text) to authenticated;

create or replace function public.edit_timeline_post_v18(p_post_id uuid,p_text text)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_text text:=btrim(coalesce(p_text,'')); v_has_media boolean;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_text)>4000 then raise exception 'INVALID_POST_CONTENT'; end if;
  select exists(select 1 from public.timeline_post_media pm where pm.post_id=p_post_id) into v_has_media;
  if v_text='' and not v_has_media then raise exception 'POST_CONTENT_REQUIRED'; end if;
  update public.timeline_posts set text=v_text,edited_at=now()
  where id=p_post_id and user_id=v_uid and deleted_at is null and moderation_hidden_at is null;
  if not found then raise exception 'POST_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;
revoke all on function public.edit_timeline_post_v18(uuid,text) from public,anon;
grant execute on function public.edit_timeline_post_v18(uuid,text) to authenticated;

create or replace function public.edit_chat_message_v18(p_message_id bigint,p_text text)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_room text; v_created timestamptz;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(btrim(coalesce(p_text,''))) not between 1 and 4000 then raise exception 'INVALID_MESSAGE_CONTENT'; end if;
  select room_id,created_at into v_room,v_created from public.chat_messages
    where id=p_message_id and user_id=v_uid and deleted_at is null and moderation_hidden_at is null for update;
  if not found then raise exception 'MESSAGE_NOT_FOUND_OR_FORBIDDEN'; end if;
  if v_created<now()-interval '15 minutes' then raise exception 'MESSAGE_EDIT_WINDOW_EXPIRED'; end if;
  if not public.can_access_chat_room_v12(v_room,v_uid) then raise exception 'CHAT_ROOM_ACCESS_DENIED'; end if;
  update public.chat_messages set text=btrim(p_text),edited_at=now() where id=p_message_id;
end;
$$;
revoke all on function public.edit_chat_message_v18(bigint,text) from public,anon;
grant execute on function public.edit_chat_message_v18(bigint,text) to authenticated;

-- Scrub user-deleted comments so SELECT-authorized Realtime payloads never
-- contain content that the RPC history has already replaced with a placeholder.
create or replace function public.delete_timeline_comment_v18(p_comment_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_post_owner uuid; v_comment_owner uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select c.user_id,p.user_id into v_comment_owner,v_post_owner
  from public.timeline_comments c join public.timeline_posts p on p.id=c.post_id
  where c.id=p_comment_id and c.deleted_at is null and c.moderation_hidden_at is null
  for update of c;
  if not found then raise exception 'COMMENT_NOT_FOUND'; end if;
  if v_comment_owner<>v_uid and v_post_owner<>v_uid then
    raise exception 'COMMENT_DELETE_FORBIDDEN';
  end if;
  update public.timeline_comments set text='',author_name='کاربر حذف‌شده',
    deleted_at=now(),deleted_by=v_uid where id=p_comment_id;
end;
$$;
revoke all on function public.delete_timeline_comment_v18(uuid) from public,anon;
grant execute on function public.delete_timeline_comment_v18(uuid) to authenticated;

-- A user-deleted message is scrubbed before it becomes visible as a placeholder.
create or replace function public.delete_chat_message_v18(p_message_id bigint)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.chat_messages set text='',deleted_at=now(),deleted_by=v_uid
  where id=p_message_id and deleted_at is null and moderation_hidden_at is null
    and user_id=v_uid;
  if not found then raise exception 'MESSAGE_NOT_FOUND_OR_FORBIDDEN'; end if;
  delete from public.chat_message_media where message_id=p_message_id;
end;
$$;
revoke all on function public.delete_chat_message_v18(bigint) from public,anon;
grant execute on function public.delete_chat_message_v18(bigint) to authenticated;

-- ---------------------------------------------------------------------------
-- 5) Reports validate the exact visible target; comment and event-discussion
--    reports are first-class moderation targets.
-- ---------------------------------------------------------------------------
create or replace function public.create_moderation_report_v14(
  p_target_type text,p_target_id text,p_reason text,p_details text default ''
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_target_user uuid; v_event_id text; v_report_id uuid;
  v_target_uuid uuid; v_room_id text; v_message_id bigint; v_post_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_target_type not in ('user','event','post','comment','event_discussion','event_rating','story','community','message','other') then
    raise exception 'INVALID_REPORT_TARGET_TYPE';
  end if;
  if coalesce(length(btrim(p_target_id)),0)<1 or length(p_target_id)>200 then raise exception 'INVALID_REPORT_TARGET'; end if;
  if coalesce(length(btrim(p_reason)),0)<3 or length(p_reason)>120 then raise exception 'INVALID_REPORT_REASON'; end if;
  if length(coalesce(p_details,''))>1500 then raise exception 'REPORT_DETAILS_TOO_LONG'; end if;

  if p_target_type='user' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_USER_ID'; end if;
    v_target_user:=p_target_id::uuid;
    if v_target_user=v_uid then raise exception 'CANNOT_REPORT_SELF'; end if;
    if not exists(select 1 from public.profiles where id=v_target_user) then raise exception 'TARGET_USER_NOT_FOUND'; end if;
  elsif p_target_type='event' then
    select e.host_id into v_target_user from public.patogh_events e where e.id=p_target_id
      and ((e.published=true and coalesce(e.visibility,'public') in ('public','sponsored')
        and coalesce(e.access_type,'public') in ('public','sponsored')
        and coalesce(e.event_mode,'community') not in ('private_family','private'))
        or e.host_id=v_uid or public.can_access_chat_room_v12(e.id,v_uid));
    if not found or (v_target_user is not null and exists(select 1 from public.user_blocks b where
      (b.blocker_id=v_uid and b.blocked_id=v_target_user) or (b.blocker_id=v_target_user and b.blocked_id=v_uid))) then
      raise exception 'TARGET_EVENT_NOT_FOUND_OR_FORBIDDEN';
    end if;
    v_event_id:=p_target_id;
  elsif p_target_type='post' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_POST_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    if not public.can_view_timeline_post_v18(v_target_uuid,v_uid) then raise exception 'TARGET_POST_NOT_FOUND_OR_FORBIDDEN'; end if;
    select user_id into v_target_user from public.timeline_posts where id=v_target_uuid;
  elsif p_target_type='comment' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_COMMENT_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    select c.post_id,c.user_id into v_post_id,v_target_user from public.timeline_comments c
    where c.id=v_target_uuid and c.deleted_at is null and c.moderation_hidden_at is null;
    if not found or not public.can_view_timeline_post_v18(v_post_id,v_uid)
      or exists(select 1 from public.user_blocks b where
        (b.blocker_id=v_uid and b.blocked_id=v_target_user) or (b.blocker_id=v_target_user and b.blocked_id=v_uid)) then
      raise exception 'TARGET_COMMENT_NOT_FOUND_OR_FORBIDDEN';
    end if;
  elsif p_target_type='event_discussion' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_EVENT_DISCUSSION_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    select d.author_id,d.event_id into v_target_user,v_event_id
    from public.event_discussions_v14 d join public.patogh_events e on e.id=d.event_id
    where d.id=v_target_uuid and d.status='visible' and d.deleted_at is null and d.moderation_hidden_at is null
      and e.published=true and coalesce(e.visibility,'public') in ('public','sponsored')
      and coalesce(e.access_type,'public') in ('public','sponsored')
      and coalesce(e.event_mode,'community') not in ('private_family','private');
    if not found or exists(select 1 from public.user_blocks b where
      (b.blocker_id=v_uid and b.blocked_id=v_target_user) or (b.blocker_id=v_target_user and b.blocked_id=v_uid)) then
      raise exception 'TARGET_EVENT_DISCUSSION_NOT_FOUND';
    end if;
  elsif p_target_type='event_rating' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_EVENT_RATING_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    select r.author_id,r.event_id into v_target_user,v_event_id
    from public.event_ratings_v14 r join public.patogh_events e on e.id=r.event_id
    where r.id=v_target_uuid and r.moderation_hidden_at is null
      and e.published=true and coalesce(e.visibility,'public') in ('public','sponsored')
      and coalesce(e.access_type,'public') in ('public','sponsored')
      and coalesce(e.event_mode,'community') not in ('private_family','private')
      and not exists(select 1 from public.user_blocks b where
        (b.blocker_id=v_uid and b.blocked_id=r.author_id) or (b.blocker_id=r.author_id and b.blocked_id=v_uid));
    if not found then raise exception 'TARGET_EVENT_RATING_NOT_FOUND_OR_FORBIDDEN'; end if;
  elsif p_target_type='story' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_STORY_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    select s.user_id into v_target_user from public.stories s where s.id=v_target_uuid
      and s.expires_at>now() and s.deleted_at is null and s.moderation_hidden_at is null
      and not exists(select 1 from public.user_blocks b where
        (b.blocker_id=v_uid and b.blocked_id=s.user_id) or (b.blocker_id=s.user_id and b.blocked_id=v_uid));
    if not found then raise exception 'TARGET_STORY_NOT_FOUND_OR_FORBIDDEN'; end if;
  elsif p_target_type='community' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_COMMUNITY_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    select c.owner_id into v_target_user from public.communities c where c.id=v_target_uuid
      and (c.is_public=true or c.owner_id=v_uid or exists(select 1 from public.community_members cm where cm.community_id=c.id and cm.user_id=v_uid))
      and not exists(select 1 from public.user_blocks b where
        (b.blocker_id=v_uid and b.blocked_id=c.owner_id) or (b.blocker_id=c.owner_id and b.blocked_id=v_uid));
    if not found then raise exception 'TARGET_COMMUNITY_NOT_FOUND_OR_FORBIDDEN'; end if;
  elsif p_target_type='message' then
    if p_target_id !~ '^[0-9]+$' then raise exception 'INVALID_TARGET_MESSAGE_ID'; end if;
    v_message_id:=p_target_id::bigint;
    select m.user_id,m.room_id into v_target_user,v_room_id from public.chat_messages m
    where m.id=v_message_id and m.deleted_at is null and m.moderation_hidden_at is null;
    if not found or not public.can_access_chat_room_v12(v_room_id,v_uid)
      or exists(select 1 from public.user_blocks b where
        (b.blocker_id=v_uid and b.blocked_id=v_target_user) or (b.blocker_id=v_target_user and b.blocked_id=v_uid)) then
      raise exception 'TARGET_MESSAGE_NOT_FOUND_OR_FORBIDDEN';
    end if;
  end if;
  if v_target_user=v_uid then raise exception 'CANNOT_REPORT_OWN_CONTENT'; end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(v_uid::text),pg_catalog.hashtext(p_target_type||':'||p_target_id));
  select id into v_report_id from public.moderation_reports
  where reporter_id=v_uid and target_type=p_target_type and target_id=p_target_id
    and status in ('open','reviewing') order by created_at desc limit 1;
  if v_report_id is not null then return v_report_id; end if;

  insert into public.moderation_reports(reporter_id,target_user_id,event_id,target_type,target_id,reason,details,status)
  values(v_uid,v_target_user,v_event_id,p_target_type,p_target_id,btrim(p_reason),nullif(btrim(coalesce(p_details,'')),''),'open')
  returning id into v_report_id;

  insert into public.notifications(user_id,title,body,data)
  select ur.user_id,'گزارش تخلف جدید','یک گزارش محتوایی برای بررسی ثبت شده است.',
    jsonb_build_object('type','moderation_report','report_id',v_report_id,'status','open')
  from public.user_roles ur where ur.role='admin' and ur.status='active';
  return v_report_id;
end;
$$;
revoke all on function public.create_moderation_report_v14(text,text,text,text) from public,anon;
grant execute on function public.create_moderation_report_v14(text,text,text,text) to authenticated;

-- ---------------------------------------------------------------------------
-- 6) Admin-only reversible moderation. It never overwrites user deletion.
-- ---------------------------------------------------------------------------
create or replace function public.moderate_social_content_v19(
  p_target_type text,p_target_id text,p_action text,p_note text
)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_message_id bigint;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_target_type not in ('post','comment','story','message','event_discussion','event_rating') then raise exception 'INVALID_MODERATION_TARGET'; end if;
  if p_action not in ('hide','restore') then raise exception 'INVALID_MODERATION_ACTION'; end if;
  if char_length(btrim(coalesce(p_note,'')))<3 or char_length(p_note)>1000 then raise exception 'MODERATION_NOTE_REQUIRED'; end if;

  if p_target_type='post' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_POST_ID'; end if;
    v_id:=p_target_id::uuid;
    update public.timeline_posts set moderation_hidden_at=case when p_action='hide' then now() else null end,
      moderation_hidden_by=case when p_action='hide' then v_uid else null end
    where id=v_id and deleted_at is null;
  elsif p_target_type='comment' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_COMMENT_ID'; end if;
    v_id:=p_target_id::uuid;
    update public.timeline_comments set moderation_hidden_at=case when p_action='hide' then now() else null end,
      moderation_hidden_by=case when p_action='hide' then v_uid else null end
    where id=v_id and deleted_at is null;
  elsif p_target_type='story' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_STORY_ID'; end if;
    v_id:=p_target_id::uuid;
    update public.stories set moderation_hidden_at=case when p_action='hide' then now() else null end,
      moderation_hidden_by=case when p_action='hide' then v_uid else null end
    where id=v_id and deleted_at is null;
  elsif p_target_type='message' then
    if p_target_id !~ '^[0-9]+$' then raise exception 'INVALID_MESSAGE_ID'; end if;
    v_message_id:=p_target_id::bigint;
    update public.chat_messages set moderation_hidden_at=case when p_action='hide' then now() else null end,
      moderation_hidden_by=case when p_action='hide' then v_uid else null end
    where id=v_message_id and deleted_at is null;
  elsif p_target_type='event_rating' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_EVENT_RATING_ID'; end if;
    v_id:=p_target_id::uuid;
    update public.event_ratings_v14 set
      moderation_hidden_at=case when p_action='hide' then now() else null end,
      moderation_hidden_by=case when p_action='hide' then v_uid else null end
    where id=v_id;
  else
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_EVENT_DISCUSSION_ID'; end if;
    v_id:=p_target_id::uuid;
    update public.event_discussions_v14 set
      status=case when p_action='hide' then 'hidden' else 'visible' end,
      moderation_hidden_at=case when p_action='hide' then now() else null end,
      moderation_hidden_by=case when p_action='hide' then v_uid else null end
    where id=v_id and deleted_at is null;
  end if;

  if not found then raise exception 'MODERATION_TARGET_NOT_FOUND_OR_USER_DELETED'; end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
  values(v_uid,'moderate_social_content',p_target_type,p_target_id,
    jsonb_build_object('action',p_action,'note',btrim(p_note)));
end;
$$;
revoke all on function public.moderate_social_content_v19(text,text,text,text) from public,anon;
grant execute on function public.moderate_social_content_v19(text,text,text,text) to authenticated;

-- Community owner/admin membership management. Only the owner may grant or
-- revoke admin status; admins may remove ordinary members, never the owner.
create or replace function public.list_community_members_v19(p_community_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.community_members cm where cm.community_id=p_community_id and cm.user_id=v_uid) then
    raise exception 'COMMUNITY_MEMBERSHIP_REQUIRED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id',cm.user_id,'name',coalesce(nullif(btrim(p.name),''),'کاربر پاتوق'),
    'member_role',cm.member_role,'joined_at',cm.joined_at,'is_me',cm.user_id=v_uid
  ) order by case cm.member_role when 'owner' then 1 when 'admin' then 2 else 3 end,cm.joined_at),'[]'::jsonb)
  into v_rows
  from public.community_members cm left join public.profiles p on p.id=cm.user_id
  where cm.community_id=p_community_id
    and not exists(select 1 from public.user_blocks b where
      (b.blocker_id=v_uid and b.blocked_id=cm.user_id) or (b.blocker_id=cm.user_id and b.blocked_id=v_uid));
  return v_rows;
end;
$$;
revoke all on function public.list_community_members_v19(uuid) from public,anon;
grant execute on function public.list_community_members_v19(uuid) to authenticated;

create or replace function public.manage_community_member_v19(
  p_community_id uuid,p_target_user_id uuid,p_action text
)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_owner uuid; v_actor_role text; v_target_role text; v_title text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_action not in ('promote_admin','demote_member','remove_member') then raise exception 'INVALID_MEMBER_ACTION'; end if;
  select owner_id,title into v_owner,v_title from public.communities where id=p_community_id for update;
  if not found then raise exception 'COMMUNITY_NOT_FOUND'; end if;
  select member_role into v_actor_role from public.community_members
    where community_id=p_community_id and user_id=v_uid for update;
  if not found or v_actor_role not in ('owner','admin') then raise exception 'COMMUNITY_MANAGE_FORBIDDEN'; end if;
  select member_role into v_target_role from public.community_members
    where community_id=p_community_id and user_id=p_target_user_id for update;
  if not found then raise exception 'COMMUNITY_MEMBER_NOT_FOUND'; end if;
  if v_target_role='owner' or p_target_user_id=v_uid then raise exception 'COMMUNITY_OWNER_OR_SELF_PROTECTED'; end if;

  if p_action in ('promote_admin','demote_member') and v_actor_role<>'owner' then
    raise exception 'COMMUNITY_OWNER_REQUIRED_FOR_ADMIN_ROLE';
  end if;
  if p_action='promote_admin' then
    update public.community_members set member_role='admin'
      where community_id=p_community_id and user_id=p_target_user_id and member_role='member';
    if not found then raise exception 'MEMBER_NOT_PROMOTABLE'; end if;
  elsif p_action='demote_member' then
    update public.community_members set member_role='member'
      where community_id=p_community_id and user_id=p_target_user_id and member_role='admin';
    if not found then raise exception 'ADMIN_NOT_DEMOTABLE'; end if;
  else
    if v_actor_role='admin' and v_target_role<>'member' then raise exception 'ADMIN_CAN_REMOVE_MEMBERS_ONLY'; end if;
    delete from public.community_members where community_id=p_community_id and user_id=p_target_user_id;
    update public.communities c set member_count=(select count(*)::integer from public.community_members cm where cm.community_id=p_community_id)
      where c.id=p_community_id;
  end if;

  insert into public.notifications(user_id,title,body,data)
  values(p_target_user_id,'تغییر عضویت گروه/کانال','وضعیت عضویت شما در «'||v_title||'» تغییر کرد.',
    jsonb_build_object('type','community_membership','community_id',p_community_id,'action',p_action));
end;
$$;
revoke all on function public.manage_community_member_v19(uuid,uuid,text) from public,anon;
grant execute on function public.manage_community_member_v19(uuid,uuid,text) to authenticated;

-- Preserve the actual reviewer context role when an account holds several
-- active roles; do not silently label every review with the highest role.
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
      or not exists(select 1 from public.reservations r join public.event_checkins_v14 ci
        on ci.reservation_id=r.id and ci.event_id=r.event_id
        where r.event_id=p_event_id and r.user_id=v_uid and r.status in ('reserved','confirmed')
          and r.payment_status in ('paid','not_required') and ci.checked_in=true) then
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
revoke all on function public.submit_role_review_v19(text,uuid,text,text,jsonb,text,text,text) from public,anon;
grant execute on function public.submit_role_review_v19(text,uuid,text,text,jsonb,text,text,text) to authenticated;

-- Respect the role selected in the app when authoring posts/stories. The
-- selected context is still verified against the active server-side grant.
create or replace function public.create_timeline_post_v19(
  p_text text,p_event_id text default null,p_media_ids uuid[] default '{}'::uuid[],
  p_context_role text default 'participant'
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_post_id uuid; v_label text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_context_role not in ('participant','venue','organizer','coordinator','admin') then raise exception 'INVALID_POST_ROLE'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid
    and ur.role=p_context_role and ur.status='active') then raise exception 'ACTIVE_CONTEXT_ROLE_REQUIRED'; end if;
  if p_context_role='participant' and not exists(select 1 from public.reservations r
    where r.user_id=v_uid and r.status in ('reserved','confirmed')
      and r.payment_status in ('not_required','paid')
      and (p_event_id is null or r.event_id=p_event_id)) then
    raise exception 'VALID_RESERVATION_REQUIRED_FOR_PARTICIPANT_POST';
  end if;
  v_post_id:=public.create_timeline_post_v18(p_text,p_event_id,p_media_ids);
  v_label:=case p_context_role when 'admin' then 'ادمین پاتوق'
    when 'organizer' then 'برگزارکننده' when 'venue' then 'کسب‌وکار میزبان'
    when 'coordinator' then 'هماهنگ‌کننده / لیدر رویداد' else 'شرکت‌کننده' end;
  update public.timeline_posts set role_label=v_label where id=v_post_id and user_id=v_uid;
  return v_post_id;
end;
$$;
revoke all on function public.create_timeline_post_v19(text,text,uuid[],text) from public,anon;
grant execute on function public.create_timeline_post_v19(text,text,uuid[],text) to authenticated;

create or replace function public.create_story_v19(
  p_title text,p_subtitle text,p_media_ids uuid[] default '{}'::uuid[],p_context_role text default 'venue'
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_story_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_context_role not in ('venue','organizer','coordinator','admin') then raise exception 'INVALID_STORY_ROLE'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid
    and ur.role=p_context_role and ur.status='active') then raise exception 'ACTIVE_CONTEXT_ROLE_REQUIRED'; end if;
  v_story_id:=public.create_story_v18(p_title,p_subtitle,p_media_ids);
  update public.stories set owner_role=p_context_role where id=v_story_id and user_id=v_uid;
  return v_story_id;
end;
$$;
revoke all on function public.create_story_v19(text,text,uuid[],text) from public,anon;
grant execute on function public.create_story_v19(text,text,uuid[],text) to authenticated;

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

  select exists(select 1 from public.reservations r join public.event_checkins_v14 ci
    on ci.reservation_id=r.id and ci.event_id=r.event_id
    where r.user_id=v_uid and r.event_id=p_event_id
      and r.status in ('reserved','confirmed') and r.payment_status in ('not_required','paid')
      and ci.checked_in=true and v_event.lifecycle_status in ('completed','archived')) into v_can_rate;

  select jsonb_build_object('id',r.id,'score',r.score,'comment',r.comment,'updated_at',r.updated_at)
  into v_my_rating from public.event_ratings_v14 r where r.event_id=p_event_id and r.author_id=v_uid;

  return jsonb_build_object('event_id',p_event_id,'comments',v_comments,'ratings',v_ratings,
    'average_score',v_average,'rating_count',v_rating_count,'can_rate',v_can_rate,'my_rating',v_my_rating);
end;
$$;
revoke all on function public.list_event_engagement_v14(text) from public,anon;
grant execute on function public.list_event_engagement_v14(text) to authenticated;

-- Event discussions are a separate public-event comment surface; give their
-- authors safe edit/delete controls and keep moderation/reporting consistent.
create or replace function public.edit_event_discussion_v19(p_discussion_id uuid,p_body text)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_body text:=btrim(coalesce(p_body,''));
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_body) not between 1 and 1500 then raise exception 'INVALID_DISCUSSION_LENGTH'; end if;
  update public.event_discussions_v14 d set body=v_body
  from public.patogh_events e
  where d.id=p_discussion_id and d.author_id=v_uid and d.status='visible'
    and d.deleted_at is null and d.moderation_hidden_at is null
    and e.id=d.event_id and e.published=true
    and coalesce(e.visibility,'public') in ('public','sponsored')
    and coalesce(e.access_type,'public') in ('public','sponsored')
    and coalesce(e.event_mode,'community') not in ('private_family','private');
  if not found then raise exception 'DISCUSSION_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;
revoke all on function public.edit_event_discussion_v19(uuid,text) from public,anon;
grant execute on function public.edit_event_discussion_v19(uuid,text) to authenticated;

create or replace function public.delete_event_discussion_v19(p_discussion_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.event_discussions_v14 d set status='hidden',deleted_at=now(),deleted_by=v_uid
  where d.id=p_discussion_id and d.status='visible' and d.deleted_at is null and d.moderation_hidden_at is null
    and (d.author_id=v_uid or exists(
      select 1 from public.patogh_events e where e.id=d.event_id and (
        e.host_id=v_uid
        or exists(select 1 from public.organizers o join public.user_roles ur on ur.user_id=o.owner_id and ur.role='organizer' and ur.status='active' where o.id=e.organizer_id and o.owner_id=v_uid)
        or exists(select 1 from public.venues v join public.user_roles ur on ur.user_id=v.owner_id and ur.role='venue' and ur.status='active' where v.id=e.venue_id and v.owner_id=v_uid)
      )));
  if not found then raise exception 'DISCUSSION_DELETE_FORBIDDEN'; end if;
end;
$$;
revoke all on function public.delete_event_discussion_v19(uuid) from public,anon;
grant execute on function public.delete_event_discussion_v19(uuid) to authenticated;

-- One non-sensitive social pulse covers rows that are intentionally hidden
-- from Realtime SELECT (for example moderator-hidden content and block changes).
alter table public.module_sync_pulses_v14
  drop constraint if exists module_sync_pulses_v14_key_check;
alter table public.module_sync_pulses_v14
  drop constraint if exists module_sync_pulses_v14_module_key_check;
alter table public.module_sync_pulses_v14
  add constraint module_sync_pulses_v14_key_check check (module_key in (
    'event_requests','event_operations','circles','memorials','calendar','memories',
    'private_events','clubs','conferences','enterprise','sponsorship','surprises',
    'golrizon','discovery','roles','event_feed','event_engagement','pricing','social'
  ));

create or replace function public.touch_module_sync_pulse_v14()
returns trigger
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_module_key text:=coalesce(TG_ARGV[0],'');
begin
  if v_module_key not in (
    'event_requests','event_operations','circles','memorials','calendar','memories',
    'private_events','clubs','conferences','enterprise','sponsorship','surprises',
    'golrizon','discovery','roles','event_feed','event_engagement','pricing','social'
  ) then raise exception 'INVALID_SYNC_MODULE'; end if;
  insert into public.module_sync_pulses_v14(module_key,revision,updated_at)
  values(v_module_key,1,now())
  on conflict(module_key) do update set
    revision=public.module_sync_pulses_v14.revision+1,updated_at=excluded.updated_at;
  return null;
end;
$$;
revoke all on function public.touch_module_sync_pulse_v14() from public,anon,authenticated;
insert into public.module_sync_pulses_v14(module_key) values('social') on conflict(module_key) do nothing;

do $$
declare v_table text;
begin
  foreach v_table in array array['timeline_posts','timeline_comments','timeline_likes',
    'timeline_post_media','stories','story_media','communities','community_members',
    'chat_messages','chat_message_media','user_blocks'] loop
    if to_regclass('public.'||v_table) is not null then
      execute format('drop trigger if exists %I on public.%I','trg_sync_pulse_social_v19_'||v_table,v_table);
      execute format('create trigger %I after insert or update or delete on public.%I for each statement execute function public.touch_module_sync_pulse_v14(%L)',
        'trg_sync_pulse_social_v19_'||v_table,v_table,'social');
    end if;
  end loop;
end $$;

create or replace function public.list_admin_moderation_reports_v14(
  p_status text default null,p_limit integer default 100
)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_status is not null and p_status not in ('open','reviewing','resolved','dismissed') then raise exception 'INVALID_REPORT_STATUS'; end if;
  select coalesce(jsonb_agg(x.row_data order by x.created_at desc),'[]'::jsonb) into v_rows
  from (
    select r.created_at,jsonb_build_object(
      'id',r.id,'reporter_id',r.reporter_id,'reporter_name',coalesce(reporter.name,'کاربر حذف‌شده'),
      'target_user_id',r.target_user_id,'target_user_name',target_user.name,
      'event_id',r.event_id,'event_title',e.title,'target_type',r.target_type,'target_id',r.target_id,
      'reason',r.reason,'details',r.details,'status',r.status,'reviewed_by',r.reviewed_by,
      'review_note',r.review_note,'reviewed_at',r.reviewed_at,'created_at',r.created_at,
      'target_hidden',case r.target_type
        when 'post' then exists(select 1 from public.timeline_posts t where t.id::text=r.target_id and t.deleted_at is null and t.moderation_hidden_at is not null)
        when 'comment' then exists(select 1 from public.timeline_comments t where t.id::text=r.target_id and t.deleted_at is null and t.moderation_hidden_at is not null)
        when 'story' then exists(select 1 from public.stories t where t.id::text=r.target_id and t.deleted_at is null and t.moderation_hidden_at is not null)
        when 'message' then exists(select 1 from public.chat_messages t where t.id::text=r.target_id and t.deleted_at is null and t.moderation_hidden_at is not null)
        when 'event_rating' then exists(select 1 from public.event_ratings_v14 t where t.id::text=r.target_id and t.moderation_hidden_at is not null)
        when 'event_discussion' then exists(select 1 from public.event_discussions_v14 t where t.id::text=r.target_id and t.deleted_at is null and t.moderation_hidden_at is not null)
        else false end
    ) as row_data
    from public.moderation_reports r
    left join public.profiles reporter on reporter.id=r.reporter_id
    left join public.profiles target_user on target_user.id=r.target_user_id
    left join public.patogh_events e on e.id=r.event_id
    where p_status is null or r.status=p_status
    order by r.created_at desc limit greatest(1,least(coalesce(p_limit,100),300))
  ) x;
  return v_rows;
end;
$$;
revoke all on function public.list_admin_moderation_reports_v14(text,integer) from public,anon;
grant execute on function public.list_admin_moderation_reports_v14(text,integer) to authenticated;

-- ---------------------------------------------------------------------------
-- 7) Publication membership: every subscribed table must be both published
--    and SELECT-authorized under RLS. Duplicate additions are harmless.
-- ---------------------------------------------------------------------------
do $$
begin
  begin alter publication supabase_realtime add table public.timeline_posts; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.timeline_post_media; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.timeline_comments; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.timeline_likes; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.stories; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.story_media; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.communities; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.community_members; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.chat_messages; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.chat_message_media; exception when duplicate_object then null; end;
end $$;

commit;
