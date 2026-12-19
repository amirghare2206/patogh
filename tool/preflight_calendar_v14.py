#!/usr/bin/env python3
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(label, condition):
    checks.append((label, bool(condition)))

migration = ROOT / "backend/supabase/migrations/20261213140000_v14_calendar_reminders.sql"
service = ROOT / "lib/services/platform_services.dart"
state = ROOT / "lib/state/v11_state.dart"
page = ROOT / "lib/pages/time_occasion_hub_page.dart"
admin = ROOT / "lib/pages/admin/time_engine_admin_page.dart"
hub = ROOT / "lib/pages/services_hub_page.dart"
worker = ROOT / "backend/supabase/functions/process-occasion-reminders/index.ts"
config = ROOT / "backend/supabase/config.toml"

sql = migration.read_text(encoding="utf-8") if migration.exists() else ""
svc = service.read_text(encoding="utf-8") if service.exists() else ""
st = state.read_text(encoding="utf-8") if state.exists() else ""
ui = page.read_text(encoding="utf-8") if page.exists() else ""
adm = admin.read_text(encoding="utf-8") if admin.exists() else ""
hub_text = hub.read_text(encoding="utf-8") if hub.exists() else ""
edge = worker.read_text(encoding="utf-8") if worker.exists() else ""
config_text = config.read_text(encoding="utf-8") if config.exists() else ""

check("migration exists", migration.exists())
check("transaction boundaries", sql.lstrip().startswith("--") and "\nbegin;" in sql and sql.rstrip().endswith("commit;"))
for fn in [
    "list_personal_occasions_v14",
    "create_personal_occasion_v14",
    "schedule_personal_occasion_reminders_v14",
    "list_occasion_reminders_v14",
    "delete_personal_occasion_v14",
    "list_calendar_occasions_v14",
    "list_event_opportunities_v14",
    "process_due_occasion_reminders_v14",
]:
    check(f"SQL RPC exists: {fn}", f"function public.{fn}" in sql)
for fn in [
    "fetchCalendarOccasionsV14",
    "fetchPersonalOccasionsV14",
    "createPersonalOccasionV14",
    "schedulePersonalOccasionRemindersV14",
    "fetchOccasionRemindersV14",
    "deletePersonalOccasionV14",
    "fetchEventOpportunitiesV14",
    "reviewMemorialV14",
]:
    check(f"Dart API exists: {fn}", f"{fn}(" in svc)
check("V11 state loads remote calendar data", "loadTimeData()" in st and "fetchCalendarOccasionsV14()" in st)
check("personal occasions use server RPC", "createPersonalOccasionV14(" in st)
check("connected mode limits shared visibility to owned circles", "OCCASION_SHARING_NOT_AVAILABLE" in sql and "AppConfig.useSupabase" in ui and "OccasionAudience.circle" in ui and "v11State.circles.isEmpty" in ui)
check("connected mode blocks unsupported audience reminders", "AUDIENCE_REMINDERS_NOT_AVAILABLE" in sql)
check("reminders use server RPC", "schedulePersonalOccasionRemindersV14(" in st)
check("demo reminder method removed from production path", "scheduleDemoReminder" not in ui)
check("date picker is used for personal occasions", "showDatePicker(" in ui)
check("memorial review is server-side", "reviewMemorialV14(" in st)
check("admin time page loads remote data", "loadTimeData()" in adm)
check("calendar service is enabled after server RPC wiring", "'تقویم پاتوق'" in hub_text and "productionEnabled: true" in hub_text.split("'تقویم پاتوق'",1)[1].split("const _ServiceItem",1)[0])
check("memorial service is enabled after server RPC wiring", "'مموریال'" in hub_text and "productionEnabled: true" in hub_text.split("'مموریال'",1)[1].split("const _ServiceItem",1)[0])
check("reminder worker uses service role", "SUPABASE_SERVICE_ROLE_KEY" in edge)
check("reminder worker has independent secret", "PATOGH_REMINDER_CRON_SECRET" in edge)
check("reminder worker calls protected RPC", "process_due_occasion_reminders_v14" in edge)
check("reminder Edge Function JWT mode is explicitly configured", "[functions.process-occasion-reminders]" in config_text and "verify_jwt = false" in config_text)

failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("PASS" if ok else "FAIL") + ": " + name)
print(f"\n{len(checks)-len(failed)}/{len(checks)} static checks passed")
sys.exit(1 if failed else 0)
