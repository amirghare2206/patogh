# مانیفست سورس یکپارچه پاتوق V24

- مبنای نسخه: `PATOGH_V23_ENTERPRISE_ADMIN_OPERATIONS_20261216`
- دامنه: ممیزی یکپارچه پنج نقش و سرویس‌های مشترک
- Migration افزوده‌شده: `backend/supabase/migrations/20261217210000_v24_five_role_integration_hardening.sql`
- Preflight جدید: `tool/preflight_v24_five_role_integration.py`
- گزارش تغییرات: `RELEASE_NOTES_V24_FIVE_ROLE_INTEGRATION_FA.md`
- راهنمای پذیرش Staging: `docs/V24_FIVE_ROLE_INTEGRATION_STAGING_RUNBOOK_FA.md`
- SQL checks: `docs/V24_FIVE_ROLE_INTEGRATION_STAGING_SQL_CHECKS.sql`
- گزارش ممیزی: `docs/V24_FIVE_ROLE_INTEGRATION_AUDIT_REPORT_FA.md`

## تغییرات کلاینت
- `lib/services/platform_services.dart`
- `lib/widgets/role_operations_panel.dart`
- `lib/pages/sponsorship_page.dart`
- `lib/pages/archive_page.dart`
- `lib/pages/feedback_center_page.dart`
- `lib/pages/post_event_feedback_page.dart`

## مرز اختیار
- مدیر سامانه صرفاً با نقش admin نمی‌تواند به‌جای عضو مجاز سازمان تصمیم تجاری بگیرد.
- مدیر سامانه صرفاً با نقش admin نمی‌تواند به‌جای مالک، رویداد را منتشر/رزروگشایی کند، بلیت/قیمت/سیاست/تخفیف تعیین کند، نیروی اجرایی تخصیص دهد یا دعوت اسپانسری صادر کند.
- مدیر همچنان مجاز به نظارت، احراز، moderation، تأیید درخواست ارسالی و کنترل ورود مدیریتی است.
- رزرو گروهی، حضور هر فرد را مستقل ثبت می‌کند؛ بازخورد فقط به حضور خود حساب وابسته است.

## اعتبارسنجی ایستا
- مجموع پیش‌بررسی‌های نسخه‌ای/نقشی/سرویسی: ۴۹۴/۴۹۴ موفق.
- Preflight V24: ۶۰/۶۰ موفق.
- ممیزی امنیت ایستا: صفر یافته مسدودکننده.
- Workflow YAML: ۸/۸ معتبر.
- Flutter/Dart Runtime، اجرای Migration و پذیرش واقعی Staging هنوز اجرا نشده‌اند.
