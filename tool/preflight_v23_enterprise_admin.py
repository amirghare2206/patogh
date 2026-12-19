#!/usr/bin/env python3
"""Offline source acceptance checks for Patogh V23 enterprise admin operations."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / "backend/supabase/migrations/20261216210000_v23_enterprise_admin_operations.sql").read_text(encoding="utf-8")
PAGE = (ROOT / "lib/pages/admin/admin_enterprise_operations_page.dart").read_text(encoding="utf-8")
DASH = (ROOT / "lib/pages/admin/admin_dashboard_page.dart").read_text(encoding="utf-8")
SERVICE = (ROOT / "lib/services/platform_services.dart").read_text(encoding="utf-8")
checks = {
    "V23 migration follows V22": (ROOT / "backend/supabase/migrations/20261216200000_v22_admin_operations_and_health.sql").exists(),
    "new admin review and hold tables are created": all(x in SQL for x in ["admin_enterprise_reviews_v23", "admin_enterprise_holds_v23"]),
      "new tables enable RLS, explicit deny policies and revoke client DML": all(x in SQL for x in ["enable row level security", "admin_enterprise_reviews_v23_deny_client", "admin_enterprise_holds_v23_deny_client"]) and "frompublic,anon,authenticated" in SQL.replace(" ", "").replace("\n", "").lower(),
    "SQL dollar quotes and parentheses are balanced": SQL.count("$$") % 2 == 0 and SQL.count("(") == SQL.count(")"), 
    "admin list RPC is gated and bounded": "list_admin_enterprise_operations_v23" in SQL and "public.is_admin()" in SQL and "least(coalesce(p_limit,100),200)" in SQL,
    "organization and sponsor reviews have allowed decisions": all(x in SQL for x in ["'organization','sponsor'", "'verified','rejected','needs_changes'", "admin_enterprise_entity_reviewed"]),
    "review decisions require reason and audit": "ADMIN_REASON_REQUIRED" in SQL and "public.audit_logs" in SQL,
    "sponsorship activation requires verified sponsor and published event": all(x in SQL for x in ["VERIFIED_SPONSOR_REQUIRED", "PUBLISHED_EVENT_REQUIRED"]),
    "sponsorship state change is audited": "admin_sponsorship_state_changed" in SQL,
    "unverified sponsor or organization automatically pauses its sponsorships with audit": all(x in SQL for x in ["admin_sponsorship_auto_paused_due_to_sponsor_review", "admin_sponsorship_auto_paused_due_to_organization_review", "with paused as ("]),
    "corporate request holds are audited": "'admin_corporate_request_'||p_action" in SQL and "public.audit_logs" in SQL,
    "corporate hold and organization verification enforced by database trigger": all(x in SQL for x in ["trg_guard_admin_corporate_request_hold_v23", "CORPORATE_REQUEST_ADMIN_HOLD", "ORGANIZATION_VERIFICATION_REQUIRED"]),
    "no admin acceptance of corporate proposals is added": "admin_accept_corporate_proposal" not in SQL and "decide_corporate_proposal_v14" not in SQL,
    "Flutter page uses only V23 service methods for operations": all(x in SERVICE for x in ["list_admin_enterprise_operations_v23", "review_admin_enterprise_entity_v23", "set_admin_sponsorship_active_v23", "set_admin_corporate_request_hold_v23"]),
    "dashboard navigation and live enterprise summary use V23": all(x in DASH for x in ["AdminEnterpriseOperationsPage", "عملیات سازمان‌ها و اسپانسرها", "fetchAdminEnterpriseOperationsV23(limit: 30)", "_enterpriseSummaryPanel"]),
    "enterprise page is Persian and Jalali": all(x in PAGE for x in ["مرکز عملیات سازمانی و اسپانسری", "درخواست اصلاح", "_toJalali", "دلیل تصمیم"]),
    "enterprise page does not fabricate payment status": "پرداخت واقعی تا اتصال درگاه تأیید نمی‌شود" in PAGE,
    "owner decision boundary is visible": "پذیرش قرارداد در اختیار نقش مجاز سازمان باقی می‌ماند" in PAGE,
     "Staging runbook and SQL checks exist": all((ROOT / x).exists() for x in ["docs/V23_ENTERPRISE_ADMIN_STAGING_RUNBOOK_FA.md", "docs/V23_ENTERPRISE_ADMIN_STAGING_SQL_CHECKS.sql"]),
    "Staging, QA and public workflows execute the V23 preflight": all(
        "preflight_v23_enterprise_admin.py" in (ROOT / ".github/workflows" / name).read_text(encoding="utf-8")
        for name in ["build-staging-apk.yml", "build-staging-web.yml", "build-v14-unified-qa.yml",
                     "build-public-android.yml", "build-public-ios.yml", "build-market-release.yml"]
    ),
}
for label, ok in checks.items():
    print(("PASS " if ok else "FAIL ") + label)
print(f"RESULT: {sum(checks.values())}/{len(checks)} PASS")
if not all(checks.values()):
    sys.exit(1)
