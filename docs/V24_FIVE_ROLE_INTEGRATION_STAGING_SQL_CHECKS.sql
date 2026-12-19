-- V24 read-only Staging checks. Run after V24 migration.
select to_regprocedure('public.get_my_role_operations_v24(text)') as role_operations_rpc;
select to_regprocedure('public.record_event_attendee_checkin_v24(text,uuid,uuid,uuid,boolean,text)') as attendee_checkin_rpc;
select to_regprocedure('public.record_event_checkin_v14(text,uuid,boolean,text)') as legacy_checkin_adapter;
select to_regprocedure('public.list_my_event_history_v14()') as participant_history_rpc;
select to_regprocedure('public.decide_corporate_proposal_v14(uuid,text)') as corporate_decision_rpc;
select to_regprocedure('public.invite_sponsored_user_v14(uuid,uuid,integer)') as sponsorship_invite_rpc;
select to_regprocedure('public.respond_sponsored_invitation_v14(uuid,text)') as sponsorship_response_rpc;

select c.relname,c.relrowsecurity
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname='event_attendee_checkins_v24';

select schemaname,tablename,policyname,roles,cmd
from pg_policies
where schemaname='public' and tablename='event_attendee_checkins_v24';

select tgname,tgenabled
from pg_trigger
where not tgisinternal and tgrelid in (
  'public.event_sponsorships'::regclass,
  'public.sponsors'::regclass,
  'public.organizations'::regclass,
  'public.patogh_events'::regclass,
  'public.event_attendee_checkins_v24'::regclass
)
order by tgrelid::regclass::text,tgname;

select has_table_privilege('authenticated','public.event_attendee_checkins_v24','SELECT') as client_can_select,
       has_table_privilege('authenticated','public.event_attendee_checkins_v24','INSERT') as client_can_insert,
       has_table_privilege('authenticated','public.event_attendee_checkins_v24','UPDATE') as client_can_update,
       has_table_privilege('authenticated','public.event_attendee_checkins_v24','DELETE') as client_can_delete;

select status,count(*)::bigint as invitation_count
from public.sponsored_invitations
group by status order by status;

select action,entity_type,entity_id,created_at,payload
from public.audit_logs
where action in (
  'corporate_proposal_decided',
  'sponsored_invitations_cancelled_on_pause',
  'admin_sponsorship_auto_paused_due_to_sponsor_review',
  'admin_sponsorship_auto_paused_due_to_organization_review',
  'sponsorship_auto_paused_by_event_lifecycle'
)
order by created_at desc limit 50;

select count(*)::bigint as attendee_checkin_rows,
       count(distinct reservation_id)::bigint as reservations_with_attendee_checkins
from public.event_attendee_checkins_v24;
