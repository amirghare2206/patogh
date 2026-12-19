-- PATOQ V18: social integrity, comments, community membership, stories and chat.
-- Apply to Staging only after V17; back up database and Storage first.
-- Client writes are routed through narrowly scoped SECURITY DEFINER RPCs.
begin;

-- ---------------------------------------------------------------------------
-- 1) Durable social-content lifecycle and one-level threaded comments.
-- ---------------------------------------------------------------------------
alter table public.timeline_posts
  add column if not exists edited_at timestamptz,
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid references auth.users(id);

alter table public.timeline_comments
  add column if not exists parent_comment_id uuid,
  add column if not exists edited_at timestamptz,
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid references auth.users(id);

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname='timeline_comments_parent_comment_v18_fk'
      and conrelid='public.timeline_comments'::regclass
  ) then
    alter table public.timeline_comments
      add constraint timeline_comments_parent_comment_v18_fk
      foreign key(parent_comment_id) references public.timeline_comments(id) on delete cascade;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname='timeline_comments_no_self_parent_v18'
      and conrelid='public.timeline_comments'::regclass
  ) then
    alter table public.timeline_comments
      add constraint timeline_comments_no_self_parent_v18
      check(parent_comment_id is null or parent_comment_id<>id);
  end if;
end $$;

create index if not exists timeline_comments_parent_v18_idx
  on public.timeline_comments(parent_comment_id,created_at,id)
  where parent_comment_id is not null;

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
      select 1
      from public.timeline_posts p
      where p.id=p_post_id
        and p.deleted_at is null
        and not exists(
          select 1 from public.user_blocks b
          where (b.blocker_id=p_user_id and b.blocked_id=p.user_id)
             or (b.blocker_id=p.user_id and b.blocked_id=p_user_id)
        )
        and (
          p.event_id is null
          or exists(
            select 1 from public.patogh_events e
            where e.id=p.event_id
              and (
                (
                  e.published=true
                  and coalesce(e.visibility,'public') in ('public','sponsored')
                  and coalesce(e.access_type,'public') in ('public','sponsored')
                  and coalesce(e.event_mode,'community') not in ('private_family','private','conference')
                )
                or e.host_id=p_user_id
                or public.can_access_chat_room_v12(e.id,p_user_id)
                or exists(
                  select 1 from public.event_invitations i
                  where i.event_id=e.id and i.invitee_user_id=p_user_id
                    and i.status='accepted'
                    and (i.expires_at is null or i.expires_at>now())
                )
              )
          )
        )
    );
$$;
revoke all on function public.can_view_timeline_post_v18(uuid,uuid) from public,anon;
grant execute on function public.can_view_timeline_post_v18(uuid,uuid) to authenticated;

-- The feed and direct SELECT policy now share the same visibility/block rules.
drop policy if exists timeline_read on public.timeline_posts;
drop policy if exists timeline_posts_read_v18 on public.timeline_posts;
create policy timeline_posts_read_v18 on public.timeline_posts
  for select to authenticated
  using(public.can_view_timeline_post_v18(id,auth.uid()));

drop policy if exists timeline_attendee_insert on public.timeline_posts;
revoke insert,update,delete on public.timeline_posts from public,anon,authenticated;
grant select on public.timeline_posts to authenticated;

