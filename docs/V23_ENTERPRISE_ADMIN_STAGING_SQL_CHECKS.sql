-- V23 read-only Staging schema and permission checks.
select to_regprocedure('public.list_admin_enterprise_operations_v23(integer)') as admin_enterprise_list_rpc;
select to_regprocedure('public.review_admin_enterprise_entity_v23(text,uuid,text,text)') as enterprise_review_rpc;
select to_regprocedure('public.set_admin_sponsorship_active_v23(uuid,boolean,text)') as sponsorship_state_rpc;
select to_regprocedure('public.set_admin_corporate_request_hold_v23(uuid,text,text)') as corporate_hold_rpc;

select c.relname,c.relrowsecurity
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname in ('admin_enterprise_reviews_v23','admin_enterprise_holds_v23');

select tgname,tgenabled
from pg_trigger
where tgrelid='public.corporate_proposals'::regclass
  and tgname='trg_guard_admin_corporate_request_hold_v23'
  and not tgisinternal;

select has_table_privilege('authenticated','public.admin_enterprise_reviews_v23','INSERT') as client_can_insert_reviews,
       has_table_privilege('authenticated','public.admin_enterprise_holds_v23','UPDATE') as client_can_update_holds;

select action,entity_type,entity_id,created_at,payload
from public.audit_logs
where action in ('admin_enterprise_entity_reviewed','admin_sponsorship_state_changed',
                 'admin_corporate_request_hold','admin_corporate_request_release',
                 'admin_sponsorship_auto_paused_due_to_sponsor_review',
                 'admin_sponsorship_auto_paused_due_to_organization_review')
order by created_at desc
limit 30;

select status,count(*)::bigint as request_count
from public.corporate_requests
group by status order by status;

select schemaname,tablename,policyname,roles,cmd
from pg_policies
where schemaname='public'
  and tablename in ('admin_enterprise_reviews_v23','admin_enterprise_holds_v23')
order by tablename,policyname;
