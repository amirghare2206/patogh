from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "backend/supabase/migrations/20261216110000_v17_deep_audit_profile_security_moderation_dependents.sql"
CHECKS_SQL = ROOT / "docs/V17_DEEP_AUDIT_STAGING_SQL_CHECKS.sql"

def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8", errors="replace")

def strip_dart_literals_and_comments(source):
    out = []
    i = 0
    n = len(source)
    while i < n:
        if source.startswith("//", i):
            j = source.find("\n", i)
            if j < 0: break
            out.append("\n")
            i = j + 1
            continue
        if source.startswith("/*", i):
            j = source.find("*/", i + 2)
            if j < 0: return "".join(out)
            out.append("\n" * source[i:j+2].count("\n"))
            i = j + 2
            continue
        raw = False
        if source[i] in "rR" and i + 1 < n and source[i+1] in "'\"":
            raw = True
            i += 1
        if source[i] in "'\"":
            quote = source[i]
            triple = source.startswith(quote * 3, i)
            delim = quote * (3 if triple else 1)
            i += len(delim)
            while i < n:
                if source.startswith(delim, i):
                    i += len(delim)
                    break
                if not raw and source[i] == "\\":
                    i += 2
                else:
                    i += 1
            out.append(" ")
            continue
        out.append(source[i])
        i += 1
    return "".join(out)

def balanced(source, pairs):
    clean = strip_dart_literals_and_comments(source)
    stack = []
    openers = {v:k for k,v in pairs.items()}
    for pos, ch in enumerate(clean):
        if ch in pairs:
            stack.append((ch,pos))
        elif ch in openers:
            if not stack or stack[-1][0] != openers[ch]:
                return False, f"unexpected {ch} at {pos}"
            stack.pop()
    return (not stack, f"unclosed {stack[-1][0]} at {stack[-1][1]}" if stack else "")


