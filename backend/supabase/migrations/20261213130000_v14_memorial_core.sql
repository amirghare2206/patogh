-- V14 Memorial core: authenticated, server-authoritative memorial pages/messages.
-- Apply to Staging first. No direct client table writes are granted.
begin;

create table if not exists public.memorials_v14 (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  person_name text not null check (char_length(trim(person_name)) between 2 and 120),
  life_label text not null default '' check (char_length(life_label) <= 240),
  relation_label text not null check (char_length(trim(relation_label)) between 2 and 120),
  anniversary_label text not null default '' check (char_length(anniversary_label) <= 160),
  visibility text not null default 'family_only'
    check (visibility in ('family_only','invited','public')),
  status text not null default 'pending'
    check (status in ('pending','verified','archived','rejected')),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.memorial_members_v14 (
  memorial_id uuid not null references public.memorials_v14(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  invited_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (memorial_id,user_id)
);

create table if not exists public.memorial_messages_v14 (
  id uuid primary key default gen_random_uuid(),
  memorial_id uuid not null references public.memorials_v14(id) on delete cascade,
  author_id uuid not null references auth.users(id) on delete cascade,
  message text not null check (char_length(trim(message)) between 1 and 3000),
  created_at timestamptz not null default now()
);

create index if not exists idx_memorials_v14_owner_created
  on public.memorials_v14(owner_id,created_at desc);
create index if not exists idx_memorials_v14_public
  on public.memorials_v14(status,visibility,created_at desc);
create index if not exists idx_memorial_messages_v14_memorial
  on public.memorial_messages_v14(memorial_id,created_at desc);

alter table public.memorials_v14 enable row level security;
alter table public.memorial_members_v14 enable row level security;
alter table public.memorial_messages_v14 enable row level security;
revoke all on public.memorials_v14,public.memorial_members_v14,public.memorial_messages_v14
  from public,anon,authenticated;

create or replace function public.can_view_memorial_v14(p_memorial_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1 from public.memorials_v14 m
    where m.id=p_memorial_id and (
      m.owner_id=auth.uid()
      or public.is_admin()
      or (m.visibility='public' and m.status='verified')
      or (m.visibility='invited' and exists (
        select 1 from public.memorial_members_v14 mm
        where mm.memorial_id=m.id and mm.user_id=auth.uid()
      ))
    )
  );
$$;
revoke all on function public.can_view_memorial_v14(uuid) from public,anon;
grant execute on function public.can_view_memorial_v14(uuid) to authenticated;

create or replace function public.create_memorial_v14(
  p_person_name text,
  p_life_label text,
  p_relation_label text,
  p_anniversary_label text,
  p_visibility text
) returns uuid
language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(trim(coalesce(p_person_name,''))) not between 2 and 120 then
    raise exception 'INVALID_PERSON_NAME';
  end if;
  if char_length(trim(coalesce(p_relation_label,''))) not between 2 and 120 then
    raise exception 'INVALID_RELATION';
  end if;
  if coalesce(p_visibility,'') not in ('family_only','invited','public') then
    raise exception 'INVALID_VISIBILITY';
  end if;
  insert into public.memorials_v14(
    owner_id,person_name,life_label,relation_label,anniversary_label,visibility,status
  ) values (
    auth.uid(),trim(p_person_name),left(coalesce(trim(p_life_label),''),240),
    trim(p_relation_label),left(coalesce(trim(p_anniversary_label),''),160),
    p_visibility,'pending'
  ) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.create_memorial_v14(text,text,text,text,text) from public,anon;
grant execute on function public.create_memorial_v14(text,text,text,text,text) to authenticated;

create or replace function public.list_memorials_v14()
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb)
  into v_rows
  from (
    select m.id::text as id,m.person_name,m.life_label,m.relation_label,
      m.anniversary_label,m.visibility,m.status,m.created_at,
      (select count(*)::integer from public.memorial_messages_v14 mm
        where mm.memorial_id=m.id) as message_count,
      0::integer as memory_count
    from public.memorials_v14 m
    where m.owner_id=auth.uid()
      or public.is_admin()
      or (m.visibility='public' and m.status='verified')
      or (m.visibility='invited' and exists (
        select 1 from public.memorial_members_v14 mm
        where mm.memorial_id=m.id and mm.user_id=auth.uid()
      ))
  ) x;
  return v_rows;
end;
$$;
revoke all on function public.list_memorials_v14() from public,anon;
grant execute on function public.list_memorials_v14() to authenticated;

create or replace function public.add_memorial_message_v14(
  p_memorial_id uuid,p_message text
) returns uuid
language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(trim(coalesce(p_message,''))) not between 1 and 3000 then
    raise exception 'INVALID_MESSAGE';
  end if;
  if not public.can_view_memorial_v14(p_memorial_id) then
    raise exception 'MEMORIAL_ACCESS_DENIED';
  end if;
  insert into public.memorial_messages_v14(memorial_id,author_id,message)
  values(p_memorial_id,auth.uid(),trim(p_message)) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.add_memorial_message_v14(uuid,text) from public,anon;
grant execute on function public.add_memorial_message_v14(uuid,text) to authenticated;

create or replace function public.list_memorial_messages_v14(p_memorial_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.can_view_memorial_v14(p_memorial_id) then
    raise exception 'MEMORIAL_ACCESS_DENIED';
  end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb)
  into v_rows
  from (
    select mm.id::text as id,mm.memorial_id::text as memorial_id,
      coalesce(p.name,'کاربر پاتوق') as author_label,mm.message,mm.created_at
    from public.memorial_messages_v14 mm
    left join public.profiles p on p.id=mm.author_id
    where mm.memorial_id=p_memorial_id
    order by mm.created_at desc limit 100
  ) x;
  return v_rows;
end;
$$;
revoke all on function public.list_memorial_messages_v14(uuid) from public,anon;
grant execute on function public.list_memorial_messages_v14(uuid) to authenticated;

create or replace function public.review_memorial_v14(
  p_memorial_id uuid,p_decision text
) returns boolean
language plpgsql security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_decision not in ('verified','rejected','archived') then
    raise exception 'INVALID_MEMORIAL_DECISION';
  end if;
  update public.memorials_v14
  set status=p_decision,reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now()
  where id=p_memorial_id;
  if not found then raise exception 'MEMORIAL_NOT_FOUND'; end if;
  return true;
end;
$$;
revoke all on function public.review_memorial_v14(uuid,text) from public,anon;
grant execute on function public.review_memorial_v14(uuid,text) to authenticated;

commit;
