-- PATOGH V25 non-destructive Staging smoke checks.
-- Run only after V24 and V25 migrations have both committed on Staging.

select 'function_exists' as check_type, fn_name,
       to_regprocedure(fn_signature) is not null as passed
from (values
  ('per-attendee attendance helper','public.has_verified_event_attendance_v25(text,uuid)'),
  ('atomic event feedback','public.submit_event_feedback_bundle_v25(text,integer,integer,text)'),
  ('V24 role operations','public.get_my_role_operations_v24(text)'),
  ('per-attendee check-in','public.record_event_attendee_checkin_v24(text,uuid,uuid,uuid,boolean,text)'),
  ('participant history','public.list_my_event_history_v14()'),
  ('role review submission','public.submit_role_review_v19(text,uuid,text,text,jsonb,text,text,text)'),
  ('reviewable targets','public.list_my_reviewable_targets_v16()'),
  ('event engagement','public.list_event_engagement_v14(text)'),
  ('event rating','public.upsert_event_rating_v14(text,integer,text)'),
  ('venue feedback','public.upsert_verified_venue_feedback_v14(text,integer,text)'),
  ('corporate proposal decision','public.decide_corporate_proposal_v14(uuid,text)'),
  ('sponsored invite response','public.respond_sponsored_invitation_v14(uuid,text)')
) as expected(fn_name,fn_signature);

select 'realtime_module' as check_type, module_key, revision, updated_at
from public.module_sync_pulses_v14
where module_key in ('role_reviews','enterprise','sponsorship','event_operations')
order by module_key;

select 'trigger_exists' as check_type, table_name, trigger_name,
       exists(
         select 1 from pg_trigger t
         where t.tgrelid=format('public.%I',table_name)::regclass
           and t.tgname=trigger_name and not t.tgisinternal
       ) as passed
from (values
  ('role_reviews_v16','trg_sync_pulse_role_reviews_v16'),
  ('role_review_flags_v16','trg_sync_pulse_role_review_flags_v16'),
  ('role_review_appeals_v17','trg_sync_pulse_role_review_appeals_v17'),
  ('role_review_moderation_history_v17','trg_sync_pulse_role_review_moderation_history_v17'),
  ('organization_invoices','trg_sync_pulse_organization_invoices'),
  ('admin_enterprise_holds_v23','trg_sync_pulse_admin_enterprise_holds_v23'),
  ('admin_enterprise_reviews_v23','trg_sync_pulse_admin_enterprise_reviews_v23'),
  ('event_attendee_checkins_v24','trg_sync_event_attendee_checkins_v24')
) as expected(table_name,trigger_name);

select 'rls_enabled' as check_type, c.relname as table_name, c.relrowsecurity as rls_enabled
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public'
  and c.relname in (
    'event_attendee_checkins_v24','role_reviews_v16','role_review_flags_v16',
    'role_review_appeals_v17','organization_invoices','admin_enterprise_holds_v23'
  )
order by c.relname;

-- Behavioral checks requiring real accounts are in V25_FIVE_ROLE_TEST_PLAN_FA.md.
