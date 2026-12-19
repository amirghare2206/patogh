#!/usr/bin/env python3
"""Static guard checks for the V14 working snapshot; not a Dart/SQL compiler."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]

def read(path: str) -> str:
    file = ROOT / path
    if not file.is_file():
        raise RuntimeError(f"Required file missing: {path}")
    return file.read_text(encoding="utf-8")

checks = []
def check(name: str, condition: bool) -> None:
    checks.append((name, condition))

home = read("lib/pages/home_page.dart")
quiz = read("lib/pages/auth/personality_test_page.dart")
profile = read("lib/models/user_profile.dart")
app = read("lib/app.dart")
services = read("lib/services/platform_services.dart")
app_state = read("lib/state/app_state.dart")
games = read("lib/pages/game_detail_page.dart")
game_play = read("lib/pages/game_room_play_page.dart")
matching = read("lib/pages/matching_page.dart")
help_widget = read("lib/widgets/page_help_button.dart")
edit_profile = read("lib/pages/edit_profile_page.dart")
mock_data = read("lib/data/mock_data.dart")
game_sql = read("backend/supabase/migrations/20261021100000_v14_turn_based_game_state.sql")
root_shell = read("lib/pages/root_shell.dart")
profile_setup = read("lib/pages/auth/profile_setup_page.dart")
role_form = read("lib/pages/professional_role_application_page.dart")
my_role_apps = read("lib/pages/my_professional_role_applications_page.dart")
admin_approvals = read("lib/pages/admin/admin_approvals_page.dart")
role_hardening_sql = read("backend/supabase/migrations/20261212140000_v14_professional_role_hardening.sql")

baseline_ids = re.findall(r"id: '(intro|talk|game|work|learn|travel|think|sport|story|empathy|volunteer|companion)'", mock_data)
check("12 baseline category IDs", len(set(baseline_ids)) == 12)
check("home uses category grid", "_serviceCategories(context)" in home and "GridView.builder" in home)
check("home header has profile action", "right: 0" in home and "ProfilePage" in home)
check("home header keeps notification action", "NotificationsPage" in home)
check("eight preference questions", quiz.count("    _Question(") == 8)
check("quiz requires all answers", "answered == _questions.length" in quiz)
check("quiz answers stored in profile", "personalityAnswers" in quiz and "personalityAnswers" in profile)
check("global help entry wired", "PageHelpButton" in app)
check("guide covers category/onboarding/beta workflows", all(term in help_widget for term in ["۱۲ دسته پاتوق", "پرسش‌نامه اجتماعی", "تست گروهی ۱۰ نفره"]))
check("matching error string uses escaped newline", "Migration پیشنهاد هم‌پاتوقی را بررسی کن.\\n${snapshot.error}" in matching)
check("matching refreshes after shared app-state changes", "addListener(_onSharedStateChanged)" in matching and "removeListener(_onSharedStateChanged)" in matching)
check("profile editor preserves V14 personality fields", all(x in edit_profile for x in ["personalityAnswers: current?.personalityAnswers", "personalityTags: current?.personalityTags", "leisureStyle: current?.leisureStyle"]))
check("profile editor uses full interest catalog", "محیط زیست" in edit_profile and "کافه و دورهمی" in edit_profile and "حداقل ۳ مورد" in edit_profile)
check("remote profile suggestions wired", "list_suggested_profiles_v14" in services)
check("profile migration exists", (ROOT / "backend/supabase/migrations/20261020130000_v14_profile_personality.sql").is_file())
check("shared game-room migration exists", (ROOT / "backend/supabase/migrations/20261020140000_v14_shared_game_rooms.sql").is_file())
check("turn-based game state migration exists", (ROOT / "backend/supabase/migrations/20261021100000_v14_turn_based_game_state.sql").is_file())
check("shared room RPCs wired", all(x in services for x in ["create_game_room_v14", "list_game_rooms_v14", "join_game_room_v14", "leave_game_room_v14"]))
check("turn-based game state RPCs wired", all(x in services for x in ["get_game_state_v14", "submit_game_action_v14"]) and all(x in game_play for x in ["_ticTacToe", "_snakesLadders", "_scheduleRefresh", "_nextRetryAt"]))
check("game state SQL enforces membership and turn", all(x in game_sql for x in ["room membership required", "not your turn", "cell already used", "auth.uid()", "enable row level security"]))
check("server-side game actions include win and dice logic", all(x in game_sql for x in ["winner_seat", "random()*6", "game_type='tic_tac_toe'", "game_type='snakes_ladders'"]))
check("game room navigates to play screen", "GameRoomPlayPage" in games)
check("beta test plan exists", (ROOT / "docs/V14_BETA_10_TEST_PLAN_FA.md").is_file())
check("acceptance matrix exists", (ROOT / "docs/V14_ACCEPTANCE_MATRIX_FA.md").is_file())
check("Realtime subscription and debounced refresh", "subscribeToSharedData" in services and "lastRealtimeTables" in app_state and "_sharedRefreshCompleter" in app_state and "_pendingRealtimeTables" in app_state)
check("no hard-coded sample room codes", all(code not in games for code in ["248731", "731924", "519842"]))
check("no fake online-player counter", "۱۲ هم‌پاتوقی آماده بازی هستند" not in games)
check("all roles share the same Social hub", root_shell.count("SocialHubPage()") >= 5)
check("all roles share the same Services hub", root_shell.count("ServicesHubPage()") >= 5)
check("role switch resets selected navigation tab", "_handleRoleChange" in root_shell and "selectedIndex = 0" in root_shell)
check("profile setup has no duplicate role-heading block", "در پاتوق چه نقش‌هایی داری؟" not in profile_setup and profile_setup.count("تحصیلات (اختیاری)") == 1)
check("venue role collects features and services", all(x in role_form for x in ["'amenities': list('amenities')", "'service_tags': list('service_tags')"]))
check("venue role requires a public location photo", "حداقل یک تصویر واقعی از مکان" in role_form)
check("professional evidence uploaded before request RPC", role_form.index("uploadProfessionalRoleDocumentObject") < role_form.index("rpcAttempted = true"))
check("client uses evidence-aware role RPCs", all(x in services for x in ["submit_professional_role_application_v14", "resubmit_professional_role_application_v14"]))
check("legacy direct role-write methods removed", all(x not in services + app_state for x in ["requestRoleV6", "reviewRoleRequestV6", "configureInitialRoles"]))
check("role request direct writes revoked", "revoke insert, update, delete on table public.role_requests" in role_hardening_sql and "role_requests_self_insert" in role_hardening_sql)
check("document metadata writes are RPC-only", "revoke insert, update, delete on table public.professional_role_documents" in role_hardening_sql and "_attach_professional_role_documents_v14" in role_hardening_sql)
check("open role requests have a unique partial index", "uq_role_requests_one_open_per_user_role" in role_hardening_sql)
check("admin review enforces evidence and reviewer note", "PROFESSIONAL_EVIDENCE_REQUIRED" in role_hardening_sql and "REVIEWER_NOTE_REQUIRED" in role_hardening_sql)
check("admin authority supports active user_roles", "ur.role = 'admin'" in role_hardening_sql and "ur.status = 'active'" in role_hardening_sql)
check("resubmission clears stale reviewer metadata", all(x in role_hardening_sql for x in ["reviewer_note=''", "reviewed_by=null", "reviewed_at=null"]))
check("needs-changes applications can be withdrawn", "RoleApplicationStatusX.fromKey(status).canWithdraw" in my_role_apps)
check("admin UI requires a review note", "برای رد یا درخواست اصلاح، توضیح کارشناس الزامی است." in admin_approvals)
check("public professional profile migration exists", (ROOT / "backend/supabase/migrations/20261212150000_v14_public_professional_profiles.sql").is_file())
public_sql = read("backend/supabase/migrations/20261212150000_v14_public_professional_profiles.sql")
public_page = read("lib/pages/professional_public_profile_page.dart")
check("public profile RPC requires an active professional role", "ur.status = 'active'" in public_sql and "ur.role = p_role" in public_sql)
check("public profile RPC is allow-listed and omits sensitive fields", all(x in public_sql for x in ["business_name", "public_image_paths", "specialties", "portfolio_urls"]) and all(x not in public_sql for x in ["contact_phone", "registration_number", "license_reference", "professional_role_documents", "storage_path"]))
check("public profile service calls the dedicated RPC", "get_public_professional_profile_v14" in services and "fetchPublicProfessionalProfile" in services)
check("public professional profile page handles unavailable/error states", all(x in public_page for x in ["پروفایل عمومی در دسترس نیست", "پروفایل بارگذاری نشد", "venuePublicImageUrl"]))
check("venue dashboard links public venue gallery", "ProfessionalPublicProfilePage" in read("lib/pages/venue_dashboard_page.dart") and "role: 'venue'" in read("lib/pages/venue_dashboard_page.dart"))
check("coordinator dashboard links public profile", "role: 'coordinator'" in read("lib/pages/coordinator_dashboard_page.dart"))
check("organizer dashboard links public profile", "role: 'organizer'" in read("lib/pages/organizer_dashboard_page.dart"))

sensitive_patterns = [r"(^|/)secret\.txt$", r"(^|/)keystore\.base64$", r"(^|/)key\.properties$", r"\.jks$", r"\.keystore$", r"\.p12$", r"\.pfx$", r"\.pem$", r"(^|/)\.env(\..*)?$"]
found_sensitive = []
for file in ROOT.rglob("*"):
    if not file.is_file():
        continue
    rel = file.relative_to(ROOT).as_posix()
    if any(re.search(pattern, rel, re.I) for pattern in sensitive_patterns):
        found_sensitive.append(rel)
check("no obvious signing/secret files in source tree", not found_sensitive)

for name, ok in checks:
    print(f"{'PASS' if ok else 'FAIL'}: {name}")
if found_sensitive:
    print("Sensitive-looking paths:")
    for path in found_sensitive:
        print(f"  {path}")
print("NOTE: Static repository checks only; run flutter analyze/test and apply SQL migrations on Staging before building/testing APK.")
sys.exit(0 if all(ok for _, ok in checks) else 1)
