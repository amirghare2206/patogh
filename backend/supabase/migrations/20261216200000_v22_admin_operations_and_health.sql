-- PATOQ V22: guarded operational controls and honest system-health diagnostics.
-- Additive, Staging-first. V22 does not expose direct table writes to clients.
begin;

-- The database defaults to production-safe mode. A Staging operator must
-- explicitly mark only the verified Staging project before enabling test flags.
create table if not exists public.patogh_runtime_environment_v22 (
  singleton boolean primary key default true check (singleton=true),
  environment text not null default 'production'
    check (environment in ('production','staging')),
  updated_at timestamptz not null default now()
);
insert into public.patogh_runtime_environment_v22(singleton,environment)
values(true,'production') on conflict(singleton) do nothing;
alter table public.patogh_runtime_environment_v22 enable row level security;
revoke all on public.patogh_runtime_environment_v22 from public,anon,authenticated;
grant all on public.patogh_runtime_environment_v22 to service_role;

create or replace function public.get_admin_command_center_v22()
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_data jsonb;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  v_data:=public.get_admin_command_center_v21();
  v_data:=jsonb_set(v_data,'{users,active_admin_roles}',to_jsonb((
    select count(*)::bigint from public.user_roles where role='admin' and status='active'
  )),true);
  v_data:=jsonb_set(v_data,'{users,active_event_managers}',to_jsonb((
    select count(distinct s.user_id)::bigint
    from public.event_staff s
    join public.user_roles ur on ur.user_id=s.user_id and ur.role='coordinator' and ur.status='active'
    where s.staff_role='manager'
  )),true);
  return v_data;
end;
$$;
revoke all on function public.get_admin_command_center_v22() from public,anon;
grant execute on function public.get_admin_command_center_v22() to authenticated;

create or replace function public.set_admin_feature_flag_v22(
  p_feature_key text,
  p_enabled boolean,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_previous boolean;
  v_reason text:=btrim(coalesce(p_reason,''));
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if not exists(select 1 from public.patogh_runtime_environment_v22
    where singleton=true and environment='staging') then
    raise exception 'STAGING_ONLY';
  end if;
  if p_feature_key is distinct from 'batch4' then
    raise exception 'FEATURE_FLAG_NOT_MANAGED_BY_ADMIN_PANEL';
  end if;
  if p_enabled is null then raise exception 'FEATURE_FLAG_STATE_REQUIRED'; end if;
  if char_length(v_reason) not between 10 and 500 then
    raise exception 'ADMIN_REASON_REQUIRED';
  end if;

  select enabled into v_previous
  from public.patogh_feature_flags_v14
  where feature_key=p_feature_key
  for update;
  if not found then raise exception 'FEATURE_FLAG_NOT_FOUND'; end if;

  if v_previous is distinct from p_enabled then
    update public.patogh_feature_flags_v14
    set enabled=p_enabled,updated_at=now()
    where feature_key=p_feature_key;

    insert into public.audit_logs(actor_id,action,entity_type,entity_id,payload)
    values(v_uid,'admin_feature_flag_changed','feature_flag',p_feature_key,
      jsonb_build_object('previous_enabled',v_previous,'enabled',p_enabled,'reason',v_reason));
  end if;

  return jsonb_build_object(
    'feature_key',p_feature_key,
    'previous_enabled',v_previous,
    'enabled',p_enabled,
    'changed',v_previous is distinct from p_enabled,
    'updated_at',now()
  );
end;
$$;
revoke all on function public.set_admin_feature_flag_v22(text,boolean,text) from public,anon;
grant execute on function public.set_admin_feature_flag_v22(text,boolean,text) to authenticated;

create or replace function public.get_admin_system_health_v22()
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,public
as $$
declare
  v_uid uuid:=auth.uid();
  v_dependencies jsonb;
  v_missing integer;
  v_realtime_expected integer;
  v_realtime_enabled integer;
  v_push jsonb;
begin
  if v_uid is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;

  with expected(table_name,label) as (
    values
      ('profiles','پروفایل کاربران'),
      ('user_roles','نقش‌های کاربران'),
      ('patogh_events','رویدادها'),
      ('reservations','رزروها'),
      ('timeline_posts','پست‌ها'),
      ('stories','استوری‌ها'),
      ('communities','گروه‌ها و کانال‌ها'),
      ('community_members','اعضای اجتماع'),
      ('chat_messages','پیام‌های گفتگو'),
      ('direct_conversations','گفتگوهای خصوصی'),
      ('notifications','اعلان‌ها'),
      ('push_delivery_queue','صف اعلان فوری'),
      ('moderation_reports','گزارش‌های تخلف'),
      ('audit_logs','سوابق حسابرسی'),
      ('payment_intents_v14','درخواست‌های پرداخت'),
      ('payment_ledger_v14','دفترکل پرداخت')
  ), checked as (
    select table_name,label,to_regclass('public.'||quote_ident(table_name)) is not null as available
    from expected
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'table_name',table_name,'label',label,'available',available
  ) order by table_name),'[]'::jsonb),
  count(*) filter(where not available)::integer
  into v_dependencies,v_missing
  from checked;

  select count(*)::integer into v_realtime_expected
  from (values ('notifications'),('timeline_posts'),('stories'),('communities'),('chat_messages')) x(table_name);
  select count(*)::integer into v_realtime_enabled
  from pg_catalog.pg_publication_tables
  where pubname='supabase_realtime' and schemaname='public'
    and tablename in ('notifications','timeline_posts','stories','communities','chat_messages');

  select jsonb_build_object(
    'pending',(select count(*)::bigint from public.push_delivery_queue where status='pending'),
    'processing',(select count(*)::bigint from public.push_delivery_queue where status='processing'),
    'failed',(select count(*)::bigint from public.push_delivery_queue where status='failed'),
    'oldest_pending_at',(select min(created_at) from public.push_delivery_queue where status in ('pending','processing')),
    'last_sent_at',(select max(sent_at) from public.push_delivery_queue where status='sent')
  ) into v_push;

  return jsonb_build_object(
    'checked_at',now(),
    'deployment_environment',(select environment from public.patogh_runtime_environment_v22 where singleton=true),
    'database_rpc','available',
    'schema_dependencies',v_dependencies,
    'missing_dependency_count',coalesce(v_missing,0),
    'realtime',jsonb_build_object(
      'publication_exists',exists(select 1 from pg_catalog.pg_publication where pubname='supabase_realtime'),
      'expected_tables',v_realtime_expected,
      'enabled_tables',v_realtime_enabled
    ),
    'push_queue',v_push,
    'external_runtime',jsonb_build_object(
      'status','not_observable_from_database',
      'message','سلامت اجرای Edge Function، زمان‌بند و سرویس‌دهنده بیرونی بدون endpoint پایش مستقل قابل تأیید نیست.'
    )
  );
end;
$$;
revoke all on function public.get_admin_system_health_v22() from public,anon;
grant execute on function public.get_admin_system_health_v22() to authenticated;

commit;
