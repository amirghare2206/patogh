#!/usr/bin/env python3
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(name: str, ok: bool, detail: str = '') -> None:
    checks.append((name, bool(ok), detail))

v24 = (ROOT / 'backend/supabase/migrations/20261217210000_v24_five_role_integration_hardening.sql').read_text(encoding='utf-8')
v25_path = ROOT / 'backend/supabase/migrations/20261217230000_v25_market_readiness_attendance_reputation.sql'
v25 = v25_path.read_text(encoding='utf-8')
profile = (ROOT / 'lib/pages/profile_page.dart').read_text(encoding='utf-8')
app_state = (ROOT / 'lib/state/app_state.dart').read_text(encoding='utf-8')
role_panel = (ROOT / 'lib/widgets/role_operations_panel.dart').read_text(encoding='utf-8')
feedback = (ROOT / 'lib/pages/post_event_feedback_page.dart').read_text(encoding='utf-8')
feedback_center = (ROOT / 'lib/pages/feedback_center_page.dart').read_text(encoding='utf-8')
role_rep = (ROOT / 'lib/pages/role_reputation_dashboard_page.dart').read_text(encoding='utf-8')
admin_review = (ROOT / 'lib/pages/admin/admin_role_review_moderation_page.dart').read_text(encoding='utf-8')
admin_enterprise = (ROOT / 'lib/pages/admin/admin_enterprise_operations_page.dart').read_text(encoding='utf-8')
category_admin = (ROOT / 'lib/pages/admin/category_management_page.dart').read_text(encoding='utf-8')
public_release = (ROOT / 'tool/public_release_preflight.py').read_text(encoding='utf-8')
platform = (ROOT / 'lib/services/platform_services.dart').read_text(encoding='utf-8')

check('V24 lifecycle SQL has no escaped literal newline', r'\\n' not in v24)
check('V24 lifecycle override is present and admin is restricted to moderation',
      'create or replace function public.transition_event_lifecycle_v14' in v24 and
      "if p_role='admin' and v_admin" in v24)
check('V25 migration is transaction-wrapped', v25.lstrip().startswith('--') and 'begin;' in v25[:500] and v25.rstrip().endswith('commit;'))
check('V25 migration has no escaped literal newline', r'\\n' not in v25)
check('V25 attendee helper is fail-closed and per-attendee',
      'has_verified_event_attendance_v25' in v25 and
      'ai.attendee_user_id=p_user_id' in v25 and
      'not exists(select 1 from public.event_attendee_checkins_v24 any_ai' in v25)
check('Role-review submission and reviewable targets use attendee-level verification',
      v25.count('has_verified_event_attendance_v25(p_event_id,v_uid)') >= 2 and
      'ai.attendee_user_id<>v_uid' in v25 and
      'create or replace function public.list_my_reviewable_targets_v16' in v25)
check('Event engagement can_rate uses attendee-level verification',
      'create or replace function public.list_event_engagement_v14' in v25 and
      'public.has_verified_event_attendance_v25(p_event_id,v_uid)' in v25)
check('Event and venue feedback use attendee-level verification',
      'create or replace function public.upsert_event_rating_v14' in v25 and
      'create or replace function public.upsert_verified_venue_feedback_v14' in v25 and
      v25.count('public.has_verified_event_attendance_v25(p_event_id,v_uid)') >= 4)
check('Event and venue feedback are submitted atomically',
      'submit_event_feedback_bundle_v25' in v25 and
      'PlatformServices.submitEventFeedbackBundleV25' in feedback and
      'submit_event_feedback_bundle_v25' in platform and
      'upsertEventRatingV14(' not in feedback and
      'submitVerifiedVenueFeedbackV14(' not in feedback)
check('Venue score is optional for online/no-venue events',
      'bool _selectedHasVenue = false' in feedback and
      'if (_selectedHasVenue)' in feedback and
      "'venue_id',e.venue_id" in v24 and
      'int? venueScore' in platform)
check('Role-review realtime module is registered and triggers exist',
      "'role_reviews'" in v25 and
      "('role_reviews_v16','role_reviews')" in v25 and
      "'role_reviews': 'role_reviews_v16'" in app_state)
check('New enterprise tables emit Realtime pulses',
      "('organization_invoices','enterprise')" in v25 and
      "('admin_enterprise_holds_v23','enterprise')" in v25 and
      "('admin_enterprise_reviews_v23','enterprise')" in v25)
