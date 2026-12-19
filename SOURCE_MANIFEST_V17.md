# مانیفست سورس یکپارچه پاتوق V17

- مبنای اصلی: `PATOGH_V14_ROLE_REPUTATION_PROFILES_V16_20261215(2).zip`
- تعداد فایل‌های مبنا: ۴۶۶
- تعداد Migrationهای مبنا: ۳۵
- تعداد فایل‌های پایه اصلاح‌شده: ۱۷
- تعداد فایل‌های جدید: ۹
- تعداد فایل‌های نهایی: ۴۷۵
- تعداد Migrationهای نهایی: ۳۶
- Migration افزوده‌شده: `backend/supabase/migrations/20261216110000_v17_deep_audit_profile_security_moderation_dependents.sql`
- Preflight ایستا: ۴۶۱/۴۶۱ موفق
- ممیزی ایستای امنیت: ۰ یافته مسدودکننده
- وضعیت Runtime/Build/Staging: اجرا نشده؛ پذیرش Staging همچنان الزامی است.

## فایل‌های پایه اصلاح‌شده
- `IMPLEMENTATION_README_FA.md`
- `SHA256SUMS.txt`
- `lib/models/user_profile.dart`
- `lib/pages/admin/admin_dashboard_page.dart`
- `lib/pages/auth/personality_test_page.dart`
- `lib/pages/auth/profile_setup_page.dart`
- `lib/pages/booking_builder_page.dart`
- `lib/pages/coordinator_dashboard_page.dart`
- `lib/pages/create_event_page.dart`
- `lib/pages/dependents_page.dart`
- `lib/pages/edit_profile_page.dart`
- `lib/pages/organizer_dashboard_page.dart`
- `lib/pages/post_event_feedback_page.dart`
- `lib/pages/role_reputation_dashboard_page.dart`
- `lib/services/platform_services.dart`
- `lib/state/app_state.dart`
- `lib/widgets/role_operations_panel.dart`

## فایل‌های جدید
- `SOURCE_MANIFEST_V17.md`
- `backend/supabase/migrations/20261216110000_v17_deep_audit_profile_security_moderation_dependents.sql`
- `docs/RELEASE_NOTES_V17_FA.md`
- `docs/V17_DEEP_AUDIT_REPORT_FA.md`
- `docs/V17_DEEP_AUDIT_STAGING_RUNBOOK_FA.md`
- `docs/V17_DEEP_AUDIT_STAGING_SQL_CHECKS.sql`
- `lib/pages/admin/admin_role_review_moderation_page.dart`
- `lib/pages/professional_profile_edit_page.dart`
- `tool/preflight_v17_deep_audit.py`

## فایل‌های پایه حذف‌شده
هیچ‌کدام؛ تمام ۴۶۶ فایل پایه در سورس کاری حفظ شده‌اند.