-- Posts are created with trusted author metadata and media links in one transaction.
create or replace function public.create_timeline_post_v18(
  p_text text,
  p_event_id text default null,
  p_media_ids uuid[] default '{}'::uuid[]
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_text text:=btrim(coalesce(p_text,''));
  v_media_count integer:=cardinality(coalesce(p_media_ids,'{}'::uuid[]));
  v_name text;
  v_role text;
  v_role_label text;
  v_event_title text:='تجربه پاتوق';
  v_post_id uuid;
  v_event public.patogh_events%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_text)>4000 or (char_length(v_text)=0 and v_media_count=0) then
    raise exception 'INVALID_POST_CONTENT';
  end if;
  if v_media_count>20 then raise exception 'POST_MEDIA_LIMIT_20'; end if;
  if v_media_count<>(select count(distinct x) from unnest(coalesce(p_media_ids,'{}'::uuid[])) x) then
    raise exception 'DUPLICATE_POST_MEDIA';
  end if;
  if v_media_count>0 and v_media_count<>(
    select count(*) from public.media_assets m
    where m.id=any(coalesce(p_media_ids,'{}'::uuid[]))
      and m.owner_id=v_uid and m.scope='post' and m.status='approved'
  ) then raise exception 'POST_MEDIA_NOT_OWNED_OR_APPROVED'; end if;

  if p_event_id is not null then
    select * into v_event from public.patogh_events e where e.id=p_event_id;
    if not found then raise exception 'EVENT_NOT_FOUND'; end if;
    if not (
      (v_event.published=true
        and coalesce(v_event.visibility,'public') in ('public','sponsored')
        and coalesce(v_event.access_type,'public') in ('public','sponsored')
        and coalesce(v_event.event_mode,'community') not in ('private_family','private','conference'))
      or v_event.host_id=v_uid
      or public.can_access_chat_room_v12(v_event.id,v_uid)
      or exists(select 1 from public.event_invitations i where i.event_id=v_event.id
        and i.invitee_user_id=v_uid and i.status='accepted'
        and (i.expires_at is null or i.expires_at>now()))
    ) then raise exception 'POST_EVENT_ACCESS_DENIED'; end if;
    v_event_title:=v_event.title;
  elsif not exists(
    select 1 from public.user_roles ur
    where ur.user_id=v_uid and ur.status='active'
      and ur.role in ('venue','organizer','coordinator','admin')
  ) and not exists(
    select 1 from public.reservations r
    where r.user_id=v_uid and r.status in ('reserved','confirmed')
      and r.payment_status in ('not_required','paid')
  ) then
    raise exception 'POST_REQUIRES_ACTIVE_ROLE_OR_VALID_RESERVATION';
  end if;

  select coalesce(nullif(btrim(p.name),''),'کاربر پاتوق') into v_name
  from public.profiles p where p.id=v_uid;
  v_name:=coalesce(v_name,'کاربر پاتوق');
  select ur.role into v_role from public.user_roles ur
  where ur.user_id=v_uid and ur.status='active'
  order by case ur.role when 'admin' then 1 when 'organizer' then 2 when 'venue' then 3 when 'coordinator' then 4 else 5 end
  limit 1;
  v_role_label:=case coalesce(v_role,'participant')
    when 'admin' then 'ادمین پاتوق'
    when 'organizer' then 'برگزارکننده'
    when 'venue' then 'کسب‌وکار میزبان'
    when 'coordinator' then 'هماهنگ‌کننده / لیدر رویداد'
    else 'شرکت‌کننده' end;

  insert into public.timeline_posts(user_id,event_id,text,author_name,role_label,event_title)
  values(v_uid,p_event_id,v_text,v_name,v_role_label,v_event_title)
  returning id into v_post_id;

  if v_media_count>0 then
    insert into public.timeline_post_media(post_id,media_id,sort_order)
    select v_post_id,x.media_id,(x.ordinality-1)::integer
    from unnest(p_media_ids) with ordinality as x(media_id,ordinality);
  end if;
  return v_post_id;
end;
$$;
revoke all on function public.create_timeline_post_v18(text,text,uuid[]) from public,anon;
grant execute on function public.create_timeline_post_v18(text,text,uuid[]) to authenticated;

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
  where id=p_post_id and user_id=v_uid and deleted_at is null;
  if not found then raise exception 'POST_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;
revoke all on function public.edit_timeline_post_v18(uuid,text) from public,anon;
grant execute on function public.edit_timeline_post_v18(uuid,text) to authenticated;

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
  where id=p_post_id and deleted_at is null
    and (user_id=v_uid or public.is_admin());
  if not found then raise exception 'POST_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;
revoke all on function public.delete_timeline_post_v18(uuid) from public,anon;
grant execute on function public.delete_timeline_post_v18(uuid) to authenticated;

-- Replace the V14 feed with the same post visibility policy used by comments.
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
    'comments_count',(select count(*) from public.timeline_comments c
      where c.post_id=p.id and c.deleted_at is null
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

-- Likes become RPC-only and respect the same block/event visibility checks.
revoke all on public.timeline_likes from public,anon,authenticated;
create or replace function public.toggle_timeline_like_v12(p_post_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.can_view_timeline_post_v18(p_post_id,v_uid) then raise exception 'POST_NOT_AVAILABLE'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(v_uid::text),pg_catalog.hashtext(p_post_id::text));
  if exists(select 1 from public.timeline_likes where post_id=p_post_id and user_id=v_uid) then
    delete from public.timeline_likes where post_id=p_post_id and user_id=v_uid;
  else
    insert into public.timeline_likes(post_id,user_id) values(p_post_id,v_uid) on conflict do nothing;
  end if;
end;
$$;
revoke all on function public.toggle_timeline_like_v12(uuid) from public,anon;
grant execute on function public.toggle_timeline_like_v12(uuid) to authenticated;

create or replace function public.toggle_timeline_save_v14(p_post_id uuid)
returns boolean
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.can_view_timeline_post_v18(p_post_id,v_uid) then raise exception 'POST_NOT_AVAILABLE'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(v_uid::text),pg_catalog.hashtext(p_post_id::text));
  if exists(select 1 from public.timeline_saved_posts where post_id=p_post_id and user_id=v_uid) then
    delete from public.timeline_saved_posts where post_id=p_post_id and user_id=v_uid;
    return false;
  end if;
  insert into public.timeline_saved_posts(post_id,user_id) values(p_post_id,v_uid) on conflict do nothing;
  return true;