check('Role reputation dashboard refreshes on cross-role review changes',
      "'role_reviews_v16'" in role_rep and 'appState.addListener(_onSharedDataChanged)' in role_rep)
check('Admin moderation queue refreshes on review changes',
      "'role_reviews_v16'" in admin_review and 'appState.addListener(_onSharedDataChanged)' in admin_review)
check('Admin enterprise view refreshes on enterprise changes',
      "lastRealtimeTables.contains('organizations')" in admin_enterprise and
      'appState.addListener(_onSharedDataChanged)' in admin_enterprise)
check('Feedback pages refresh after ratings as well as attendance',
      "'event_engagement'" in feedback_center and "'event_engagement'" in feedback)
check('Local-only XP/passport/badges are not exposed in connected builds',
      "if (!AppConfig.useSupabase) ...[" in profile and
      'گذرنامه، چالش و مسیر (دمو)' in profile and
      'مدال‌ها و افتخارات (دمو)' in profile)
check('Production profile exposes real archive, calendar, feedback and dependents pages',
      "'تقویم شخصی'" in profile and "'آرشیو پاتوق‌ها و علاقه‌مندی‌ها'" in profile and
      "'اعتبار، حضور و بازخورد'" in profile and "'فرزندان و افراد تحت سرپرستی'" in profile)
check('No fabricated default event popularity is returned',
      'int? popularityForEvent(String eventId) => eventPopularity[eventId];' in app_state and
      'if (popularity != null)' in (ROOT / 'lib/pages/event_detail_page.dart').read_text(encoding='utf-8'))
check('Category state changes only after the server RPC succeeds',
      app_state.find('await PlatformServices.toggleCategoryV6(categoryId, nextActive);') <
      app_state.find('categories[index] = categories[index].copyWith(isActive: nextActive);'))
check('Five-role check-in remains attendee-specific in the operational UI',
      'recordEventAttendeeCheckinV24' in role_panel and '_checkin(id, attendee)' in role_panel)
check('Admin-wide operations redact dependent pickup contacts',
      "'pickup_contacts',case when p_role='admin' then '[]'::jsonb else pickup_contacts end" in v24)
check('Public release requires V25 Staging acceptance',
      'PATOGH_V25_MARKET_READINESS_STAGING_VERIFIED' in (ROOT / 'tool/public_release_preflight.py').read_text(encoding='utf-8') and
      all('PATOGH_V25_MARKET_READINESS_STAGING_VERIFIED' in (ROOT / '.github/workflows' / f).read_text(encoding='utf-8') for f in ['build-public-android.yml','build-public-ios.yml','build-market-release.yml']))
check('Legacy attendance fallback cannot treat a guardian/group reservation as self attendance',
      'r.participant_user_id is null' in v25 and 'r.dependent_id is null' in v25 and
      'reservation_dependents_v17 rd' in v25)
check('Corporate proposal notifications reach organization decision-makers and fail safely for legacy rows',
      'recipients.user_id' in v24 and 'if v_proposal.proposer_user_id is not null then' in v24)
check('Sponsored invitation response notifies sponsor owner and event host',
      'sponsored_invitation_response' in v24 and 'select v_sponsor.owner_user_id as user_id' in v24 and 'select v_e.host_id' in v24)
check('Category admin reports remote persistence failure',
      '_toggleCategory(context, category.id)' in category_admin and 'تغییر وضعیت سربرگ ذخیره نشد' in category_admin)
check('Public release verification list includes V25 exactly once in both lists',
      public_release.count('PATOGH_V25_MARKET_READINESS_STAGING_VERIFIED') == 2)
check('Unified preflight excludes recursive self-invocation',
      "path.name != 'preflight_all.py'" in (ROOT / 'tool/preflight_all.py').read_text(encoding='utf-8'))

# Lightweight SQL lexical checks for the two newest migrations.
for label, text in [('V24', v24), ('V25', v25)]:
    check(f'{label} SQL has balanced dollar quotes', text.count('$$') % 2 == 0)
    check(f'{label} SQL has balanced parentheses', text.count('(') == text.count(')'))

failed = [item for item in checks if not item[1]]
for name, ok, detail in checks:
    print(f"{'PASS' if ok else 'FAIL'} | {name}" + (f' | {detail}' if detail else ''))
print(f'RESULT: {len(checks)-len(failed)}/{len(checks)} checks passed')
if failed:
    sys.exit(1)
