-- Patogh V14 service completion tranche 1: personal calendar and durable reminders.
-- Apply after 20261213130000_v14_memorial_core.sql on Staging only.
begin;

create table if not exists public.personal_occasions (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  occasion_type text not null,
  event_date date not null,
  calendar_system text not null default 'gregorian',
  repeats_yearly boolean not null default true,
  visibility text not null default 'private'
    check (visibility in ('private','family','close_friends','circle','public')),
  suggest_events boolean not null default true,
  notify_audience boolean not null default false,
  circle_id uuid,
  created_at timestamptz not null default now()
);

create table if not exists public.occasion_reminders (
  id uuid primary key default gen_random_uuid(),
  personal_occasion_id uuid references public.personal_occasions(id) on delete cascade,
  calendar_occasion_id uuid,
  user_id uuid not null references auth.users(id) on delete cascade,
  audience_type text not null default 'owner',
  offset_minutes int not null,
  delivery_channels text[] not null default array['in_app']::text[],
  status text not null default 'scheduled'
    check (status in ('scheduled','sent','cancelled','failed')),
  scheduled_for timestamptz not null,
  sent_at timestamptz,
  created_at timestamptz not null default now(),
  check (offset_minutes >= 0 and offset_minutes <= 525600)
);

create index if not exists idx_personal_occasions_owner_date_v14
  on public.personal_occasions(owner_id,event_date);
create index if not exists idx_occasion_reminders_due_v14
  on public.occasion_reminders(status,scheduled_for)
  where status='scheduled';
create index if not exists idx_occasion_reminders_owner_v14
  on public.occasion_reminders(user_id,scheduled_for desc);

alter table public.personal_occasions enable row level security;
alter table public.occasion_reminders enable row level security;
revoke all on public.personal_occasions, public.occasion_reminders from anon, authenticated;

create or replace function public._next_personal_occasion_date_v14(
  p_event_date date,
  p_repeats_yearly boolean
) returns date
language plpgsql stable
set search_path = pg_catalog
as $$
declare
  v_year integer;
  v_month integer;
  v_day integer;
  v_last_day integer;
  v_candidate date;
begin
  if not p_repeats_yearly then return p_event_date; end if;
  v_year := extract(year from (now() at time zone 'Asia/Tehran'))::integer;
  v_month := extract(month from p_event_date)::integer;
  v_day := extract(day from p_event_date)::integer;
  v_last_day := extract(day from (
    date_trunc('month', make_date(v_year,v_month,1)::timestamp)
    + interval '1 month - 1 day'
  ))::integer;
  v_candidate := make_date(v_year,v_month,least(v_day,v_last_day));
  if v_candidate < (now() at time zone 'Asia/Tehran')::date then
    v_year := v_year + 1;
    v_last_day := extract(day from (
      date_trunc('month', make_date(v_year,v_month,1)::timestamp)
      + interval '1 month - 1 day'
    ))::integer;
    v_candidate := make_date(v_year,v_month,least(v_day,v_last_day));
  end if;
  return v_candidate;
end;
$$;
revoke all on function public._next_personal_occasion_date_v14(date,boolean) from public,anon,authenticated;

create or replace function public.list_personal_occasions_v14()
returns jsonb
language plpgsql stable security definer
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
      p.notify_audience,p.created_at,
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

create or replace function public.create_personal_occasion_v14(
  p_title text,
  p_occasion_type text,
  p_event_date date,
  p_visibility text default 'private',
  p_repeats_yearly boolean default true,
  p_suggest_events boolean default true,
  p_notify_audience boolean default false,
  p_reminder_offsets int[] default array[43200,10080,4320,0]
) returns uuid
language plpgsql security definer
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
  if v_visibility <> 'private' then
    raise exception 'OCCASION_SHARING_NOT_AVAILABLE';
  end if;
  if coalesce(p_notify_audience,false) then
    raise exception 'AUDIENCE_REMINDERS_NOT_AVAILABLE';
  end if;
  if coalesce(array_length(p_reminder_offsets,1),0) > 8 then
    raise exception 'TOO_MANY_REMINDERS';
  end if;

  insert into public.personal_occasions(
    owner_id,title,occasion_type,event_date,calendar_system,repeats_yearly,
    visibility,suggest_events,notify_audience
  ) values (
    auth.uid(),trim(p_title),trim(p_occasion_type),p_event_date,'gregorian',
    coalesce(p_repeats_yearly,true),v_visibility,
    coalesce(p_suggest_events,true),coalesce(p_notify_audience,false)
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
      v_id,auth.uid(),'owner',v_offset,array['in_app']::text[],'scheduled',
      ((v_next_date::timestamp + time '09:00') at time zone 'Asia/Tehran')
        - make_interval(mins => v_offset)
    );
  end loop;
  return v_id;