end;
$$;
revoke all on function public.toggle_timeline_save_v14(uuid) from public,anon;
grant execute on function public.toggle_timeline_save_v14(uuid) to authenticated;

create or replace function public.record_timeline_share_v14(p_post_id uuid)
returns bigint
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.can_view_timeline_post_v18(p_post_id,v_uid) then raise exception 'POST_NOT_AVAILABLE'; end if;
  insert into public.timeline_shares(post_id,user_id) values(p_post_id,v_uid)
  on conflict(post_id,user_id) do nothing returning id into v_id;
  if v_id is null then select id into v_id from public.timeline_shares where post_id=p_post_id and user_id=v_uid; end if;
  return v_id;
end;
$$;
revoke all on function public.record_timeline_share_v14(uuid) from public,anon;
grant execute on function public.record_timeline_share_v14(uuid) to authenticated;

-- Comment creation supports one reply level; identity and display name are server-derived.
create or replace function public.add_timeline_comment_v18(
  p_post_id uuid,p_text text,p_parent_comment_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid(); v_text text:=btrim(coalesce(p_text,''));
  v_name text; v_comment_id uuid; v_post_owner uuid; v_parent_owner uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_text)<1 or char_length(v_text)>2000 then raise exception 'INVALID_COMMENT_LENGTH'; end if;
  if not public.can_view_timeline_post_v18(p_post_id,v_uid) then raise exception 'POST_NOT_AVAILABLE'; end if;
  select user_id into v_post_owner from public.timeline_posts where id=p_post_id and deleted_at is null;
  if p_parent_comment_id is not null then
    select user_id into v_parent_owner from public.timeline_comments
    where id=p_parent_comment_id and post_id=p_post_id and deleted_at is null and parent_comment_id is null;
    if not found then raise exception 'COMMENT_REPLY_PARENT_INVALID'; end if;
    if exists(select 1 from public.user_blocks b
      where (b.blocker_id=v_uid and b.blocked_id=v_parent_owner)
         or (b.blocker_id=v_parent_owner and b.blocked_id=v_uid)) then
      raise exception 'COMMENT_AUTHOR_BLOCKED';
    end if;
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
  where not exists(select 1 from public.user_blocks b
    where (b.blocker_id=v_uid and b.blocked_id=recipients.user_id)
       or (b.blocker_id=recipients.user_id and b.blocked_id=v_uid));
  return v_comment_id;
end;
$$;
revoke all on function public.add_timeline_comment_v18(uuid,text,uuid) from public,anon;
grant execute on function public.add_timeline_comment_v18(uuid,text,uuid) to authenticated;

-- Keep the existing RPC signature as a compatibility wrapper for older clients.
create or replace function public.add_timeline_comment_v14(
  p_post_id uuid,p_text text,p_author_name text default 'کاربر پاتوق'
)
returns uuid
language sql
security definer
set search_path=pg_catalog,public
as $$ select public.add_timeline_comment_v18(p_post_id,p_text,null::uuid); $$;
revoke all on function public.add_timeline_comment_v14(uuid,text,text) from public,anon;
grant execute on function public.add_timeline_comment_v14(uuid,text,text) to authenticated;

create or replace function public.edit_timeline_comment_v18(p_comment_id uuid,p_text text)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_post_id uuid; v_text text:=btrim(coalesce(p_text,''));
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(v_text)<1 or char_length(v_text)>2000 then raise exception 'INVALID_COMMENT_LENGTH'; end if;
  select post_id into v_post_id from public.timeline_comments
  where id=p_comment_id and user_id=v_uid and deleted_at is null for update;
  if not found then raise exception 'COMMENT_NOT_FOUND_OR_FORBIDDEN'; end if;
  if not public.can_view_timeline_post_v18(v_post_id,v_uid) then raise exception 'POST_NOT_AVAILABLE'; end if;
  update public.timeline_comments set text=v_text,edited_at=now() where id=p_comment_id;
