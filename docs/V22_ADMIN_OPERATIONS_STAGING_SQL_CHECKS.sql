-- Read-only SQL smoke checks for V22. Run after V22 migration on Staging.
select to_regprocedure('public.set_admin_feature_flag_v22(text,boolean,text)') as feature_flag_rpc;
select singleton,environment,updated_at from public.patogh_runtime_environment_v22;
select to_regprocedure('public.get_admin_system_health_v22()') as system_health_rpc;
select feature_key,enabled,updated_at
from public.patogh_feature_flags_v14
where feature_key='batch4';
select action,entity_type,entity_id,created_at,payload
from public.audit_logs
where action='admin_feature_flag_changed'
order by created_at desc
limit 20;
select pubname,schemaname,tablename
from pg_catalog.pg_publication_tables
where pubname='supabase_realtime' and schemaname='public'
  and tablename in ('notifications','timeline_posts','stories','communities','chat_messages')
order by tablename;
select status,count(*)::bigint as item_count,min(created_at) as oldest_created_at
from public.push_delivery_queue
group by status order by status;
