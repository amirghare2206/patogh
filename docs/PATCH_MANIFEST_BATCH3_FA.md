# مانیفست تغییرات Batch 3

## مبنا
`PATOGH_V14_BATCH2_20261214.zip`

## Migrationهای جدید
- `backend/supabase/migrations/20261214180000_v14_clubs_conferences.sql`
- `backend/supabase/migrations/20261214190000_v14_sponsorship_enterprise.sql`

## فایل‌های Dart تغییرکرده
- `lib/config/app_config.dart`
- `lib/services/platform_services.dart`
- `lib/pages/membership_clubs_page.dart`
- `lib/pages/conference_center_page.dart`
- `lib/pages/create_event_page.dart`
- `lib/pages/sponsorship_page.dart`
- `lib/pages/enterprise_page.dart`
- `lib/pages/services_hub_page.dart`
- `lib/pages/ecosystem_hub_page.dart`

## ابزار کنترل
- `tool/preflight_v14_batch3.py`

## مستندات جدید
- `docs/V14_BATCH3_CLUBS_CONFERENCES_SPONSORSHIP_ENTERPRISE_FA.md`
- `docs/QA_RESULTS_BATCH3_FA.md`
- `docs/DEPLOYMENT_GUIDE_BATCH3_FA.md`
- `docs/PATCH_MANIFEST_BATCH3_FA.md`

## نکات کلیدی
- جداول باشگاه، همایش، سازمان، پیشنهادها، اسپانسری و دعوت‌ها از طریق RPCهای کنترل‌شده استفاده می‌شوند.
- قابلیت‌های Batch 3 تا زمان تست Staging با `PATOGH_V14_BATCH3_SERVICES_ENABLED` خاموش‌اند.
- پرداخت اشتراک باشگاه، بلیت پولی همایش، پرداخت فاکتور سازمانی، مصرف اعتبار B2E در checkout و انتقال وجه اسپانسر در این بسته فعال نشده‌اند.
- QR تصویری/اسکن دوربین هنوز پیاده نشده؛ check-in با کد ثبت‌نام انجام می‌شود.
- هیچ Migration روی Production اجرا نشده است.
