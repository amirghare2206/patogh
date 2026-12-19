#!/usr/bin/env python3
"""Offline source checks for the V22 Persian admin operations package."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
sql = (root / 'backend/supabase/migrations/20261216200000_v22_admin_operations_and_health.sql').read_text(encoding='utf-8')
page = (root / 'lib/pages/admin/admin_dashboard_page.dart').read_text(encoding='utf-8')
service = (root / 'lib/services/platform_services.dart').read_text(encoding='utf-8')
checks = {
    'dashboard overview uses V22 wrapper and includes admin/event-manager counts': all(x in sql for x in ['get_admin_command_center_v22()', 'active_admin_roles', 'active_event_managers']) and 'fetchAdminCommandCenterV22' in page and 'get_admin_command_center_v22' in service,
    'feature flag write is protected by active admin predicate': "not public.is_admin()" in sql and 'set_admin_feature_flag_v22' in sql,
    'only explicitly allow-listed feature key can be changed': "p_feature_key is distinct from 'batch4'" in sql,
    'feature writes are blocked unless database environment is explicitly staging': 'patogh_runtime_environment_v22' in sql and "environment='staging'" in sql and 'STAGING_ONLY' in sql and "default 'production'" in sql,
    'runtime environment table is not client-writable': 'revoke all on public.patogh_runtime_environment_v22 from public,anon,authenticated' in sql and 'grant all on public.patogh_runtime_environment_v22 to service_role' in sql,
    'feature flag change requires reason and persists audit event': 'ADMIN_REASON_REQUIRED' in sql and 'admin_feature_flag_changed' in sql and 'public.audit_logs' in sql,
    'no direct feature flag table write grant is introduced': 'grant update on public.patogh_feature_flags_v14' not in sql and 'grant all on public.patogh_feature_flags_v14' not in sql,
    'system health RPC is admin-gated and reports deployment environment': 'get_admin_system_health_v22()' in sql and 'not public.is_admin()' in sql and 'deployment_environment' in sql,
    'health checks required relations without exposing table writes': 'to_regclass' in sql and 'schema_dependencies' in sql,
    'Realtime coverage is reported from publication metadata': 'pg_publication_tables' in sql and 'enabled_tables' in sql,
    'external runtime health is honestly marked not observable': 'not_observable_from_database' in sql and 'Edge Function' in sql,
    'dashboard loads health report from V22 service': 'fetchAdminSystemHealthV22' in page and 'fetchAdminSystemHealthV22' in service,
    'dashboard offers audited guarded feature flag control only in Staging': 'setAdminFeatureFlagV22' in page and 'حداقل ۱۰ نویسه' in page and "key == 'batch4' && AppConfig.isStaging" in page,
    'dashboard requires confirmation reason before feature flag change': 'دلیل تصمیم را ثبت کن' in page and 'setAdminFeatureFlagV22' in page,
    'dates use Jalali conversion, Tehran time and Persian digits': '_toJalali' in page and 'Duration(hours: 3, minutes: 30)' in page and "replaceAll('0', '۰')" in page,
    'admin secondary modules translate operational states and demo labels': 'مدیر سامانه' in (root / 'lib/pages/admin/admin_users_page.dart').read_text(encoding='utf-8') and 'نسخه آزمایشی ذخیره شد' in (root / 'lib/pages/admin/admin_private_event_pricing_page.dart').read_text(encoding='utf-8') and 'در حال اجرا' in (root / 'lib/pages/admin/time_engine_admin_page.dart').read_text(encoding='utf-8') and 'در انتظار بررسی' in (root / 'lib/pages/admin/admin_golrizon_page.dart').read_text(encoding='utf-8'),
    'admin dashboard labels operational states in Persian': all(x in page for x in ['در انتظار بررسی','نیازمند اصلاح','سلامت زیرساخت و اتصال سرویس‌ها','تنظیمات قابلیت‌های سراسری']),
    'queue actions retain host ownership for venue booking decisions': 'گردش‌کار میزبانِ مالک مکان' in page,
    'service methods call exact V22 RPCs': all(x in service for x in ['get_admin_system_health_v22','set_admin_feature_flag_v22']),
    'Staging and release workflows run V22 preflight': all('preflight_v22_admin_operations.py' in (root / f).read_text(encoding='utf-8') for f in [
        '.github/workflows/build-staging-apk.yml', '.github/workflows/build-staging-web.yml',
        '.github/workflows/build-v14-unified-qa.yml', '.github/workflows/build-market-release.yml', '.github/workflows/build-public-android.yml',
        '.github/workflows/build-public-ios.yml']),
}
for name, ok in checks.items():
    print(('PASS' if ok else 'FAIL') + ' ' + name)
print(f'RESULT: {sum(checks.values())}/{len(checks)} PASS')
if not all(checks.values()):
    sys.exit(1)
