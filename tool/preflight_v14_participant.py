#!/usr/bin/env python3
"""Static acceptance checks for the base participant experience in Patogh V14."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
checks = []

def read(path):
    p = ROOT / path
    return p.read_text(errors='ignore') if p.exists() else ''

def check(label, condition):
    checks.append((label, bool(condition)))

app = read('lib/state/app_state.dart')
platform = read('lib/services/platform_services.dart')
services_hub = read('lib/pages/services_hub_page.dart')
root_shell = read('lib/pages/root_shell.dart')
home = read('lib/pages/home_page.dart')
reservation = read('lib/pages/reservation_page.dart')
category = read('lib/pages/category_events_page.dart')
event_detail = read('lib/pages/event_detail_page.dart')
chat_page = read('lib/pages/chat_page.dart')
chat_room = read('lib/pages/chat_room_page.dart')
archive = read('lib/pages/archive_page.dart')
profile = read('lib/pages/profile_page.dart')
payment_success = read('lib/pages/payment_success_page.dart')
payment_return = read('lib/pages/payment_return_page.dart')
reminder = read('lib/pages/reservation_reminder_page.dart')
event_model = read('lib/models/patogh_event.dart')
migration = read('backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql')

check('Participant profile is reachable from approved Home header (not a fifth tab)', 'case UserRole.participant:' in root_shell and 'pages: [HomePage(), SocialHubPage(), ServicesHubPage(), GamePage()]' in root_shell and 'ProfilePage()' not in root_shell[root_shell.find('case UserRole.participant:'):] and "tooltip: 'پروفایل من'" in home and 'const ProfilePage()' in home)
check('Core participant services are not globally locked by Batch 3', "'رویدادها و رزرو'" in services_hub and 'final locked = _isLocked(item);' in services_hub and 'if (item.requiresBatch3 && !AppConfig.batch3ServicesEnabled)' in services_hub)
check('Home refresh reloads participant data and social modules', 'refreshParticipantHomeV14()' in home and 'fetchEvents()' in app and 'fetchCategoriesV6()' in app and 'fetchBannersV13()' in app)
check('Home refresh also refreshes enabled calendar, memory, surprise and memorial modules', 'v9State.loadRemoteData()' in app and 'v10State.loadRemoteData' in app and 'v11State.loadTimeData()' in app and 'v11State.loadMemorials()' in app)
check('Connected home does not use bundled mock categories', 'if (!AppConfig.useSupabase)' in home and 'mock.categories' in home)
check('Reservation screen uses selected city and a live location picker', '_matchesSelectedCity(event)' in reservation and 'IranLocationPickerPage' in reservation and 'appState.selectedCity' in reservation)
check('Category events refresh and filter by selected city', 'AnimatedBuilder' in category and '_matchesCity(event.area, appState.selectedCity)' in category)
check('Empty category and event states are handled', 'activeCategories.isEmpty' in reservation and 'cityEvents.isEmpty' in reservation)
check('Event model carries lifecycle state for archive/detail booking safety', 'final String lifecycleStatus;' in event_model and "map['lifecycle_status']" in event_model and "event.lifecycleStatus == 'full'" in event_detail)
check('Paid payment success refreshes server reservation instead of calling reserve RPC again', 'if (AppConfig.useSupabase)' in payment_success and 'refreshParticipantHomeV14()' in payment_success and 'await appState.payAndReserve(widget.event.id)' in payment_success)
check('Payment return refreshes participant reservations after verified payment', 'refreshParticipantHomeV14()' in payment_return)
check('Reservation cancellation waits for server success and uses protected RPC', 'cancel_my_reservation_v14' in migration and 'await PlatformServices.cancelReservation(eventId);' in app and 'reservedIds.remove(eventId);' in app)
check('Paid reservation cancellation cannot bypass refund reconciliation', 'PAID_RESERVATION_CANCELLATION_REQUIRES_REFUND' in migration and 'PAYMENT_RECONCILIATION_REQUIRED' in migration)
check('Direct client reservation writes are revoked', 'revoke all on public.reservations from public, anon, authenticated;' in migration and 'grant select on public.reservations to authenticated;' in migration and 'create policy reservations_self_select_v14' in migration)
check('New/renewed reservations are limited to public bookable events', 'guard_public_reservation_event_v14' in migration and 'EVENT_NOT_PUBLIC_FOR_BOOKING' in migration and 'trg_guard_public_reservation_event_v14' in migration)
check('Paid payment intents are limited to public bookable events', 'guard_public_event_payment_intent_v14' in migration and 'EVENT_NOT_PUBLIC_FOR_PAYMENT' in migration and 'trg_guard_public_event_payment_intent_v14' in migration)
check('Check-in and ratings reject unsettled paid reservations', 'RESERVATION_PAYMENT_NOT_SETTLED' in migration and "r.payment_status in ('not_required','paid')" in migration)
integration_migration = read('backend/supabase/migrations/20261215200000_v14_cross_role_integration_hardening.sql')
public_feed_query = platform[platform.find('static Future<List<PatoghEvent>> fetchEvents'):platform.find('static Future<Map<String, dynamic>?> fetchPublicEventVenueInfoV15')]
check('Public event feed selects only public fields plus opaque venue/space identifiers', "venue_id,venue_space_id" in public_feed_query and 'exact_location_note' not in public_feed_query and 'exact_address' not in public_feed_query)
check('Opaque venue/space identifiers are granted only as explicit authenticated columns', 'grant select (venue_id, venue_space_id)' in integration_migration)
check('Exact event location is returned only through an authorized RPC', 'get_my_event_private_location_v14' in migration and 'EVENT_LOCATION_ACCESS_DENIED' in migration and 'fetchEventPrivateLocationV14' in platform)
check('Private event addresses are not broadcast through direct Realtime', "'patogh_events'," not in platform[platform.find('subscribeToSharedData'):platform.find('subscribeToChatMessagesV12')] and 'alter publication supabase_realtime drop table public.patogh_events' in migration and "'event_feed'" in migration)
check('Participant archive is server-backed and linked from Profile', 'list_my_event_history_v14' in migration and 'fetchMyEventHistoryV14' in platform and 'const ArchivePage()' in profile)
check('Event discussion is server-backed', 'event_discussions_v14' in migration and 'add_event_discussion_v14' in migration and 'addEventDiscussionV14' in platform and 'fetchEventEngagementV14' in event_detail)
check('Event ratings require verified attendance and event completion', 'event_ratings_v14' in migration and 'VERIFIED_ATTENDANCE_REQUIRED' in migration and 'upsert_event_rating_v14' in migration and 'upsertEventRatingV14' in event_detail)
check('Feedback center uses server attendance and hides demo entities in connected mode', 'fetchMyEventHistoryV14()' in read('lib/pages/feedback_center_page.dart') and 'AppConfig.useSupabase' in read('lib/pages/feedback_center_page.dart') and 'venue-roshan' not in read('lib/pages/feedback_center_page.dart')[read('lib/pages/feedback_center_page.dart').find('Widget _buildRemote'):read('lib/pages/feedback_center_page.dart').find('Widget _stat')])
check('Post-event feedback uses one atomic verified server RPC in connected mode', 'submitEventFeedbackBundleV25' in read('lib/pages/post_event_feedback_page.dart') and '_submitRemote' in read('lib/pages/post_event_feedback_page.dart') and 'addFeedback' not in read('lib/pages/post_event_feedback_page.dart')[read('lib/pages/post_event_feedback_page.dart').find('Future<void> _submitRemote'):read('lib/pages/post_event_feedback_page.dart').find('Widget _buildDemo')])
check('Connected reputation page does not display bundled demo scores', 'if (AppConfig.useSupabase)' in read('lib/pages/reputation_page.dart') and 'داده‌های تأییدشده سرور' in read('lib/pages/reputation_page.dart'))
check('Event engagement changes use a safe realtime pulse', "'event_engagement'" in migration and "'event_feed'" in migration and 'lastRealtimeTables.contains(\'event_engagement\')' in event_detail)
check('Chat room list is server-backed and includes historical authorized rooms', 'list_my_chat_rooms_v14' in migration and 'fetchMyChatRoomsV14' in platform and 'fetchMyChatRoomsV14()' in chat_page)
check('Event chat access rejects pending/failed paid reservations', "r.payment_status in ('not_required','paid')" in migration and 'can_access_chat_room_v12' in migration)
check('Connected chat does not fabricate a welcome message', 'if (AppConfig.useSupabase) return chats[roomId] ?? const <ChatMessage>[];' in app and 'هنوز پیامی در این گفت‌وگو ثبت نشده است' in chat_room)
check('Chat sending and room access errors are handled in UI', '_loadError' in chat_room and 'ارسال پیام انجام نشد' in chat_room and 'تلاش دوباره' in chat_page)
check('Favorites update local state only after remote persistence', 'await PlatformServices.setFavorite(eventId, becomingFavorite);' in app and 'ذخیره علاقه‌مندی انجام نشد' in read('lib/widgets/event_card.dart'))
check('Reservation cancellation UI confirms and reports server errors', 'showDialog<bool>' in reminder and 'لغو رزرو انجام نشد' in reminder)
check('Reservation cancellation is closed after event start/completion', 'EVENT_CANCELLATION_CLOSED' in migration and "v_event_status not in ('booking_open','full','cancelled')" in migration and '_canCancelRemote' in reminder)
check('Fresh unauthenticated startup avoids authenticated Data API reads', 'if (loggedIn) {' in app[app.find('loggedIn = PlatformServices.hasRemoteSession'):app.find('if (loggedIn) {\n        final remoteProfile')])
check('OTP login refreshes participant feed after session creation', 'await refreshParticipantHomeV14();' in app[app.find('Future<void> verifyOtp'):app.find('Future<void> resendOtp')])

# Migration envelope and basic lexical balance (comments/quoted strings stripped first).
check('Participant migration has transaction boundaries', migration.lstrip().startswith('--') and '\nbegin;' in migration and migration.strip().endswith('commit;'))
check('Participant migration has balanced dollar quotes', migration.count('$$') % 2 == 0)
lexical = re.sub(r'--[^\n]*', '', migration)
lexical = re.sub(r"'(?:''|[^'])*'", "''", lexical)
check('Participant migration has balanced parentheses', lexical.count('(') == lexical.count(')'))

failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(('PASS' if ok else 'FAIL') + ': ' + label)
print(f'\nRESULT: {len(checks)-len(failed)}/{len(checks)} participant static checks passed')
if failed:
    raise SystemExit(1)
