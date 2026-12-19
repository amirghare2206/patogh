#!/usr/bin/env python3
"""Static market-readiness checks for the Patogh V14 candidate.
These checks do not replace Flutter tests or Supabase Staging verification.
"""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(label, condition):
    checks.append((label, bool(condition)))

def read(path):
    p = ROOT / path
    return p.read_text(encoding="utf-8") if p.exists() else ""

config = read("lib/config/app_config.dart")
platform = read("lib/services/platform_services.dart")
event_model = read("lib/models/patogh_event.dart")
app_state = read("lib/state/app_state.dart")
create_page = read("lib/pages/create_event_page.dart")
role_panel = read("lib/widgets/role_operations_panel.dart")
admin_events = read("lib/pages/admin/admin_events_page.dart")
admin_dash = read("lib/pages/admin/admin_dashboard_page.dart")
admin_users = read("lib/pages/admin/admin_users_page.dart")
admin_entities = read("lib/pages/admin/admin_entities_page.dart")
admin_finance = read("lib/pages/admin/admin_finance_page.dart")
admin_reports = read("lib/pages/admin/admin_reports_page.dart")
admin_moderation = read("lib/pages/admin/admin_moderation_page.dart")
services_hub = read("lib/pages/services_hub_page.dart")
profile = read("lib/pages/profile_page.dart")
reservation = read("lib/pages/reservation_page.dart")
booking_builder = read("lib/pages/booking_builder_page.dart")
migration = read("backend/supabase/migrations/20261213120000_v14_market_readiness_core.sql")
v17_migration = read("backend/supabase/migrations/20261216110000_v17_deep_audit_profile_security_moderation_dependents.sql")
v21_migration = read("backend/supabase/migrations/20261216170000_v21_admin_command_center.sql")
v22_migration = read("backend/supabase/migrations/20261216200000_v22_admin_operations_and_health.sql")
payment_preflight = read("tool/public_release_preflight.py")
workflow_android = read(".github/workflows/build-public-android.yml")
workflow_ios = read(".github/workflows/build-public-ios.yml")
workflow_market = read(".github/workflows/build-market-release.yml")

check("Production config rejects missing/non-HTTPS Supabase", 
      "productionConfigurationErrors" in config and "ensureProductionReady" in config and
      "parsedSupabaseUrl.scheme != 'https'" in config)
check("Platform initialization enforces Production config",
      "AppConfig.ensureProductionReady();" in platform)
check("Payment is disabled unless gateway flow explicitly verified",
      "PATOGH_PAYMENT_FLOW_VERIFIED" in config and
      "paymentFlowVerified &&" in config)
check("New events are inserted unpublished as drafts",
      "'published': false" in event_model and
      "'lifecycle_status': 'draft'" in event_model and
      "'approval_status': 'draft'" in event_model)
check("Production clears demo state before remote loading",
      "_clearDemoContentForRemoteMode();" in app_state and
      "if (AppConfig.useSupabase) banners.clear();" in app_state)
check("Production event creation does not add draft to public list",
      "Draft/submitted events are operational records" in app_state)
check("Remote mode does not reuse a previous local profile or role set",
      "profile = null;" in app_state and
      "enabledRoles\n      ..clear()" in app_state)
check("Event policy is saved through server RPC",
      "saveEventPolicyV14" in app_state and "upsert_event_policy_v14" in platform)
check("Event policy table is RLS protected and RPC-only",
      "event_policies_v14 enable row level security" in migration and
      "revoke all on public.event_policies_v14 from public, anon, authenticated" in migration and
      "list_event_policies_v14" in migration)
check("Venue/organizer draft submission and post-approval publishing supported",
      "p_role in ('venue','organizer','admin')" in migration and
      "'draft' => 'submitted'" in role_panel and
      "'approved' => 'published'" in role_panel)
check("Admin can approve/reject with reasons but cannot publish or operate another owner's event",
      "return status == 'submitted' ? 'approved' : null" in role_panel and
      "_askAdminTransitionReason(next)" in role_panel and
      "_transition(id, 'rejected')" in role_panel and
      "role: 'admin'" in admin_events and
      "p_next_status='rejected'" in migration and
      "p_role='admin' and v_admin" in (ROOT / "backend/supabase/migrations/20261217210000_v24_five_role_integration_hardening.sql").read_text(encoding="utf-8"))
check("Direct published event insert is blocked by policy",
      "published = false" in migration and
      "lifecycle_status = 'draft'" in migration and
      "revoke update on table public.patogh_events" in migration)
check("Paid events cannot bypass the unverified payment flow",
      "PAID_EVENTS_DISABLED_UNTIL_PAYMENT_VERIFICATION" in migration and
      "PAYMENT_REQUIRED" in migration and
      "'not_required'" in migration)