end;
$$;
revoke all on function public.edit_timeline_comment_v18(uuid,text) from public,anon;
grant execute on function public.edit_timeline_comment_v18(uuid,text) to authenticated;

create or replace function public.delete_timeline_comment_v18(p_comment_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_row public.timeline_comments%rowtype; v_post_owner uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_row from public.timeline_comments where id=p_comment_id and deleted_at is null for update;
  if not found then raise exception 'COMMENT_NOT_FOUND'; end if;
  select user_id into v_post_owner from public.timeline_posts where id=v_row.post_id;
  if v_row.user_id<>v_uid and v_post_owner<>v_uid and not public.is_admin() then
    raise exception 'COMMENT_DELETE_FORBIDDEN';
  end if;
  update public.timeline_comments set deleted_at=now(),deleted_by=v_uid where id=p_comment_id;
end;
$$;
revoke all on function public.delete_timeline_comment_v18(uuid) from public,anon;
grant execute on function public.delete_timeline_comment_v18(uuid) to authenticated;

create or replace function public.list_timeline_comments_v14(p_post_id uuid)
returns setof jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select jsonb_build_object(
    'id',c.id,'post_id',c.post_id,'user_id',c.user_id,
    'author_name',case when c.deleted_at is null then c.author_name else 'کاربر حذف‌شده' end,
    'text',case when c.deleted_at is null then c.text else 'این دیدگاه حذف شده است.' end,
    'created_at',c.created_at,'edited_at',c.edited_at,
    'parent_comment_id',c.parent_comment_id,'is_deleted',c.deleted_at is not null,
    'can_reply',c.parent_comment_id is null and c.deleted_at is null
  )
  from public.timeline_comments c
  where c.post_id=p_post_id
    and public.can_view_timeline_post_v18(p_post_id,auth.uid())
    and (c.deleted_at is not null or not exists(
      select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=c.user_id)
         or (b.blocker_id=c.user_id and b.blocked_id=auth.uid())))
  order by c.created_at asc,c.id asc;
$$;
revoke all on function public.list_timeline_comments_v14(uuid) from public,anon;
grant execute on function public.list_timeline_comments_v14(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2) Report validation: only real, visible targets; comments are reportable.
-- Duplicate open reports by the same reporter are idempotent.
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
  v_post_id uuid; v_room_id text; v_target_uuid uuid; v_message_id bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_target_type not in ('user','event','post','comment','story','community','message','other') then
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
    v_event_id:=p_target_id;
    if not exists(select 1 from public.patogh_events e where e.id=v_event_id
      and (e.published=true or e.host_id=v_uid or public.can_access_chat_room_v12(e.id,v_uid))) then
      raise exception 'TARGET_EVENT_NOT_FOUND_OR_FORBIDDEN';
    end if;
  elsif p_target_type='post' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_POST_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    if not public.can_view_timeline_post_v18(v_target_uuid,v_uid) then raise exception 'TARGET_POST_NOT_FOUND_OR_FORBIDDEN'; end if;
    select user_id into v_target_user from public.timeline_posts where id=v_target_uuid;
  elsif p_target_type='comment' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_COMMENT_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    select post_id,user_id into v_post_id,v_target_user from public.timeline_comments
      where id=v_target_uuid and deleted_at is null;
    if not found or not public.can_view_timeline_post_v18(v_post_id,v_uid) then raise exception 'TARGET_COMMENT_NOT_FOUND_OR_FORBIDDEN'; end if;
  elsif p_target_type='story' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_STORY_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    select user_id into v_target_user from public.stories s where s.id=v_target_uuid
      and s.expires_at>now() and s.deleted_at is null;
    if not found then raise exception 'TARGET_STORY_NOT_FOUND'; end if;
  elsif p_target_type='community' then
    if p_target_id !~* '^[0-9a-f-]{36}$' then raise exception 'INVALID_TARGET_COMMUNITY_ID'; end if;
    v_target_uuid:=p_target_id::uuid;
    select owner_id into v_target_user from public.communities c where c.id=v_target_uuid
      and (c.is_public=true or c.owner_id=v_uid or exists(select 1 from public.community_members cm where cm.community_id=c.id and cm.user_id=v_uid));
    if not found then raise exception 'TARGET_COMMUNITY_NOT_FOUND_OR_FORBIDDEN'; end if;
  elsif p_target_type='message' then
    if p_target_id !~ '^[0-9]+$' then raise exception 'INVALID_TARGET_MESSAGE_ID'; end if;
    v_message_id:=p_target_id::bigint;
    select user_id,room_id into v_target_user,v_room_id from public.chat_messages where id=v_message_id;
    if not found or not public.can_access_chat_room_v12(v_room_id,v_uid) then raise exception 'TARGET_MESSAGE_NOT_FOUND_OR_FORBIDDEN'; end if;
  end if;
  if v_target_user=v_uid then raise exception 'CANNOT_REPORT_OWN_CONTENT'; end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(v_uid::text),
    pg_catalog.hashtext(p_target_type||':'||p_target_id)
  );
  select id into v_report_id from public.moderation_reports
  where reporter_id=v_uid and target_type=p_target_type and target_id=p_target_id
    and status in ('open','reviewing') order by created_at desc limit 1;
  if v_report_id is not null then return v_report_id; end if;

  insert into public.moderation_reports(
    reporter_id,target_user_id,event_id,target_type,target_id,reason,details,status
  ) values(v_uid,v_target_user,v_event_id,p_target_type,p_target_id,
    btrim(p_reason),nullif(btrim(coalesce(p_details,'')),''),'open')
  returning id into v_report_id;

  insert into public.notifications(user_id,title,body,data)
  select ur.user_id,'گزارش تخلف جدید','یک گزارش محتوایی برای بررسی ثبت شده است.',
    jsonb_build_object('type','moderation_report','report_id',v_report_id,'status','open')
  from public.user_roles ur
  where ur.role='admin' and ur.status='active';
  return v_report_id;
