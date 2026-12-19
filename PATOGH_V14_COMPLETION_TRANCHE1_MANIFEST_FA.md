# مانیفست بسته تکمیل پاتوق V14 — مرحله اول

## مبنا
`PATOGH_V14_MARKET_READINESS_RETRY_20261213.zip`

## نسخه خروجی
`v14-service-completion-tranche1-20261213`

## تغییرات واقعی این مرحله
1. اتصال تقویم عمومی به RPC سرور و حذف داده نمونه از حالت متصل.
2. اتصال مناسبت‌های شخصی به RPCهای مالک‌محور.
3. ایجاد و بازیابی یادآورهای پایدار در Supabase.
4. جلوگیری از نمایش یا ثبت اشتراک مناسبت و یادآوری گروهی تا زمان تکمیل مجوزهای واقعی اعضا.
4. افزودن RPC حذف مناسبت شخصی.
5. افزودن پردازشگر امن صف یادآورها با دسترسی service_role.
6. افزودن Edge Function محافظت‌شده با secret مستقل برای اجرای زمان‌بندی‌شده.
7. اتصال بررسی مموریال در پنل ادمین به RPC.
8. اصلاح Realtime برای نام واقعی جدول‌های تقویم و سرویس‌ها.
9. انتخاب تاریخ مناسبت از Date Picker به‌جای متن آزاد.
10. غیرفعال‌کردن گزینه یادآوری برای حلقه تا زمان پیاده‌سازی واقعی audience delivery.

## فایل‌های تغییرکرده/افزوده‌شده
- `LATEST_VERSION.txt`
- `README.md`
- `lib/services/platform_services.dart`
- `lib/state/v11_state.dart`
- `lib/pages/time_occasion_hub_page.dart`
- `lib/pages/admin/time_engine_admin_page.dart`
- `lib/pages/services_hub_page.dart`
- `backend/supabase/migrations/20261213140000_v14_calendar_reminders.sql`
- `backend/supabase/functions/process-occasion-reminders/index.ts`
- `backend/supabase/config.toml`
- `tool/preflight_calendar_v14.py`
- `docs/PATOGH_V14_COMPLETION_TRANCHE1_FA.md`

## کنترل‌های اجراشده
- Preflight فازهای ۵ تا ۱۰: ۷۳/۷۳ موفق.
- Preflight پایه V14: موفق.
- Preflight آمادگی بازار: ۲۸/۲۸ موفق.
- Preflight تقویم/یادآورها: ۲۸/۲۸ موفق.
- ZIP ورودی: سالم.
- بررسی SDK: Flutter، Dart و psql در محیط اجرا موجود نیستند؛ بنابراین تست کامپایل Flutter و اجرای واقعی SQL انجام نشده است.

## ترتیب اجرا
Migration جدید `20261213140000_v14_calendar_reminders.sql` فقط روی Staging و پس از migrationهای قبلی تا `20261213130000_v14_memorial_core.sql` اجرا شود. قبل از اجرا backup و schema diff لازم است.

## محدودیت‌های باقیمانده
این بسته هنوز Release عمومی نیست. فیدهای معتبر تقویم، اعلان Push واقعی، یادآوری به حلقه، خاطرات، سورپرایز، گل‌ریزون، باشگاه، همایش، اسپانسری، سازمانی، دستیار هوشمند، موتورهای شطرنج/تخته‌نرد، درگاه پرداخت و آزمون پنج‌نقشی Staging هنوز باید تکمیل/تأیید شوند.