def sql_balanced(source):
    stack = []
    i = 0
    line = 1
    col = 0
    while i < len(source):
        ch = source[i]
        nxt = source[i+1] if i+1 < len(source) else ""
        if ch == "\\n":
            line += 1
            col = 0
            i += 1
            continue
        if ch == "-" and nxt == "-":
            while i < len(source) and source[i] != "\\n":
                i += 1
            continue
        if ch == "/" and nxt == "*":
            i += 2
            while i < len(source) and not (source[i] == "*" and i+1 < len(source) and source[i+1] == "/"):
                if source[i] == "\\n":
                    line += 1
                    col = 0
                i += 1
            i += 2
            continue
        if ch == "'":
            i += 1
            while i < len(source):
                if source[i] == "'" and i+1 < len(source) and source[i+1] == "'":
                    i += 2
                    continue
                if source[i] == "'":
                    i += 1
                    break
                if source[i] == "\\\\":
                    i += 2
                    continue
                i += 1
            continue
        if ch == '"':
            i += 1
            while i < len(source):
                if source[i] == '"' and i+1 < len(source) and source[i+1] == '"':
                    i += 2
                    continue
                if source[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        if ch in "([{":
            stack.append((ch, line, col))
        elif ch in ")]}":
            want = {")": "(", "]": "[", "}": "{"}[ch]
            if not stack or stack[-1][0] != want:
                return False, f"unexpected {ch} at {line}:{col}"
            stack.pop()
        i += 1
        col += 1
    return (not stack, f"unclosed {stack[-1][0]} at {stack[-1][1]}:{stack[-1][2]}" if stack else "")

def main():
    checks = []
    def check(name, ok, detail=""):
        checks.append((name, bool(ok), detail))

    migration = MIGRATION.read_text(encoding="utf-8")
    services = read("lib/services/platform_services.dart")
    state = read("lib/state/app_state.dart")
    profile_model = read("lib/models/user_profile.dart")
    booking = read("lib/pages/booking_builder_page.dart")
    dependents_page = read("lib/pages/dependents_page.dart")
    admin_page = read("lib/pages/admin/admin_role_review_moderation_page.dart")
    reputation_page = read("lib/pages/role_reputation_dashboard_page.dart")
    professional_page = read("lib/pages/professional_profile_edit_page.dart")
    admin_dashboard = read("lib/pages/admin/admin_dashboard_page.dart")

    check("V17 migration follows V16", MIGRATION.name.startswith("20261216") and "20261215250000" in read("docs/V17_DEEP_AUDIT_STAGING_RUNBOOK_FA.md"))
    check("profile save uses protected RPC", "save_my_profile_v17" in services and ".from('profiles').upsert" not in services)
    check("profile province persisted in model", "final String province" in profile_model and "'province': province" in profile_model)
    save_start = state.find("Future<void> saveProfile(")
    remote_save = state.find("await PlatformServices.saveProfile(", save_start)
    local_commit = state.find("profile = persistedProfile;", save_start)
    check("profile state commits after server save", save_start >= 0 and remote_save >= 0 and local_commit > remote_save)
    check("dependent booking returns authoritative reservation status", "return status;" in state[state.find("Future<String> reserveWithDependents("):state.find("Future<void> refreshEventRequestsV14", state.find("Future<String> reserveWithDependents("))])
    check("dependent records and operational roster wired", all(x in services for x in ["list_my_dependents_v17","save_my_dependent_v17","delete_my_dependent_v17"]) and "reservation_dependents_v17" in migration and "pickup_contacts" in migration and "pickup_contacts" in read("lib/widgets/role_operations_panel.dart"))
    check("dependent booking UI calls server RPC", "reserveWithDependents(" in booking and "reserve_event_with_dependents_v17" in services)
    check("dependent pickup contact UI wired", "fetchMyDependentPickupPeopleV17" in dependents_page and "saveMyDependentPickupPersonV17" in services)
    check("dependents realtime subscription wired", "'dependents'" in services and "changed.contains('dependents')" in state)
    check("dependent event creation, age bands and seat count", "event_policies_v14_min_age_v17_check" in migration and "create_professional_event_v14" in migration and "'کودک با والد'" in migration and "sum(coalesce(r.seat_count,1))" in migration and "update of status,event_id,seat_count" in migration)
    check("public pricing privacy and paid-offer reservation guard", all(term in migration for term in ["coalesce(e.visibility,'public') in ('public','sponsored')","coalesce(e.access_type,'public') in ('public','sponsored')","not in ('private_family','private')","pricing_offers_v15 o","PAYMENT_REQUIRED"]))
    check("conference registration lifecycle guard", "CONFERENCE_REGISTRATION_CLOSED" in migration and "registration_open" in migration)
    check("child event form no longer blocks minor age bands", "رزرو افراد تحت سرپرستی تا تکمیل" not in read("lib/pages/create_event_page.dart") and "CHILD_EVENT_MAX_AGE_MUST_BE_UNDER_18" in migration)
    check("preorder lifecycle guard", "EVENT_NOT_OPEN_FOR_PREORDER" in migration and "lifecycle_status in ('booking_open','full')" in migration)
    check("review moderation queue, decision and history RPCs", all(term in migration for term in ["get_admin_role_review_queue_v17","moderate_role_review_v17","role_review_moderation_history_v17","get_role_review_moderation_history_v17"]))
    check("review appeals have server and user UI", "submit_role_review_appeal_v17" in migration and "submitRoleReviewAppealV17" in services and "_appeal(review)" in reputation_page)
    check("admin moderation UI wired", (ROOT / "lib/pages/admin/admin_role_review_moderation_page.dart").exists() and "AdminRoleReviewModerationPage" in admin_dashboard and "_showHistory(item)" in admin_page)
    check("professional profile editor wired for role owners", (ROOT / "lib/pages/professional_profile_edit_page.dart").exists() and "ProfessionalProfileEditPage" in read("lib/pages/coordinator_dashboard_page.dart") and "ProfessionalProfileEditPage" in read("lib/pages/organizer_dashboard_page.dart"))
    check("personality questionnaire can be reopened and saved", "editMode" in read("lib/pages/auth/personality_test_page.dart") and "_saveEditedProfile" in read("lib/pages/auth/personality_test_page.dart") and "بازنگری پرسش‌نامه شخصیت" in read("lib/pages/edit_profile_page.dart"))
    check("experience feedback and professional-role reputation are separated", "RoleReputationDashboardPage" in read("lib/pages/post_event_feedback_page.dart") and "اعتبار حرفه‌ای نقش‌ها" in read("lib/pages/post_event_feedback_page.dart"))
    check("admin authority from user_roles", "from public.user_roles ur" in migration and "ur.status = 'active'" in migration and "profiles.role" not in migration[migration.find("create or replace function public.is_admin"):migration.find("$$;", migration.find("create or replace function public.is_admin"))])
    check("staging SQL checks file exists", CHECKS_SQL.exists())
    sql_ok, sql_detail = sql_balanced(migration)
    check("SQL delimiter balance", sql_ok, sql_detail)
    check("SQL dollar-quote balance", migration.count("$$") % 2 == 0 and migration.count("$function$") % 2 == 0)
    check("migration has transaction boundary", migration.strip().lower().startswith("--") and re.search(r"\bbegin\s*;", migration, re.I) and re.search(r"\bcommit\s*;\s*$", migration, re.I) is not None)

    dart_files = [
        "lib/models/user_profile.dart",
        "lib/services/platform_services.dart",
        "lib/state/app_state.dart",
        "lib/pages/auth/profile_setup_page.dart",
        "lib/pages/auth/personality_test_page.dart",
        "lib/pages/edit_profile_page.dart",
        "lib/pages/dependents_page.dart",
        "lib/pages/booking_builder_page.dart",
        "lib/pages/professional_profile_edit_page.dart",
        "lib/pages/coordinator_dashboard_page.dart",
        "lib/pages/organizer_dashboard_page.dart",
        "lib/pages/role_reputation_dashboard_page.dart",
        "lib/pages/post_event_feedback_page.dart",
        "lib/pages/admin/admin_role_review_moderation_page.dart",
        "lib/pages/admin/admin_dashboard_page.dart",
        "lib/widgets/role_operations_panel.dart",
    ]
    for rel in dart_files:
        ok, detail = balanced(read(rel), {"(": ")", "[": "]", "{": "}"})
        check(f"Dart delimiter balance: {Path(rel).name}", ok, detail)

    passed = sum(1 for _, ok, _ in checks if ok)
    for name, ok, detail in checks:
        print(("PASS" if ok else "FAIL") + ": " + name + (f" — {detail}" if detail else ""))
    print(f"RESULT: {passed}/{len(checks)} V17 static integration checks passed")
    return 0 if passed == len(checks) else 1

if __name__ == "__main__":
    sys.exit(main())
