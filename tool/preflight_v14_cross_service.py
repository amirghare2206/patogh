#!/usr/bin/env python3
"""Static acceptance checks for cross-service consistency across the four operational roles."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
def read(path: str) -> str:
    file = ROOT / path
    return file.read_text(errors='ignore') if file.exists() else ''

r9 = read('backend/supabase/migrations/20261215230000_v14_cross_service_consistency_hardening.sql')
venue = read('backend/supabase/migrations/20261215210000_v14_organizer_venue_booking_requests.sql')
services = read('lib/services/platform_services.dart')
app_state = read('lib/state/app_state.dart')
role_ops = read('lib/widgets/role_operations_panel.dart')
conference_page = read('lib/pages/conference_center_page.dart')
social_page = read('lib/pages/social_links_page.dart')
public_profile = read('lib/pages/professional_public_profile_page.dart')
app_config = read('lib/config/app_config.dart')
services_hub = read('lib/pages/services_hub_page.dart')
ecosystem = read('lib/pages/ecosystem_hub_page.dart')
home = read('lib/pages/home_page.dart')
profile = read('lib/pages/profile_page.dart')
app = read('lib/app.dart')
games = read('lib/pages/game_page.dart')
game_detail = read('lib/pages/game_detail_page.dart')
release_preflight = read('tool/public_release_preflight.py')

checks = []
def check(label, condition):
    checks.append((label, bool(condition)))

check('R9 migration exists, is transaction-wrapped and has balanced dollar quotes',
      r9.startswith('--') and 'begin;' in r9 and r9.rstrip().endswith('commit;') and r9.count('$$') % 2 == 0)
check('Rejected/cancelled events release accepted venue bookings and detach the venue',
      "if r.status='accepted' then" in r9 and 'set venue_id=null' in r9 and 'venue_space_id=null' in r9)
check('Released venue restores the organizer pre-booking address, area and duration',
      all(x in r9 for x in ['exact_address=r.previous_exact_address','area=r.previous_area','duration_minutes=r.previous_duration_minutes']))
check('Venue release is audited and notifies both organizer and venue owner',
      'venue_booking_cancelled_with_event' in r9 and r9.count('insert into public.notifications(user_id,title,body,data)') >= 2)
check('Regular reservation trigger blocks conference events with a dedicated error',
      'CONFERENCE_USE_TICKET_REGISTRATION_ONLY' in r9 and "event_mode,'community') in ('private_family','conference')" in r9)
check('Event-reservation payment intents cannot be created for conference events',
      'guard_public_event_payment_intent_v14' in r9 and 'CONFERENCE_USE_TICKET_REGISTRATION_ONLY' in r9)
check('Conference registrations are included in the shared event capacity counter',
      'conference_registrations cr' in r9 and "cr.registration_status='active'" in r9 and 'reserved_count=v_count' in r9)
check('Conference registration capacity changes have a database trigger',
      'trg_sync_conference_registration_capacity_v14' in r9 and 'on public.conference_registrations' in r9)
check('Conference capacity trigger listens to registration_status changes, not a nonexistent status column',
      'update of registration_status,event_id or delete on public.conference_registrations' in r9)
check('Conference registration is blocked after the event booking window closes',
      'CONFERENCE_REGISTRATION_CLOSED' in r9 and "v_event.lifecycle_status not in ('booking_open','full')" in r9)
check('Participants can cancel free conference registrations before start and capacity is released',
      'cancel_my_conference_registration_v14' in r9 and 'CONFERENCE_CANCELLATION_CLOSED' in r9 and 'trg_sync_conference_registration_capacity_v14' in r9)
check('Paid or already checked-in conference registrations cannot be cancelled without a refund flow',
      'CONFERENCE_PAID_TICKET_CANCELLATION_NOT_ENABLED' in r9 and 'CONFERENCE_ALREADY_CHECKED_IN' in r9)
check('Cancelling/rejecting a conference event cancels its registrations, releases capacity and notifies attendees',
      'cancel_conference_registrations_on_event_cancel_v14' in r9 and 'trg_cancel_conference_registrations_on_event_cancel_v14' in r9 and 'conference_cancelled' in r9)
check('Cancelling/rejecting a normal event cancels free reservations and notifies attendees',
      'cancel_free_reservations_on_event_cancel_v14' in r9 and 'trg_cancel_free_reservations_on_event_cancel_v14' in r9 and 'event_reservation_cancelled' in r9)
check('Paid/pending ordinary or conference registrations block cancellation until refund reconciliation',
      'EVENT_HAS_PAID_OR_PENDING_RESERVATIONS_REFUND_REQUIRED' in r9 and 'EVENT_HAS_PAID_CONFERENCE_REGISTRATIONS_REFUND_REQUIRED' in r9)
check('Operations UI explains why paid/pending reservations block event cancellation',
      'EVENT_HAS_PAID_OR_PENDING_RESERVATIONS_REFUND_REQUIRED' in role_ops and 'وضعیت پرداخت/بازپرداخت تعیین تکلیف شود' in role_ops)
check('Conference Center exposes cancellation only for active free tickets before event start',
      'cancelMyConferenceRegistrationV14' in conference_page and "registration['event_lifecycle_status']" in conference_page and "registration['checked_in_at'] == null" in conference_page)
check('Conference check-in requires active owner/coordinator roles and allowed staff scopes',
      'checkin_conference_registration_v14' in r9 and "s.staff_role in ('manager','coordinator','checkin_only')" in r9 and "ur.role='coordinator' and ur.status='active'" in r9)
check('Conference finance/support staff are not granted check-in by the R9 permission predicate',
      "s.staff_role in ('manager','coordinator','checkin_only')" in r9 and "staff_role in ('manager','coordinator','checkin_only','finance','support')" not in r9)
check('Conference check-in writes audit and sends attendee notification',
      'conference_checkin_updated' in r9 and "'ورود شما به همایش ثبت شد'" in r9)
check('Role operations combines reservations and conference registrations in one attendee feed',
      'get_my_role_operations_v14' in r9 and "'registration_type',x.registration_type" in r9 and "'conference'::text as registration_type" in r9)
check('Role operations UI supports conference check-in from the unified attendee list',
      "registrationType == 'conference'" in role_ops and '_checkinConference(registrationCode)' in role_ops)
check('Role operations refreshes when conference registrations change',
      "'conference_registrations'" in role_ops)
check('Conference list check-in hint follows the same allowed role matrix',
      'list_conferences_v14_legacy_r9' in r9 and "'checkin_only'" in r9 and "'finance','support'" not in r9)
check('Conference management writes are protected by active-owner triggers on details, tiers, speakers and sessions',
      all(x in r9 for x in ['guard_conference_management_active_role_v14','trg_guard_conference_details_owner_v14','trg_guard_conference_tiers_owner_v14','trg_guard_conference_speakers_owner_v14','trg_guard_conference_sessions_owner_v14']))
check('Conference management UI trusts server-authorized can_manage and can_checkin only',
      "final canManage = conference['can_manage'] == true" in conference_page and "final canCheckin = conference['can_checkin'] == true" in conference_page and "conference['is_host'] == true" not in conference_page)
check('Conference Center hides the manual check-in action from users with no check-in permission',
      "_conferences.any((conference) => conference['can_checkin'] == true)" in conference_page)
check('Conference registration capacity guard accounts for legacy ordinary reservations',
      'v_active_count' in r9 and 'CONFERENCE_CAPACITY_FULL' in r9 and 'public.reservations r' in r9)
check('Conference list suppresses registration/check-in actions outside the valid lifecycle window',
      "'{registration_open}'" in r9 and "e.lifecycle_status in ('booking_open','full','in_progress')" in r9)
check('Normal public event feed excludes conference events',
      ".neq('event_mode', 'conference')" in services)
check('Discovery filters conference events from the generic reservation recommendations',
      'discover_experiences_v14_unfiltered_r9' in r9 and "e.event_mode='conference'" in r9)
check('Discovery interaction RPC rejects conference event IDs',
      "e.event_mode<>'conference'" in r9)
check('Social-link CRUD uses the authenticated owner account and server table',
      all(x in services for x in ['fetchMySocialLinksV14','createSocialLinkV14','updateSocialLinkVisibilityV14','deleteSocialLinkV14']))
check('Social links are loaded, persisted and refreshed by AppState',
      all(x in app_state for x in ['refreshSocialLinksV14','createSocialLinkV14','updateSocialLinkVisibilityV14','deleteSocialLinkV14']))
check('Social links are included in the account Realtime subscription',
      "'social_links'" in services and "changed.contains('social_links')" in app_state)
check('Social links page supports refresh, visibility changes and deletion',
      all(x in social_page for x in ['_refresh','_setVisibility','_remove','حذف لینک']))
check('Public professional profiles read only links visible through the RLS view',
      'fetchVisibleSocialLinksV14' in public_profile and 'شبکه‌های اجتماعی مجاز' in public_profile)
check('Social-link visibility view supports public/shared-event/circle/mutual/private scopes',
      all(x in r9 for x in ["sl.visibility='public'","sl.visibility='shared_event'","sl.visibility='circle'","sl.visibility='mutual'","sl.user_id=auth.uid()"]))
check('Social-link visibility view hides links when either user has blocked the other',
      r9.count('from public.user_blocks b') >= 4 and 'visible_social_links_v14' in r9)
check('Social-link view is authenticated-only and direct table writes remain owner-scoped',
      'grant select on public.visible_social_links_v14 to authenticated' in r9 and 'create policy social_links_owner_all_v14' in r9)
check('Social links table is added to Supabase Realtime publication',
      "alter publication supabase_realtime add table public.social_links" in r9)
check('Batch 1 and Batch 2 have independent fail-closed configuration flags',
      all(x in app_config for x in ['batch1ServicesEnabled','batch2ServicesEnabled','defaultValue: false']))
check('Service hub uses independent Batch 1/2/3/4 gates',
      all(x in services_hub for x in ['requiresBatch1','requiresBatch2','requiresBatch3','requiresBatch4','batch1ServicesEnabled','batch2ServicesEnabled']))
check('Ecosystem hub independently gates Batch 1/2/3/4 service groups',
      all(x in ecosystem for x in ['batch1ServicesEnabled','batch2ServicesEnabled','batch3ServicesEnabled','batch4ServicesEnabled']))
check('Home banners respect Batch 1 and Batch 2 activation in list and navigation',
      all(x in home for x in ['_bannerDestinationEnabled','batch1ServicesEnabled','batch2ServicesEnabled']) and
      'when !AppConfig.useSupabase || AppConfig.batch1ServicesEnabled' in home and
      'when !AppConfig.useSupabase || AppConfig.batch2ServicesEnabled' in home and
      "'private_events' || 'memories' || 'calendar' || 'surprise' => null" in home)
check('Profile exposes persistent social links and gates Batch 1 shortcuts',
      'SocialLinksPage()' in profile and 'batch1ServicesEnabled' in profile)
check('Notification deep links cannot bypass Batch 1/2 feature gates',
      'destinationEnabled' in app and 'batch1ServicesEnabled' in app and 'batch2ServicesEnabled' in app)
check('Chess/backgammon require Batch 4 only, independent of Batch 3',
      'batch4ServicesEnabled' in games and 'batch3ServicesEnabled' not in games and 'batch4ServicesEnabled' in game_detail)
check('Public release requires independent Batch 1/2/3/4 real Staging gates',
      all(x in release_preflight for x in ['PATOGH_BATCH1_STAGING_VERIFIED','PATOGH_BATCH2_STAGING_VERIFIED','PATOGH_BATCH3_STAGING_VERIFIED','PATOGH_BATCH4_STAGING_VERIFIED']))
check('Public release requires a separate real four-role cross-service Staging acceptance gate',
      'PATOGH_CROSS_SERVICE_STAGING_VERIFIED' in release_preflight)
check('R9 source and integration checks are referenced in the Staging runbooks',
      'V14_CROSS_SERVICE_STAGING_SQL_CHECKS.sql' in read('docs/V14_CROSS_SERVICE_AUDIT_R9_FA.md'))

passed = sum(ok for _, ok in checks)
for label, ok in checks:
    print(('PASS' if ok else 'FAIL') + ': ' + label)
print(f'\nRESULT: {passed}/{len(checks)} cross-service static checks passed')
if passed != len(checks):
    raise SystemExit(1)