end;
$$;
revoke all on function public.create_moderation_report_v14(text,text,text,text) from public,anon;
grant execute on function public.create_moderation_report_v14(text,text,text,text) to authenticated;

-- ---------------------------------------------------------------------------
-- 3) Community membership escalation fix and atomic community creation.
-- ---------------------------------------------------------------------------
drop policy if exists communities_create on public.communities;
drop policy if exists communities_read on public.communities;
create policy communities_read_v18 on public.communities
  for select to authenticated
  using((is_public=true or owner_id=auth.uid() or exists(
    select 1 from public.community_members cm where cm.community_id=communities.id and cm.user_id=auth.uid()))
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=communities.owner_id)
         or (b.blocker_id=communities.owner_id and b.blocked_id=auth.uid())));
drop policy if exists community_members_self on public.community_members;
drop policy if exists community_members_read_v18 on public.community_members;
create policy community_members_read_v18 on public.community_members
  for select to authenticated using(user_id=auth.uid());

revoke insert,update,delete on public.communities from public,anon,authenticated;
grant select on public.communities to authenticated;
revoke insert,update,delete on public.community_members from public,anon,authenticated;
grant select on public.community_members to authenticated;

create or replace function public.create_community_v18(
  p_title text,p_description text,p_community_type text
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_name text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=v_uid and ur.status='active') then
    raise exception 'ACTIVE_ACCOUNT_REQUIRED';
  end if;
  if char_length(btrim(coalesce(p_title,''))) not between 3 and 80 then raise exception 'INVALID_COMMUNITY_TITLE'; end if;
  if char_length(coalesce(p_description,''))>1000 then raise exception 'COMMUNITY_DESCRIPTION_TOO_LONG'; end if;
  if p_community_type not in ('group','channel') then raise exception 'INVALID_COMMUNITY_TYPE'; end if;
  select coalesce(nullif(btrim(name),''),'کاربر پاتوق') into v_name from public.profiles where id=v_uid;
  insert into public.communities(owner_id,title,description,owner_name,member_count,community_type,is_public)
  values(v_uid,btrim(p_title),btrim(coalesce(p_description,'')),coalesce(v_name,'کاربر پاتوق'),1,p_community_type,true)
  returning id into v_id;
  insert into public.community_members(community_id,user_id,member_role)
  values(v_id,v_uid,'owner');
  return v_id;
end;
$$;
revoke all on function public.create_community_v18(text,text,text) from public,anon;
grant execute on function public.create_community_v18(text,text,text) to authenticated;