end;
$$;
revoke all on function public.create_personal_occasion_v14(text,text,date,text,boolean,boolean,boolean,int[]) from public,anon;
grant execute on function public.create_personal_occasion_v14(text,text,date,text,boolean,boolean,boolean,int[]) to authenticated;

create or replace function public.schedule_personal_occasion_reminders_v14(
  p_personal_occasion_id uuid,
  p_reminder_offsets int[] default array[43200,10080,4320,0]
) returns integer
language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare
  v_occasion public.personal_occasions%rowtype;
  v_next_date date;
  v_offset integer;
  v_count integer := 0;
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
  where personal_occasion_id=p_personal_occasion_id
    and user_id=auth.uid() and status='scheduled';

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
      p_personal_occasion_id,auth.uid(),'owner',v_offset,array['in_app']::text[],
      'scheduled',((v_next_date::timestamp + time '09:00') at time zone 'Asia/Tehran')
        - make_interval(mins => v_offset)
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
revoke all on function public.schedule_personal_occasion_reminders_v14(uuid,int[]) from public,anon;
grant execute on function public.schedule_personal_occasion_reminders_v14(uuid,int[]) to authenticated;

create or replace function public.list_occasion_reminders_v14()
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.scheduled_for),'[]'::jsonb)
  into v_rows
  from (
    select r.id::text as id,r.personal_occasion_id::text as personal_occasion_id,
      p.title,r.offset_minutes,r.audience_type,r.status,r.scheduled_for
    from public.occasion_reminders r
    join public.personal_occasions p on p.id=r.personal_occasion_id
    where r.user_id=auth.uid() and r.status <> 'cancelled'
  ) x;
  return v_rows;
end;
$$;
revoke all on function public.list_occasion_reminders_v14() from public,anon;
grant execute on function public.list_occasion_reminders_v14() to authenticated;

create or replace function public.delete_personal_occasion_v14(p_personal_occasion_id uuid)
returns boolean
language plpgsql security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  delete from public.personal_occasions
  where id=p_personal_occasion_id and owner_id=auth.uid();
  if not found then raise exception 'OCCASION_NOT_FOUND_OR_FORBIDDEN'; end if;
  return true;
end;
$$;
revoke all on function public.delete_personal_occasion_v14(uuid) from public,anon;
grant execute on function public.delete_personal_occasion_v14(uuid) to authenticated;

create or replace function public.list_calendar_occasions_v14(
  p_from timestamptz default now(),
  p_to timestamptz default now() + interval '400 days',
  p_layers text[] default null
) returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_to <= p_from or p_to > p_from + interval '5 years' then
    raise exception 'INVALID_CALENDAR_RANGE';
  end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.starts_at nulls last,x.title),'[]'::jsonb)
  into v_rows
  from (
    select o.id::text as id,o.title,o.description,o.layer,o.calendar_system,
      o.starts_at,o.ends_at,o.region_scope,o.source_version,o.certainty,
      o.event_generation_enabled,s.title as source_title,s.provider_name
    from public.calendar_occasions o
    left join public.calendar_sources s on s.id=o.source_id
    where (o.starts_at is null or o.starts_at between p_from and p_to)
      and (p_layers is null or o.layer=any(p_layers))
      and (s.enabled is null or s.enabled=true)
  ) x;
  return v_rows;
end;
$$;
revoke all on function public.list_calendar_occasions_v14(timestamptz,timestamptz,text[]) from public,anon;
grant execute on function public.list_calendar_occasions_v14(timestamptz,timestamptz,text[]) to authenticated;

create or replace function public.list_event_opportunities_v14(p_limit integer default 30)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  -- Opportunities are shared discovery data; action/claim permissions are
  -- enforced by the event lifecycle and professional-role RPCs.
  select coalesce(jsonb_agg(to_jsonb(x) order by x.opportunity_score desc,x.created_at desc),'[]'::jsonb)
  into v_rows
  from (
    select eo.id::text as id,eo.title,eo.reason,eo.province_id,eo.city_id,
      eo.demand_count,eo.matching_host_count,eo.opportunity_score,
      eo.status,eo.expires_at,eo.created_at,et.title as suggested_template
    from public.event_opportunities eo
    left join public.event_templates et on et.id=eo.suggested_template_id
    where eo.status='open' and (eo.expires_at is null or eo.expires_at>now())
    order by eo.opportunity_score desc,eo.created_at desc
    limit greatest(1,least(coalesce(p_limit,30),100))
  ) x;
  return v_rows;
end;
$$;
revoke all on function public.list_event_opportunities_v14(integer) from public,anon;
grant execute on function public.list_event_opportunities_v14(integer) to authenticated;


-- Worker entry point: only the service role may process due reminder jobs.
-- A scheduled Edge Function should invoke this RPC every few minutes.
create or replace function public.process_due_occasion_reminders_v14(
  p_limit integer default 200
) returns integer
language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select r.id,r.user_id,r.personal_occasion_id,r.offset_minutes,
      p.title,p.event_date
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
        'event_date',v_row.event_date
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

commit;
