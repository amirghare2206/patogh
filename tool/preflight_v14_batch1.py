#!/usr/bin/env python3
"""Static preflight for Patogh V14 Batch 1 (calendar/push + memories/private invites)."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(label: str, condition: bool) -> None:
    checks.append((label, bool(condition)))


def read(rel: str) -> str:
    p = ROOT / rel
    return p.read_text(encoding="utf-8") if p.exists() else ""

m15_path = ROOT / "backend/supabase/migrations/20261214150000_v14_push_circle_calendar_feeds.sql"
m16_path = ROOT / "backend/supabase/migrations/20261214160000_v14_memories_private_events.sql"
m15, m16 = read(str(m15_path.relative_to(ROOT))), read(str(m16_path.relative_to(ROOT)))
svc = read("lib/services/platform_services.dart")
state11 = read("lib/state/v11_state.dart")
state9 = read("lib/state/v9_state.dart")
services_hub = read("lib/pages/services_hub_page.dart")
root_shell = read("lib/pages/root_shell.dart")
admin_dashboard = read("lib/pages/admin/admin_dashboard_page.dart")
home_page = read("lib/pages/home_page.dart")
app = read("lib/app.dart")
media_acl = read("backend/supabase/functions/get-media-url/index.ts")
push_worker = read("backend/supabase/functions/push-send/index.ts")
calendar_worker = read("backend/supabase/functions/sync-calendar-feeds/index.ts")
config = read("backend/supabase/config.toml")
private_ui = read("lib/pages/private_events_page.dart")
memory_ui = read("lib/pages/event_memories_page.dart")
android_manifest = read("android/app/src/main/AndroidManifest.xml")
android_activity = read("android/app/src/main/kotlin/ir/patogh/app/MainActivity.kt")
web_sw = read("web/firebase-messaging-sw.js")
web_workflow = read(".github/workflows/build-staging-web.yml")
apk_workflow = read(".github/workflows/build-staging-apk.yml")

# Migration integrity and scope.
check("calendar/push migration exists", m15_path.exists())
check("memories/private invitation migration exists", m16_path.exists())
for label, sql in [("calendar/push", m15), ("memories/private", m16)]:
    check(f"{label} migration begins transaction", bool(re.search(r"\bbegin;", sql, re.I)))
    check(f"{label} migration commits transaction", bool(re.search(r"commit;\s*$", sql, re.I)))
check("batch 1 memory migration contains no conference implementation", "conference_registrations" not in m16.lower() and "conference" not in m16.lower())
check("later batch migrations are not included", not (ROOT / "backend/supabase/migrations/20261214170000_v14_surprise_golrizon.sql").exists() and not (ROOT / "backend/supabase/migrations/20261214180000_v14_sponsorship_enterprise.sql").exists())

for fn in [
    "list_calendar_sources_v14", "upsert_calendar_source_v14",
    "list_sports_seasonal_events_v14", "create_circle_v14",
    "invite_circle_member_v14", "respond_circle_invitation_v14",
    "list_my_circles_v14", "list_my_circle_memberships_v14",
    "set_circle_occasion_notification_preference_v14",
    "register_device_token_v14", "unregister_device_token_v14",
    "claim_push_delivery_batch_v14", "finish_push_delivery_v14",
    "process_due_occasion_reminders_v14",
]:
    check(f"SQL RPC: {fn}", f"function public.{fn}" in m15)
for fn in [
    "create_private_event_v14", "list_private_events_v14",
    "list_event_invitations_v14", "invite_private_event_guest_v14",
    "invite_private_event_circle_v14", "respond_private_event_invitation_v14",
    "revoke_event_invitation_v14", "list_memory_capsules_v14",
    "list_event_memories_v14", "create_event_memory_v14",
]:
    check(f"SQL RPC: {fn}", f"function public.{fn}" in m16)
check("private event circle invitation is granted to authenticated", "grant execute on function public.invite_private_event_circle_v14(text,uuid,integer) to authenticated" in m16)
check("private invitation locks event policy before writes", "for update;" in m16 and "PLUS_ONE_NOT_ENABLED_FOR_EVENT" in m16)
check("private invitation capacity includes allowed plus-ones", "v_reserved_count := v_reserved_count + 1 + coalesce(p_plus_one_limit,0)" in m16 and "PRIVATE_EVENT_CAPACITY_REACHED" in m16)
check("private event exact address is gated by accepted RSVP", "i.status='accepted'" in m16 and "آدرس پس از پذیرش دعوت نمایش داده می‌شود" in m16)
check("private event invite duplicate is idempotent", "'status','already_invited'" in m16)
check("private event invitations are revocable and not prematurely expired", "expires_at" in m16 and "coalesce(p_plus_one_limit,0),null" in m16)

# FCM and calendar feed workers.
check("FCM sender uses HTTP v1", "fcm.googleapis.com/v1/projects/" in push_worker)
check("FCM service account project is pinned to configured Firebase project", "FCM_PROJECT_ID" in push_worker and "account.project_id !== expectedProjectId" in push_worker)
check("web push has an app deep-link fallback", "PATOGH_WEB_APP_URL" in push_worker and "self.registration.scope" in web_sw)
check("FCM sender requires independent shared secret", "PATOGH_PUSH_CRON_SECRET" in push_worker and "x-patogh-push-secret" in push_worker)
check("FCM sender reads device tokens through service role", "SUPABASE_SERVICE_ROLE_KEY" in push_worker and "device_tokens?select=token,platform" in push_worker)
check("calendar sync requires independent shared secret", "PATOGH_CALENDAR_SYNC_SECRET" in calendar_worker and "x-patogh-calendar-secret" in calendar_worker)
for provider in ["nager_date_v4", "timestamp_ir", "aladhan_hijri", "ics"]:
    check(f"calendar provider: {provider}", provider in calendar_worker)
check("Nager feed requires explicit supported country code", "NAGER_COUNTRY_CODE_REQUIRED" in calendar_worker and "NAGER_COUNTRY_CODE_REQUIRED" in m15)
check("Nager is not silently defaulted to Iran", 'config.country_code ?? "IR"' not in calendar_worker)
check("AlAdhan calendar method is allowlisted", "INVALID_ALADHAN_CALENDAR_METHOD" in calendar_worker)
check("ICS host allowlist is enforced", "CALENDAR_FEED_ALLOWED_HOSTS" in calendar_worker)
check("calendar sync stores source sync result", "last_sync_status" in calendar_worker and "last_sync_count" in calendar_worker)
check("official calendar sources require verified manual/ICS input", "OFFICIAL_SOURCE_REQUIRES_VERIFIED_MANUAL_OR_ICS" in m15)
check("edge functions have explicit JWT mode", all(f"[functions.{name}]" in config and "verify_jwt = false" in config for name in ["process-occasion-reminders", "push-send", "sync-calendar-feeds"]))

# Flutter wiring and role access.
check("Flutter registers FCM background handler", "FirebaseMessaging.onBackgroundMessage" in svc and "patoghFirebaseMessagingBackgroundHandler" in svc)
check("Flutter handles foreground FCM messages", "FirebaseMessaging.onMessage.listen" in app)
check("Flutter handles notification taps and cold start", "onMessageOpenedApp.listen" in app and "getInitialMessage()" in app)
check("push tap routes circle reminders and private invitations", all(x in app for x in ["MyCirclePage", "TimeOccasionHubPage", "PrivateEventsPage"]))
check("push token cleanup runs on sign out", "unregisterCurrentPushToken" in svc and "useStagingAnonymousAuth" in svc)
check("push token refresh pauses while user is signed out", "_pushRegistrationPaused" in svc)
check("Android notification permission and default channel", "POST_NOTIFICATIONS" in android_manifest and "default_notification_channel_id" in android_manifest)
check("Android creates notification channel", "patogh_notifications" in android_activity and "createNotificationChannel" in android_activity)
check("web FCM service worker exists", "firebase-messaging-compat.js" in web_sw and "notificationclick" in web_sw)
check("staging web fails closed without Firebase/VAPID", "PATOGH_STAGING_FCM_VAPID_KEY" in web_workflow and "continue-on-error: true" not in web_workflow)
check("staging Android passes Firebase config", all(x in apk_workflow for x in ["PATOGH_STAGING_FIREBASE_API_KEY", "FIREBASE_MESSAGING_SENDER_ID", "FIREBASE_PROJECT_ID"]))
check("admin can reach calendar source manager from admin management grid", "TimeEngineAdminPage()" in admin_dashboard and "تقویم، مناسبت و مموریال" in admin_dashboard)
check("admin can toggle calendar feed source", "_toggleFeedSource" in read("lib/pages/admin/time_engine_admin_page.dart"))
check("calendar and circle state use server RPCs", "fetchCalendarOccasionsV14()" in state11 and "fetchMyCirclesV14()" in state11)
check("five roles share service hub entry", root_shell.count("ServicesHubPage()") >= 5)
check("memory service enabled in connected mode", "'خاطرات'" in services_hub and "productionEnabled: true" in services_hub.split("'خاطرات'",1)[1].split("const _ServiceItem",1)[0])
check("private invitation service enabled in connected mode", "'دعوت‌نامه'" in services_hub and "productionEnabled: true" in services_hub.split("'دعوت‌نامه'",1)[1].split("const _ServiceItem",1)[0])
check("circle page is accessible from every role profile", "MyCirclePage()" in read("lib/pages/profile_page.dart"))
check("profile ecosystem does not expose unfinished discovery in connected mode", "if (!AppConfig.useSupabase)" in read("lib/pages/profile_page.dart") and "SocialDiscoveryPage()" in read("lib/pages/profile_page.dart"))
check("ecosystem hub filters unfinished services in connected mode", "allItems.where" in read("lib/pages/ecosystem_hub_page.dart") and "'مراسم خصوصی'" in read("lib/pages/ecosystem_hub_page.dart"))
check("home banners gate Batch 1/2 destinations in listing and navigation", all(x in home_page for x in ["_bannerDestinationEnabled", "batch1ServicesEnabled", "batch2ServicesEnabled", "private_events", "memories", "calendar", "surprise"]) and "when !AppConfig.useSupabase || AppConfig.batch1ServicesEnabled" in home_page and "when !AppConfig.useSupabase || AppConfig.batch2ServicesEnabled" in home_page)
check("memorial does not expose unfinished Golrizon route in connected mode", "if (!AppConfig.useSupabase || AppConfig.batch2ServicesEnabled)" in read("lib/pages/memorial_center_page.dart") and "GolrizonPage()" in read("lib/pages/memorial_center_page.dart"))
check("memory state loads server capsules and private events", "fetchMemoryCapsulesV14()" in state9 and "fetchPrivateEventsV14()" in state9)
check("memory state loads circles but not incomplete conference backend", "fetchMyCirclesV14()" in state9 and "fetchPublicConferencesV14()" not in state9)
check("circle members can discover shared memory albums", "join public.circle_members cm on cm.circle_id=m.circle_id" in m16 and "m.visibility='circle'" in m16)
check("memory capsule counts respect per-memory visibility", "memory_access_grants" in m16 and "m.visibility='event_members'" in m16 and "m.visibility='circle'" in m16)
check("memory UI offers only private/event/circle visibility", "MemoryVisibility.publicTimeline" not in memory_ui.split("DropdownButtonFormField<MemoryVisibility>",1)[1].split("if (visibility == MemoryVisibility.circle)",1)[0])
check("memory UI does not expose unmoderated public timeline share", "shareToTimeline" not in memory_ui and "ارسال برای بررسی انتشار" not in memory_ui)
check("private invite UI supports circle invitations", "inviteCircleGuests" in private_ui and "حلقه من" in private_ui)
check("accepted private-event guests can open the event album", "invitationStatus == 'accepted'" in private_ui and "EventMemoriesPage" in private_ui and "invitation_status" in m16)
check("private invite UI enforces plus-one policy", "allowPlusOne" in private_ui and "plusOneLimit" in private_ui)
check("private event RSVP lets invitee select plus-one count", "_respondToInvitation" in private_ui and "plusOneCount: plusOneCount" in private_ui)


check("push queue uses valid LIMIT then FOR UPDATE ordering", bool(re.search(r"order by q\.created_at\s+limit greatest\([^;]+?\)\s+for update skip locked", m15, re.I | re.S)))
check("legacy RSVP RPC signature is not replaced", "create or replace function public.respond_event_invitation_v14" not in m16 and "respond_private_event_invitation_v14" in m16)
check("Flutter calls private RSVP RPC", "respond_private_event_invitation_v14" in svc)
check("duplicate scheduled reminders are reconciled before unique index", "ranked_reminders" in m15 and m15.index("ranked_reminders") < m15.index("idx_occasion_reminders_active_unique_v14"))
check("memory SQL limits pending content to author/admin", "m.moderation_status='visible' or m.author_id=auth.uid() or public.is_admin()" in m16)
check("video/audio memory cards provide an open/play action", "پخش ویدئو" in memory_ui and "پخش فایل صوتی" in memory_ui)
check("sports/seasonal feeds cannot be mislabeled holiday providers", "SPORTS_SEASONAL_FEED_REQUIRES_ICS_OR_MANUAL" in m15)

# Storage ACL.
check("memory signed URLs hide pending media from non-author/non-admin", "moderationStatus !== 'visible'" in media_acl and "!adminUser" in media_acl)
check("memory signed URLs enforce retention", "retention_until" in media_acl and "keep_personal_copy" in media_acl)
check("memory signed URLs require visibility/participation/grant", all(x in media_acl for x in ["event_members", "circle_members", "memory_access_grants"]))

# No accidental duplicate PlatformServices methods.
method_names = re.findall(r"static\s+Future<[^\n]*?>\s+(\w+)\s*\(", svc)
duplicates = sorted({name for name in method_names if method_names.count(name) > 1})
check("PlatformServices has no duplicate Future method names", not duplicates)

# Supporting deployment documentation.
check("batch 1 deployment guide exists", (ROOT / "docs/V14_BATCH1_CALENDAR_PUSH_MEMORIES_PRIVATE_INVITES_FA.md").exists())
check("deployment guide documents Staging-only order and secrets", "Supabase Staging" in read("docs/V14_BATCH1_CALENDAR_PUSH_MEMORIES_PRIVATE_INVITES_FA.md") and "FCM_SERVICE_ACCOUNT_JSON" in read("docs/V14_BATCH1_CALENDAR_PUSH_MEMORIES_PRIVATE_INVITES_FA.md"))

failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("PASS" if ok else "FAIL") + ": " + name)
print(f"\n{len(checks)-len(failed)}/{len(checks)} Batch 1 static checks passed")
if failed:
    print("\nFailed checks:")
    for name in failed:
        print(" -", name)
sys.exit(1 if failed else 0)