create or replace function public.toggle_community_membership_v12(p_community_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_public boolean; v_role text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select is_public into v_public from public.communities where id=p_community_id for update;
  if not found then raise exception 'COMMUNITY_NOT_FOUND'; end if;
  select member_role into v_role from public.community_members
    where community_id=p_community_id and user_id=v_uid for update;
  if found then
    if v_role='owner' then raise exception 'OWNER_CANNOT_LEAVE_WITH_THIS_ACTION'; end if;
    delete from public.community_members where community_id=p_community_id and user_id=v_uid;
  else
    if not v_public then raise exception 'INVITE_REQUIRED'; end if;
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

create or replace function public.list_communities_v12()
returns setof jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select jsonb_build_object(
    'id',c.id,'title',c.title,'description',c.description,
    'community_type',c.community_type,'owner_name',c.owner_name,
    'member_count',(select count(*) from public.community_members cm where cm.community_id=c.id),
    'joined',exists(select 1 from public.community_members cm where cm.community_id=c.id and cm.user_id=auth.uid()),
    'member_role',(select cm.member_role from public.community_members cm where cm.community_id=c.id and cm.user_id=auth.uid()),
    'can_post',case when c.community_type='group' then exists(select 1 from public.community_members cm where cm.community_id=c.id and cm.user_id=auth.uid())
      else exists(select 1 from public.community_members cm where cm.community_id=c.id and cm.user_id=auth.uid() and cm.member_role in ('owner','admin')) end
  )
  from public.communities c
  where auth.uid() is not null
    and (c.is_public=true or c.owner_id=auth.uid() or exists(select 1 from public.community_members cm where cm.community_id=c.id and cm.user_id=auth.uid()))
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=c.owner_id)
         or (b.blocker_id=c.owner_id and b.blocked_id=auth.uid()))
  order by c.created_at desc;
$$;
revoke all on function public.list_communities_v12() from public,anon;
grant execute on function public.list_communities_v12() to authenticated;


-- Room discovery carries an explicit send capability for read-only channels.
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
    where m.room_id=r.room_id order by m.created_at desc,m.id desc limit 1) last_msg on true;
  return v_rows;
end;
$$;
revoke all on function public.list_my_chat_rooms_v14() from public,anon;
grant execute on function public.list_my_chat_rooms_v14() to authenticated;

-- Realtime rows remain visible only through their row-level SELECT policies.
do $$
begin
  begin alter publication supabase_realtime add table public.communities; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.community_members; exception when duplicate_object then null; end;
end $$;

-- Message lifecycle fields are installed before any RPC references them.
alter table public.chat_messages
  add column if not exists edited_at timestamptz,
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid references auth.users(id);

-- ---------------------------------------------------------------------------
-- 4) Chat authorization and channel posting. The optional user argument cannot
--    be used as an authorization oracle for another account.
-- ---------------------------------------------------------------------------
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
    or exists(
      select 1 from public.event_staff s join public.user_roles ur
        on ur.user_id=s.user_id and ur.role='coordinator' and ur.status='active'
      where s.event_id=p_room_id and s.user_id=p_user_id and s.staff_role in ('manager','coordinator')
    )
    or exists(select 1 from public.community_members cm where cm.community_id::text=p_room_id and cm.user_id=p_user_id)
  );
$$;
revoke all on function public.can_access_chat_room_v12(text,uuid) from public,anon;
grant execute on function public.can_access_chat_room_v12(text,uuid) to authenticated;

drop policy if exists "chat_authenticated_read" on public.chat_messages;
drop policy if exists chat_messages_read_v18 on public.chat_messages;
create policy chat_messages_read_v18 on public.chat_messages
  for select to authenticated
  using(
    public.can_access_chat_room_v12(room_id,auth.uid())
    and (
      not exists(select 1 from public.communities c where c.id::text=chat_messages.room_id)
      or not exists(select 1 from public.user_blocks b
        where (b.blocker_id=auth.uid() and b.blocked_id=chat_messages.user_id)
           or (b.blocker_id=chat_messages.user_id and b.blocked_id=auth.uid()))
    )
  );

drop policy if exists "chat_self_insert" on public.chat_messages;
drop policy if exists chat_messages_insert_v18 on public.chat_messages;
create policy chat_messages_insert_v18 on public.chat_messages
  for insert to authenticated
  with check(
    auth.uid()=user_id
    and public.can_access_chat_room_v12(room_id,auth.uid())
    and (
      not exists(select 1 from public.communities c where c.id::text=chat_messages.room_id)
      or exists(
        select 1 from public.communities c join public.community_members cm on cm.community_id=c.id
        where c.id::text=chat_messages.room_id and cm.user_id=auth.uid()
          and (c.community_type='group' or cm.member_role in ('owner','admin'))
      )
    )
  );

