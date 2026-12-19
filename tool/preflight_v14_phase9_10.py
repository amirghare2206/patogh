#!/usr/bin/env python3
"""Static source contract checks for Patogh V14 Phase 9/10."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def read(rel):
    path = ROOT / rel
    return path.read_text(errors="ignore") if path.exists() else ""

def check(label, condition):
    checks.append((label, bool(condition)))

migration = read("backend/supabase/migrations/20261215090000_v14_cross_role_realtime_and_permissions.sql")
services = read("lib/services/platform_services.dart")
app_state = read("lib/state/app_state.dart")
root_shell = read("lib/pages/root_shell.dart")
service_hub = read("lib/pages/services_hub_page.dart")
ecosystem_hub = read("lib/pages/ecosystem_hub_page.dart")
game_page = read("lib/pages/game_page.dart")
game_detail = read("lib/pages/game_detail_page.dart")
game_room = read("lib/pages/game_room_play_page.dart")
admin_dashboard = read("lib/pages/admin/admin_dashboard_page.dart")
role_panel = read("lib/widgets/role_operations_panel.dart")

check("Phase 9/10 migration exists", bool(migration))
check("Phase 9/10 migration has transaction boundaries", migration.lstrip().startswith("--") and "\nbegin;" in migration and migration.strip().endswith("commit;"))
check("private-event RPC execute is limited to authenticated", "revoke all on function public.list_private_events_v14()" in migration and "grant execute on function public.list_private_events_v14()" in migration)
check("Coordinator and leader remain one professional role", "هماهنگ‌کننده یا لیدر" in read("lib/pages/professional_role_application_page.dart") and "'leader'" not in read("lib/models/user_role.dart"))
check("Role labels keep coordinator/leader together", "هماهنگ‌کننده / لیدر رویداد" in read("lib/models/user_role.dart") and "برگزارکننده / آژانس" not in read("lib/models/user_role.dart"))
check("Role center explains organizer categories", "آژانس" in read("lib/pages/role_center_page.dart") and "مجموعه غیرانتفاعی" in read("lib/pages/role_center_page.dart"))
check("Professional UI labels preserve coordinator/leader and organizer/agency hierarchy", "هماهنگ‌کننده / لیدر" in read("lib/pages/admin/admin_entities_page.dart") and "برگزارکننده / آژانس" not in read("lib/pages/admin/admin_entities_page.dart") and "پنل برگزارکننده / آژانس" not in read("lib/pages/organizer_dashboard_page.dart") and "هماهنگ‌کننده/لیدر" in read("lib/pages/auth/profile_setup_page.dart"))
check("Agency remains an organizer category, not a separate role", "value: 'agency'" in read("lib/pages/professional_role_application_page.dart") and "'agency'" in read("backend/supabase/migrations/20261212120000_v14_professional_role_architecture.sql"))

# Safe Realtime pulse contract.
for fragment, label in [
    ("create table if not exists public.module_sync_pulses_v14", "pulse table created"),
    ("alter table public.module_sync_pulses_v14 enable row level security", "pulse RLS enabled"),
    ("revoke all on public.module_sync_pulses_v14 from public, anon, authenticated", "pulse direct writes revoked"),
    ("grant select on public.module_sync_pulses_v14 to authenticated", "pulse read granted only to authenticated"),
    ("create policy module_sync_pulses_authenticated_read_v14", "pulse authenticated read policy exists"),
    ("alter publication supabase_realtime add table public.module_sync_pulses_v14", "pulse table added to Realtime publication"),
    ("create or replace function public.touch_module_sync_pulse_v14()", "pulse trigger function exists"),
    ("set search_path = pg_catalog, public", "pulse trigger search_path fixed"),
    ("revoke all on function public.touch_module_sync_pulse_v14()", "pulse trigger direct execution revoked"),
]:
    check(label, fragment in migration)

module_keys = [
    "event_requests", "event_operations", "circles", "memorials", "calendar", "memories",
    "private_events", "clubs", "conferences", "enterprise", "sponsorship",
    "surprises", "golrizon", "discovery", "roles",
]
for key in module_keys:
    check(f"Realtime pulse module wired: {key}", f"('{key}')" in migration or f"'{key}'" in migration)

# Every module used by a trigger must be accepted by the table constraint,
# accepted by the SECURITY DEFINER trigger function, and pre-seeded.
constraint_match = re.search(
    r"constraint module_sync_pulses_v14_key_check check \(module_key in \((.*?)\)\)",
    migration,
    re.S,
)
function_match = re.search(
    r"if v_module_key not in \((.*?)\) then",
    migration,
    re.S,
)
seed_match = re.search(
    r"insert into public\.module_sync_pulses_v14\(module_key\)\s*values(.*?)\s*on conflict",
    migration,
    re.S,
)
trigger_match = re.search(
    r"select \* from \(values(.*?)\) as module_tables",
    migration,
    re.S,
)
constraint_keys = set(re.findall(r"'([a-z0-9_]+)'", constraint_match.group(1))) if constraint_match else set()
function_keys = set(re.findall(r"'([a-z0-9_]+)'", function_match.group(1))) if function_match else set()
seed_keys = set(re.findall(r"\('([a-z0-9_]+)'\)", seed_match.group(1))) if seed_match else set()
trigger_pairs = re.findall(
    r"\('([a-z0-9_]+)',\s*'([a-z0-9_]+)'\)",
    trigger_match.group(1),
) if trigger_match else []
trigger_module_keys = {module_key for _, module_key in trigger_pairs}
check(
    "All trigger module keys are accepted by the pulse table constraint",
    bool(trigger_module_keys) and trigger_module_keys <= constraint_keys,
)
check(
    "All trigger module keys are accepted by the pulse trigger function",
    bool(trigger_module_keys) and trigger_module_keys <= function_keys,
)
check(
    "All trigger module keys are pre-seeded in the pulse table",
    bool(trigger_module_keys) and trigger_module_keys <= seed_keys,
)
refresh_map_match = re.search(
    r"static const Map<String, String> _moduleRefreshDomains = \{(.*?)\};",
    app_state,
    re.S,
)
refresh_map_keys = set(
    re.findall(r"'([a-z0-9_]+)'\s*:", refresh_map_match.group(1))
) if refresh_map_match else set()
check(
    "AppState refresh map covers every Realtime pulse module",
    bool(trigger_module_keys) and trigger_module_keys <= refresh_map_keys,
)

check("Client subscribes to safe pulse table", "'module_sync_pulses_v14'" in services)
check("Client reads pulse module key from Realtime row", "payload.newRecord['module_key']" in services and "payload.oldRecord['module_key']" in services)
check("Client no longer subscribes directly to private event details", "'private_event_details'" not in services)
check("Client no longer subscribes directly to payment ledger", "'payment_ledger_v14'" not in services)
subscription_match = re.search(r"const tables = <String>\[(.*?)\];", services, re.S)
direct_subscriptions = re.findall(r"'([a-z0-9_]+)'", subscription_match.group(1)) if subscription_match else []
publication_names = set(re.findall(r"alter\s+publication\s+supabase_realtime\s+add\s+table\s+public\.([a-z0-9_]+)", migration, re.I))
for migration_file in sorted((ROOT / "backend/supabase/migrations").glob("*.sql")):
    source = migration_file.read_text(errors="ignore")
    publication_names.update(re.findall(r"alter\s+publication\s+supabase_realtime\s+add\s+table\s+public\.([a-z0-9_]+)", source, re.I))
    for array_match in re.finditer(r"foreach\s+\w+\s+in\s+array\s+array\[(.*?)\]\s+loop", source, re.I | re.S):
        context = source[max(0, array_match.start() - 500):array_match.end() + 300]
        if "supabase_realtime" in context:
            publication_names.update(re.findall(r"'([a-z0-9_]+)'", array_match.group(1)))
publication_names.add("module_sync_pulses_v14")
check("All direct client Realtime subscriptions are registered in supabase_realtime", bool(direct_subscriptions) and all(t in publication_names for t in direct_subscriptions))
check("AppState maps module pulses to refresh domains", all(x in app_state for x in ["'private_events': 'event_invitations'", "'calendar': 'calendar_sources'", "'clubs': 'membership_clubs'", "'surprises': 'surprise_plans'", "'golrizon': 'golrizon_campaigns'", "'roles': 'user_roles'"]))
check("AppState refreshes V9/V10/V11 module stores", all(x in app_state for x in ["v9State.loadRemoteData()", "v10State.loadRemoteData", "v11State.loadTimeData()", "v11State.loadMemorials()"]))
check("Profile changes reload the authenticated profile from server", "changed.contains('profiles')" in app_state and "PlatformServices.loadProfile()" in app_state)
check("Loaded event memories refresh after Realtime pulse", "v9State.refreshLoadedMemories()" in app_state and "refreshLoadedMemories()" in read("lib/state/v9_state.dart"))

# All five roles share the same service/social destinations and game access.
role_blocks = {
    "venue": "case UserRole.venue:",
    "coordinator": "case UserRole.coordinator:",
    "organizer": "case UserRole.organizer:",
    "admin": "case UserRole.admin:",
    "participant": "case UserRole.participant:",
}
for role, marker in role_blocks.items():
    start = root_shell.find(marker)
    if start < 0:
        check(f"RootShell role branch exists: {role}", False)
        continue
    next_case = root_shell.find("case UserRole.", start + len(marker))
    block = root_shell[start: next_case if next_case >= 0 else len(root_shell)]
    check(f"{role} has shared SocialHub", "SocialHubPage()" in block)
    check(f"{role} has shared ServicesHub", "ServicesHubPage()" in block)
    check(f"{role} has GamePage destination", "GamePage()" in block)

check("Admin dashboard has global role operations panel", "RoleOperationsPanel" in admin_dashboard and "role: 'admin'" in admin_dashboard)
for role, filename in [
    ("venue", "venue_dashboard_page.dart"),
    ("coordinator", "coordinator_dashboard_page.dart"),
    ("organizer", "organizer_dashboard_page.dart"),
]:
    source = read(f"lib/pages/{filename}")
    check(f"{role} dashboard uses role-scoped operations panel", "RoleOperationsPanel" in source and f"role: '{role}'" in source)
check("Role panel reads server-scoped operations", "fetchMyRoleOperationsV14(widget.role)" in role_panel)
check("Role panel refreshes on shared event changes", "lastRealtimeTables" in role_panel)
check("Event check-ins and audit use the safe event_operations pulse", "('event_checkins_v14', 'event_operations')" in migration and "('event_operations_audit_v14', 'event_operations')" in migration and "'event_operations': 'event_operations'" in app_state)

# Pages that keep their own remote state listen for relevant sync pulses.
for filename, expected in [
    ("membership_clubs_page.dart", "membership_clubs"),
    ("conference_center_page.dart", "conference_registrations"),
    ("sponsorship_page.dart", "event_sponsorships"),
    ("enterprise_page.dart", "organizations"),
    ("social_discovery_page.dart", "venue_profiles"),
    ("my_circle_page.dart", "circle_members"),
    ("notifications_page.dart", "notifications"),
]:
    source = read(f"lib/pages/{filename}")
    check(f"{filename} listens for {expected} updates", "appState.addListener(_onSharedDataChanged)" in source and expected in source and "appState.removeListener(_onSharedDataChanged)" in source)

# Environment-specific feature gates.
check("Batch 4 service tiles are Staging-only and fail closed by default", "requiresBatch4: true" in service_hub and "if (item.requiresBatch4 &&" in service_hub and "!AppConfig.isStaging || !AppConfig.batch4ServicesEnabled" in service_hub and "this.productionEnabled = false" in service_hub)
check("Golrizon remains disabled in Production by default and requires Batch 2", "_ServiceItem('گل‌ریزون'" in service_hub and "requiresBatch2: true" in service_hub and "this.productionEnabled = false" in service_hub)
surprise_block = re.search(r"_ServiceItem\(\s*'سورپرایز'.*?productionEnabled:\s*(true|false)", service_hub, re.S)
check("Surprise can be tested in Staging and remains disabled in Production", "_ServiceItem('سورپرایز'" in service_hub and "requiresBatch2: true" in service_hub and "(!item.productionEnabled && !AppConfig.isStaging)" in service_hub and "this.productionEnabled = false" in service_hub)
check("Ecosystem hub gates Batch 4 to Staging", "AppConfig.isStaging" in ecosystem_hub and "AppConfig.batch4ServicesEnabled" in ecosystem_hub)
check("Discovery page requires Staging", "!AppConfig.isStaging" in read("lib/pages/social_discovery_page.dart"))
check("AI concierge requires Staging", "!AppConfig.isStaging" in read("lib/pages/ai_concierge_page.dart"))
profile_page = read("lib/pages/profile_page.dart")
check("Core profile shortcuts remain available independently of Batch 3", "const MyCirclePage()" in profile_page and "const MemoriesLibraryPage()" in profile_page and "AppConfig.batch3ServicesEnabled" not in profile_page)
event_detail = read("lib/pages/event_detail_page.dart")
check("Connected event discussion uses server-backed RPCs", "addEventDiscussionV14" in event_detail and "fetchEventEngagementV14" in services)
check("Connected event ratings use verified-attendance server RPCs", "upsertEventRatingV14" in event_detail and "VERIFIED_ATTENDANCE_REQUIRED" in read("backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql"))
check("Event detail refreshes its event model from shared Realtime updates", "appState.addListener(_onSharedDataChanged)" in event_detail and "lastRealtimeTables.contains('patogh_events')" in event_detail and "_event = latest" in event_detail)
check("Chess and Backgammon are Staging-only", game_page.count("AppConfig.isStaging") >= 2 and "AppConfig.isStaging" in game_detail)
check("Game room reconnects on app resume", "WidgetsBindingObserver" in game_room and "AppLifecycleState.resumed" in game_room)
check("Game room uses retry backoff after network errors", "retrySeconds" in game_room and "_nextRetryAt" in game_room)
check("Direct game-room entry enforces the Staging engine gate", "_engineStagingAllowed" in game_room and "AppConfig.isStaging" in game_room and "AppConfig.batch4ServicesEnabled" in game_room and "gameType: _gameType" in game_detail)
check("Game lobby refreshes only on shared game-table changes", "lastRealtimeTables.any" in game_detail and "game_room_states" in game_detail)
check("Role operations panel avoids server RPCs in Demo mode", "if (!AppConfig.useSupabase)" in role_panel and "Future<Map<String, dynamic>>.value" in role_panel)
check("Logout waits for shared refresh and clears cached account identity", "_sharedRefreshCompleter?.future" in app_state and "profile = null" in app_state and "phone = ''" in app_state and "selectedProvince = 'خراسان رضوی'" in app_state and "selected_city" in app_state)
check("Logout waits for role refresh and clears remote-mode caches", "_professionalRoleRefreshCompleter?.future" in app_state and "_clearDemoContentForRemoteMode()" in app_state)
check("Logout clears account-bound V9/V10/V11 stores", all(x in app_state for x in ["v9State.clearAccountData()", "v10State.clearAccountData()", "v11State.clearAccountData()"]))
check("V9 clears loaded memory event ids on account logout", "loadedMemoryEventIds.clear()" in read("lib/state/v9_state.dart") and "void clearAccountData()" in read("lib/state/v9_state.dart"))
check("V10 clears private surprise and Golrizon details on account logout", "surpriseMembers.clear()" in read("lib/state/v10_state.dart") and "golrizonSettlements.clear()" in read("lib/state/v10_state.dart"))
check("V10 clears settlement cache before role-scoped loading", "Future<void> loadRemoteData({bool admin = false}) async {\n    if (!AppConfig.useSupabase) return;\n    golrizonSettlements.clear();" in read("lib/state/v10_state.dart"))
check("Role switching reloads role-scoped Golrizon data", "await v10State.loadRemoteData(admin: newRole == UserRole.admin)" in app_state and "await v10State.refreshLoadedSurpriseDetails()" in app_state)
check("V10 refreshes open surprise details after a sync pulse", "refreshLoadedSurpriseDetails()" in app_state and "loadedSurpriseItemIds" in read("lib/state/v10_state.dart") and "loadedSurpriseMemberIds" in read("lib/state/v10_state.dart"))
check("Admin can review Golrizon settlements in Staging", "بازبینی تسویه‌های گل‌ریزون (محیط آزمایشی)" in admin_dashboard and "AppConfig.isStaging" in admin_dashboard)
check("V11 clears personal calendar and memorial state on account logout", "personalOccasions.clear()" in read("lib/state/v11_state.dart") and "memorialMessages.clear()" in read("lib/state/v11_state.dart"))

# Staging workflows must not use Production signing/Firebase targets.
apk_workflow = read(".github/workflows/build-staging-apk.yml")
web_workflow = read(".github/workflows/build-staging-web.yml")
check("Staging APK uses Debug build, not Production release signing", "flutter build apk --debug" in apk_workflow and "ANDROID_KEYSTORE_BASE64" not in apk_workflow and "ANDROID_STORE_PASSWORD" not in apk_workflow)
check("Staging APK installs Firebase Staging JSON from Secret", "PATOGH_STAGING_GOOGLE_SERVICES_JSON_BASE64" in apk_workflow and "project_info" in apk_workflow and "patogh-production" in apk_workflow)
check("Staging APK validates the Staging Supabase host", "sxglkafhprigkeqdtanr.supabase.co" in apk_workflow)
check("Staging APK cross-validates Firebase app and sender configuration", all(x in apk_workflow for x in ["FIREBASE_APP_ID", "FIREBASE_API_KEY", "FIREBASE_MESSAGING_SENDER_ID", "FIREBASE_STORAGE_BUCKET"]))
check("Staging APK exposes manual Batch 3/4 gates", "enable_batch3_services" in apk_workflow and "enable_batch4_services" in apk_workflow and "PATOGH_V14_BATCH3_SERVICES_ENABLED" in apk_workflow and "PATOGH_V14_BATCH4_SERVICES_ENABLED" in apk_workflow)
check("Staging Web exposes manual Batch 3/4 gates", "enable_batch3_services" in web_workflow and "enable_batch4_services" in web_workflow and "PATOGH_V14_BATCH3_SERVICES_ENABLED" in web_workflow and "PATOGH_V14_BATCH4_SERVICES_ENABLED" in web_workflow)
check("Staging Web validates Staging host and runs analyze/tests", "sxglkafhprigkeqdtanr.supabase.co" in web_workflow and "flutter analyze" in web_workflow and "flutter test" in web_workflow)
check("Staging workflows format Dart before analysis", "dart format lib" in apk_workflow and "dart format lib" in web_workflow)
check("Staging workflows run V14 static preflights", "preflight_v14_phase9_10.py" in apk_workflow and "audit_v14_security.py" in apk_workflow and "preflight_v14_phase9_10.py" in web_workflow and "audit_v14_security.py" in web_workflow)
check("Staging workflows run participant-role acceptance preflight", "preflight_v14_participant.py" in apk_workflow and "preflight_v14_participant.py" in web_workflow)
check("Staging workflows run organizer-role acceptance preflight", "preflight_v14_organizer.py" in apk_workflow and "preflight_v14_organizer.py" in web_workflow)
check("Staging workflows run venue, coordinator and cross-role acceptance preflights",
      all(name in source for source in [apk_workflow, web_workflow]
          for name in ["preflight_v14_venue.py", "preflight_v14_coordinator.py", "preflight_v14_cross_role.py", "preflight_v15_universal_venues.py"]))
public_preflight = read("tool/public_release_preflight.py")
for gate in ["PATOGH_PHASE9_10_STAGING_VERIFIED", "PATOGH_BATCH4_STAGING_VERIFIED", "PATOGH_ORGANIZER_STAGING_VERIFIED", "PATOGH_CROSS_ROLE_STAGING_VERIFIED"]:
    check(f"Public release requires verified gate {gate}", gate in public_preflight)
for workflow_name in ["build-public-android.yml", "build-public-ios.yml", "build-market-release.yml"]:
    workflow = read(f".github/workflows/{workflow_name}")
    check(f"{workflow_name} passes Phase 9/10 and Batch 4 release gates", "PATOGH_PHASE9_10_STAGING_VERIFIED" in workflow and "PATOGH_BATCH4_STAGING_VERIFIED" in workflow)
    check(f"{workflow_name} runs participant acceptance preflight", "preflight_v14_participant.py" in workflow)
    check(f"{workflow_name} runs organizer acceptance preflight", "preflight_v14_organizer.py" in workflow)
    check(f"{workflow_name} runs venue/coordinator/cross-role preflights",
          all(name in workflow for name in ["preflight_v14_venue.py", "preflight_v14_coordinator.py", "preflight_v14_cross_role.py", "preflight_v15_universal_venues.py"]))
    check(f"{workflow_name} passes organizer Staging gate", "PATOGH_ORGANIZER_STAGING_VERIFIED" in workflow)
    check(f"{workflow_name} passes cross-role Staging gate", "PATOGH_CROSS_ROLE_STAGING_VERIFIED" in workflow)
    check(f"{workflow_name} enables Batch 4 client code only from its verified Staging gate", "PATOGH_V14_BATCH4_SERVICES_ENABLED" in workflow and "PATOGH_BATCH4_STAGING_VERIFIED" in workflow)

failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(("PASS" if ok else "FAIL") + ": " + label)
print(f"\n{len(checks) - len(failed)}/{len(checks)} Phase 9/10 static checks passed")
if failed:
    sys.exit(1)
