-- PATOGH V26 Staging-only checks. Run after V24, V25 and V26.
-- These queries are read-only and do not expose private row contents.

select module_key, revision, updated_at
from public.module_sync_pulses_v14
where module_key in ('social','enterprise','sponsorship','role_reviews')
order by module_key;

select c.relname as table_name, t.tgname as trigger_name
from pg_trigger t
join pg_class c on c.oid=t.tgrelid
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and not t.tgisinternal
  and t.tgname in (
    'trg_sync_pulse_v26_moderation_reports',
    'trg_sync_pulse_v26_corporate_requests',
    'trg_sync_pulse_v26_corporate_proposals',
    'trg_sync_pulse_v26_organizations',
    'trg_sync_pulse_v26_organization_members',
    'trg_sync_pulse_v26_sponsors',
    'trg_sync_pulse_v26_event_sponsorships',
    'trg_sync_pulse_v26_sponsored_invitations'
  )
order by c.relname;

select p.proname, pg_get_function_identity_arguments(p.oid) as arguments
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and p.proname='notify_legacy_corporate_proposal_owner_v26';

select tgname, pg_get_triggerdef(oid)
from pg_trigger
where tgname='trg_notify_legacy_corporate_proposal_owner_v26'
  and not tgisinternal;
