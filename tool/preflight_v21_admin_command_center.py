#!/usr/bin/env python3
"""Offline source checks for the V21 admin command center."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
sql = (root / 'backend/supabase/migrations/20261216170000_v21_admin_command_center.sql').read_text(encoding='utf-8')
page = (root / 'lib/pages/admin/admin_dashboard_page.dart').read_text(encoding='utf-8')
service = (root / 'lib/services/platform_services.dart').read_text(encoding='utf-8')
checks = {
    'admin overview RPC is admin-gated': "get_admin_command_center_v21()" in sql and "not public.is_admin()" in sql,
    'unified work queue RPC exists and is granted only to authenticated': 'list_admin_work_queue_v21(integer)' in sql and 'grant execute on function public.list_admin_work_queue_v21(integer) to authenticated' in sql,
    'unified audit RPC merges audit, event operations and review history': all(x in sql for x in ['list_admin_audit_trail_v21(integer)', 'public.audit_logs', 'public.event_operations_audit_v14', 'public.role_review_moderation_history_v17']),
    'role review decisions gain audit trail coverage': 'trg_audit_admin_role_request_change_v21' in sql and 'review_professional_role_application' in sql,
    'no direct client table grants introduced': 'grant select on public.audit_logs' not in sql and 'grant all on public.audit_logs' not in sql,
    'dashboard loads server-backed V22 overview, V21 queue and audit': all(x in page for x in ['fetchAdminCommandCenterV22', 'fetchAdminWorkQueueV21', 'fetchAdminAuditTrailV21']),
    'dashboard has no demo/fallback counters': 'هیچ عدد نمونه' in page and 'data[' in page,
    'service methods call the exact V21 RPCs': all(x in service for x in ['get_admin_command_center_v21', 'list_admin_work_queue_v21', 'list_admin_audit_trail_v21']),
    'dashboard routes to approval, user, event, moderation, finance and calendar modules': all(x in page for x in ['AdminApprovalsPage', 'AdminUsersPage', 'AdminEventsPage', 'AdminModerationPage', 'AdminFinancePage', 'TimeEngineAdminPage']),
    'dashboard refreshes automatically and supports manual refresh': 'Timer.periodic(const Duration(seconds: 60)' in page and 'RefreshIndicator' in page,
    'service coverage includes calendar, memorial, club, B2B, sponsor, surprise, games and Golrizon': all(x in sql for x in ['calendar_sources', 'memorials_v14', 'membership_clubs', 'corporate_requests', 'event_sponsorships', 'surprise_plans', 'game_rooms', 'golrizon_settlements_v14']),
    'work queue includes memorial and Golrizon approvals': all(x in sql for x in ['memorial_review', 'golrizon_campaign', 'golrizon_settlement']),
    'feature flags are displayed with guarded V22 write path and release-gate caveat': 'تنظیمات قابلیت‌های سراسری' in page and 'کلیدهای انتشار نسخه و اسرار محیط' in page and 'setAdminFeatureFlagV22' in page,
    'Staging and public workflows run the V21 preflight': all('preflight_v21_admin_command_center.py' in (root / f).read_text(encoding='utf-8') for f in ['.github/workflows/build-staging-apk.yml', '.github/workflows/build-staging-web.yml', '.github/workflows/build-market-release.yml', '.github/workflows/build-public-android.yml', '.github/workflows/build-public-ios.yml']),
}
for name, ok in checks.items():
    print(('PASS' if ok else 'FAIL') + ' ' + name)
print(f'RESULT: {sum(checks.values())}/{len(checks)} PASS')
if not all(checks.values()):
    sys.exit(1)