create or replace function public.list_chat_messages_v12(p_room_id text)
returns setof jsonb
language sql
stable
security definer
set search_path=pg_catalog,public
as $$
  select jsonb_build_object(
    'id',c.id,'user_id',c.user_id,
    'text',case when c.deleted_at is not null then 'این پیام حذف شده است.' else c.text end,
    'created_at',c.created_at,'edited_at',c.edited_at,'is_deleted',c.deleted_at is not null,
    'media',case when c.deleted_at is not null then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('id',m.id,'media_type',m.media_type,'mime_type',m.mime_type,
        'size_bytes',m.size_bytes,'duration_ms',m.duration_ms,'storage_path',m.storage_path) order by cm.sort_order)
      from public.chat_message_media cm join public.media_assets m on m.id=cm.media_id
      where cm.message_id=c.id and m.status='approved'),'[]'::jsonb) end
  )
  from public.chat_messages c
  where c.room_id=p_room_id and public.can_access_chat_room_v12(p_room_id,auth.uid())
    and (not exists(select 1 from public.communities x where x.id::text=p_room_id)
      or not exists(select 1 from public.user_blocks b where
        (b.blocker_id=auth.uid() and b.blocked_id=c.user_id)
        or (b.blocker_id=c.user_id and b.blocked_id=auth.uid())))
  order by c.created_at asc,c.id asc limit 500;
$$;
revoke all on function public.list_chat_messages_v12(text) from public,anon;
grant execute on function public.list_chat_messages_v12(text) to authenticated;

create or replace function public.send_chat_message_v18(
  p_room_id text,p_text text,p_media_ids uuid[] default '{}'::uuid[]
)
returns bigint
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_text text:=coalesce(p_text,''); v_count integer:=cardinality(coalesce(p_media_ids,'{}'::uuid[])); v_id bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if length(v_text)>4000 or (length(btrim(v_text))=0 and v_count=0) then raise exception 'INVALID_MESSAGE_CONTENT'; end if;
  if v_count>20 then raise exception 'MESSAGE_MEDIA_LIMIT_20'; end if;
  if not public.can_access_chat_room_v12(p_room_id,v_uid) then raise exception 'CHAT_ROOM_ACCESS_DENIED'; end if;
  if exists(select 1 from public.communities c where c.id::text=p_room_id)
    and not exists(select 1 from public.communities c join public.community_members cm on cm.community_id=c.id
      where c.id::text=p_room_id and cm.user_id=v_uid
        and (c.community_type='group' or cm.member_role in ('owner','admin'))) then
    raise exception 'CHANNEL_POST_PERMISSION_DENIED';
  end if;
  if v_count<>(select count(distinct x) from unnest(coalesce(p_media_ids,'{}'::uuid[])) x) then raise exception 'DUPLICATE_MESSAGE_MEDIA'; end if;
  if v_count>0 and v_count<>(select count(*) from public.media_assets m
    where m.id=any(coalesce(p_media_ids,'{}'::uuid[])) and m.owner_id=v_uid and m.scope='community' and m.status='approved') then
    raise exception 'MESSAGE_MEDIA_NOT_OWNED_OR_APPROVED';
  end if;
  insert into public.chat_messages(room_id,user_id,text) values(p_room_id,v_uid,v_text) returning id into v_id;
  if v_count>0 then
    insert into public.chat_message_media(message_id,media_id,sort_order)
    select v_id,x.media_id,(x.ordinality-1)::integer
    from unnest(p_media_ids) with ordinality x(media_id,ordinality);
  end if;
  return v_id;
end;
$$;
revoke all on function public.send_chat_message_v18(text,text,uuid[]) from public,anon;
grant execute on function public.send_chat_message_v18(text,text,uuid[]) to authenticated;

create or replace function public.edit_chat_message_v18(p_message_id bigint,p_text text)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_room text; v_created timestamptz;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if length(btrim(coalesce(p_text,'')))<1 or length(p_text)>4000 then raise exception 'INVALID_MESSAGE_CONTENT'; end if;
  select room_id,created_at into v_room,v_created from public.chat_messages
    where id=p_message_id and user_id=v_uid and deleted_at is null for update;
  if not found then raise exception 'MESSAGE_NOT_FOUND_OR_FORBIDDEN'; end if;
  if v_created<now()-interval '15 minutes' then raise exception 'MESSAGE_EDIT_WINDOW_EXPIRED'; end if;
  if not public.can_access_chat_room_v12(v_room,v_uid) then raise exception 'CHAT_ROOM_ACCESS_DENIED'; end if;
  update public.chat_messages set text=btrim(p_text),edited_at=now() where id=p_message_id;
end;
$$;
revoke all on function public.edit_chat_message_v18(bigint,text) from public,anon;
grant execute on function public.edit_chat_message_v18(bigint,text) to authenticated;

create or replace function public.delete_chat_message_v18(p_message_id bigint)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_room text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select room_id into v_room from public.chat_messages
    where id=p_message_id and deleted_at is null and (user_id=v_uid or public.is_admin()) for update;
  if not found then raise exception 'MESSAGE_NOT_FOUND_OR_FORBIDDEN'; end if;
  update public.chat_messages set deleted_at=now(),deleted_by=v_uid where id=p_message_id;
