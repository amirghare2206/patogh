# مانیفست سورس یکپارچه پاتوق V23

- مبنای نسخه: `PATOGH_V22_ADMIN_OPERATIONS_20261216`
- بسته افزوده‌شده: عملیات سازمانی و اسپانسری پنل ادمین
- Migration افزوده‌شده: `backend/supabase/migrations/20261216210000_v23_enterprise_admin_operations.sql`
- صفحه جدید: `lib/pages/admin/admin_enterprise_operations_page.dart`
- سرویس‌های جدید: چهار RPC سمت کلاینت در `lib/services/platform_services.dart`
- ورودی داشبورد: `lib/pages/admin/admin_dashboard_page.dart`
- Preflight: `tool/preflight_v23_enterprise_admin.py`
- مستندات Staging: `docs/V23_ENTERPRISE_ADMIN_STAGING_RUNBOOK_FA.md` و `docs/V23_ENTERPRISE_ADMIN_STAGING_SQL_CHECKS.sql`
- مرز تصمیم: ادمین احراز و نظارت می‌کند؛ پذیرش پیشنهاد تجاری و قرارداد متعلق به سازمان/مالک مجاز است.
- - آزمون ایستای V23: ۲۰/۲۰ موفق؛ V21: ۱۴/۱۴؛ V22: ۲۰/۲۰؛ V19: ۲۷/۲۷؛ V20: ۱۲/۱۲؛ Cross-Service: ۵۱/۵۱؛ ممیزی امنیت: صفر یافته مسدودکننده؛ YAML: ۸/۸.
- وضعیت Runtime/Build/Staging: اجرا نشده؛ پذیرش Staging الزامی است.