check("No-show debt and invisible local debt blocking are disabled",
      "NO_SHOW_DEBT_DISABLED_UNTIL_CONSENT_AND_PAYMENT_FLOW" in migration and
      "revoke all on function public.apply_no_show_penalty" in migration and
      "Debt enforcement remains disabled" in migration and
      "noShowPenalty: 0" in create_page)
check("Production free reservations do not route through demo payment",
      "AppConfig.useSupabase && payable == 0" in booking_builder and
      "await appState.reserveWithDependents(" in booking_builder and
      "if (!AppConfig.useSupabase) ...[" in booking_builder)
check("Server enforces age/gender/attendance policy",
      "EVENT_AGE_RESTRICTION" in (migration + v17_migration) and
      "EVENT_GENDER_VERIFICATION_NOT_SUPPORTED" in (migration + v17_migration) and
      "EVENT_DEPENDENT_BOOKING_NOT_SUPPORTED" in (migration + v17_migration) and
      "min_age between 18 and 120" in migration and
      "minAge < 0" in create_page)
check("Admin metrics are database-backed",
      "fetchAdminCommandCenterV22" in admin_dash and "get_admin_command_center_v22" in v22_migration and "get_admin_command_center_v21" in v21_migration)
check("Admin users and professional entities use protected RPCs",
      "fetchAdminUsersV14" in admin_users and "list_admin_users_v14" in migration and
      "fetchAdminProfessionalEntitiesV14" in admin_entities and
      "list_admin_professional_entities_v14" in migration)
check("Moderation reports use authenticated reporter/admin RPC workflows",
      "create_moderation_report_v14" in platform and
      "list_admin_moderation_reports_v14" in platform and
      "review_moderation_report_v14" in platform and
      "create_moderation_report_v14" in migration and
      "list_admin_moderation_reports_v14" in migration and
      "review_moderation_report_v14" in migration and
      "fetchAdminModerationReportsV14" in admin_moderation and
      "reviewModerationReportV14" in admin_moderation and
      "گزارش رفتار نامناسب" not in admin_moderation)
check("Admin finance does not show hard-coded revenue",
      "۱۲۸,۴۰۰,۰۰۰" not in admin_finance and "دفترکل مالی هنوز" in admin_finance)
check("Admin reports do not show fabricated percentages",
      "۸۲٪" not in admin_reports and "۴۶٪" not in admin_reports and
      "fetchAdminOverviewV14" in admin_reports)
check("Non-operational service modules are gated in Production",
      "productionEnabled" in services_hub and
      "batch3ServicesEnabled" in services_hub and
      "requiresBatch4" in services_hub and
      "پس از تأیید Staging فعال می‌شود" in services_hub)
check("Profile hides local/demo-only shortcuts in Production",
      "if (!AppConfig.useSupabase) ...[" in profile)
check("Public event feed only returns booking-open/full events",
      ".inFilter('lifecycle_status', ['booking_open', 'full'])" in platform)
check("Reservation screen handles an empty public event list",
      "if (cityEvents.isEmpty) return const SizedBox.shrink();" in reservation and "activeCategories.isEmpty" in reservation)
check("Event creation validates date/time/capacity/price/age/description",
      all(x in create_page for x in [
          "_validDateLabel", "_validTimeLabel", "capacity < 1", "price < 0",
          "minAge > maxAge", "description.length < 20"]))
check("Public release gate requires payment/SMS/Push/five-role Staging acceptance",
      all(flag in payment_preflight for flag in [
          "PATOGH_PAYMENT_FLOW_VERIFIED",
          "PATOGH_SMS_FLOW_VERIFIED",
          "PATOGH_PUSH_FLOW_VERIFIED",
          "PATOGH_FIVE_ROLE_STAGING_VERIFIED",
      ]) and "must be exactly true" in payment_preflight)
check("Android/iOS release workflows pass payment verification flag",
      "PATOGH_PAYMENT_FLOW_VERIFIED" in workflow_android and
      "PATOGH_PAYMENT_FLOW_VERIFIED" in workflow_ios)
check("Public release requires the four-role cross-role Staging gate",
      "PATOGH_CROSS_ROLE_STAGING_VERIFIED" in payment_preflight
      and "PATOGH_CROSS_ROLE_STAGING_VERIFIED" in workflow_android
      and "PATOGH_CROSS_ROLE_STAGING_VERIFIED" in workflow_ios
      and "PATOGH_CROSS_ROLE_STAGING_VERIFIED" in workflow_market)
check("Public and Staging workflows run the four-role integration preflight",
      all(all(name in source for name in ["tool/preflight_v14_cross_role.py", "tool/preflight_v15_universal_venues.py"])
          for source in [workflow_android, workflow_ios, workflow_market,
                         read(".github/workflows/build-staging-apk.yml"),
                         read(".github/workflows/build-staging-web.yml")]))

failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(("PASS" if ok else "FAIL") + ": " + label)
print(f"\n{len(checks)-len(failed)}/{len(checks)} market-readiness static checks passed")
if failed:
    raise SystemExit(1)