end;
$$;
revoke all on function public.delete_chat_message_v18(bigint) from public,anon;
grant execute on function public.delete_chat_message_v18(bigint) to authenticated;

-- Only the message RPC may write chat rows; Realtime SELECT remains available.
revoke insert,update,delete on public.chat_messages from public,anon,authenticated;
grant select on public.chat_messages to authenticated;
revoke insert,update,delete on public.chat_message_media from public,anon,authenticated;

-- ---------------------------------------------------------------------------
-- 5) Stories: server-derived identity, active professional roles, 24h expiry,
--    atomic media linking, and owner deletion.
-- ---------------------------------------------------------------------------
alter table public.stories add column if not exists deleted_at timestamptz;

create or replace function public.create_story_v18(
  p_title text,p_subtitle text,p_media_ids uuid[] default '{}'::uuid[]
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid(); v_role text; v_name text; v_title text:=btrim(coalesce(p_title,''));
  v_subtitle text:=btrim(coalesce(p_subtitle,'')); v_count integer:=cardinality(coalesce(p_media_ids,'{}'::uuid[])); v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select role into v_role from public.user_roles where user_id=v_uid and status='active'
    and role in ('venue','organizer','coordinator','admin')
    order by case role when 'admin' then 1 when 'organizer' then 2 when 'venue' then 3 else 4 end limit 1;
  if v_role is null then raise exception 'ACTIVE_PROFESSIONAL_ROLE_REQUIRED'; end if;
  if length(v_title)>120 or length(v_subtitle)>500 or (v_title='' and v_count=0) then raise exception 'INVALID_STORY_CONTENT'; end if;
  if v_count>20 then raise exception 'STORY_MEDIA_LIMIT_20'; end if;
  if v_count<>(select count(distinct x) from unnest(coalesce(p_media_ids,'{}'::uuid[])) x) then raise exception 'DUPLICATE_STORY_MEDIA'; end if;
  if v_count>0 and v_count<>(select count(*) from public.media_assets m
    where m.id=any(coalesce(p_media_ids,'{}'::uuid[])) and m.owner_id=v_uid and m.scope='story' and m.status='approved') then
    raise exception 'STORY_MEDIA_NOT_OWNED_OR_APPROVED';
  end if;
  select coalesce(nullif(btrim(name),''),'کاربر پاتوق') into v_name from public.profiles where id=v_uid;
  insert into public.stories(user_id,title,subtitle,owner_name,owner_role,expires_at)
  values(v_uid,coalesce(nullif(v_title,''),'استوری'),v_subtitle,coalesce(v_name,'کاربر پاتوق'),v_role,now()+interval '24 hours')
  returning id into v_id;
  if v_count>0 then
    insert into public.story_media(story_id,media_id,sort_order)
    select v_id,x.media_id,(x.ordinality-1)::integer from unnest(p_media_ids) with ordinality x(media_id,ordinality);
  end if;
  return v_id;
end;
$$;
revoke all on function public.create_story_v18(text,text,uuid[]) from public,anon;
grant execute on function public.create_story_v18(text,text,uuid[]) to authenticated;

create or replace function public.delete_my_story_v18(p_story_id uuid)
returns void
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.stories set deleted_at=now()
  where id=p_story_id and deleted_at is null and (user_id=v_uid or public.is_admin());
  if not found then raise exception 'STORY_NOT_FOUND_OR_FORBIDDEN'; end if;
end;
$$;
revoke all on function public.delete_my_story_v18(uuid) from public,anon;
grant execute on function public.delete_my_story_v18(uuid) to authenticated;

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
  where auth.uid() is not null and s.expires_at>now() and s.deleted_at is null
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=s.user_id)
         or (b.blocker_id=s.user_id and b.blocked_id=auth.uid()))
  order by s.created_at desc;
$$;
revoke all on function public.list_active_stories_v12() from public,anon;
grant execute on function public.list_active_stories_v12() to authenticated;

-- Story records and media links are RPC-only to prevent forged role/expiry data.
drop policy if exists stories_venue_organizer_insert on public.stories;
revoke all on public.stories from public,anon,authenticated;
revoke all on public.story_media from public,anon,authenticated;

-- ---------------------------------------------------------------------------
-- 6) Final grants and realtime publication coverage.
-- ---------------------------------------------------------------------------
do $$
begin
  begin alter publication supabase_realtime add table public.timeline_comments; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.timeline_likes; exception when duplicate_object then null; end;
end $$;

commit;
