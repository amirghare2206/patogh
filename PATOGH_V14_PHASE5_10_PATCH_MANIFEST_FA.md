# مانیفست بسته کاری V14 — توسعه پس از فاز چهارم

## مبنای سورس
`PATOGH_V14_PHASE4_INTEGRATED_WORKING_SOURCE_20261212.zip`

## تغییرات این بسته

### Backend
- `backend/supabase/migrations/20261213100000_v14_operational_lifecycle_and_notifications.sql`
  - state machine رویداد و ماتریس انتقال وضعیت
  - RPC داشبورد عملیاتی محدود به نقش فعال و مالکیت/تخصیص
  - RPC ثبت حضور با audit trail
  - trigger همگام‌سازی ظرفیت و وضعیت full/booking_open
  - اعلان‌های پایدار در تغییر وضعیت رویداد و ثبت حضور
  - RPC خواندن/علامت‌گذاری اعلان‌ها با مالکیت کاربر
  - RLS و revoke دسترسی مستقیم روی جداول audit/check-in

### Flutter
- `lib/services/platform_services.dart`: اتصال RPCهای عملیاتی و اعلان‌ها
- `lib/widgets/role_operations_panel.dart`: پنل مشترک داده‌محور
- `lib/pages/venue_dashboard_page.dart`: حذف آمار ساختگی و اتصال داده واقعی
- `lib/pages/coordinator_dashboard_page.dart`: حذف شرکت‌کننده‌های نمونه و اتصال تخصیص/چک‌این
- `lib/pages/organizer_dashboard_page.dart`: حذف شاخص‌ها و وضعیت‌های نمونه
- `lib/pages/host_dashboard_page.dart`: حذف آمار ساختگی و نمایش شرط فعال‌بودن نقش حرفه‌ای
- `lib/pages/notifications_page.dart`: اعلان‌های پایدار، خواندن تکی و خواندن همه
- `lib/pages/game_page.dart`: جلوگیری از ورود به شطرنج/تخته‌نرد تا تکمیل موتور قوانین

### ابزار و مستندات
- `tool/preflight_v14_phase5_10.py`
- `docs/PATOGH_V14_PHASE5_6_8_IMPLEMENTATION_REPORT_FA.md`
- `docs/PATOGH_V14_PHASE5_10_DELIVERY_STATUS_FA.md`
- `docs/PATOGH_V14_POST_PHASE3_ROADMAP_FA.md`

## کنترل‌های اجراشده در بسته‌سازی
- 39 کنترل ایستای قرارداد سورس: PASS
- بررسی تعادل پرانتزها و delimiterهای migration: PASS
- بررسی وجود BEGIN/COMMIT: PASS
- بررسی نبودن شناسه Production در migration جدید: PASS
- بررسی ZIP نهایی: باید هنگام بسته‌بندی اجرا شود.

## موارد اجرا‌نشده / نیازمند محیط واقعی
- `dart format`, `flutter analyze`, `flutter test`, Android/Web build در این محیط اجرا نشده‌اند.
- Migration روی Staging اجرا نشده است.
- تست واقعی RLS/RPC با حساب‌های جداگانه انجام نشده است.
- فاز ۷ هنوز به اتصال کامل همه سرویس‌های محلی/نمونه‌ای به Repository/RPC نرسیده است.
- فاز ۹ موتور شطرنج و تخته‌نرد ندارد؛ این دو بازی در UI غیرفعال شده‌اند.
- فاز ۱۰ ممیزی جامع همه جداول و RPCهای قدیمی، بتای ۱۰ نفره و انتشار امضاشده را شامل می‌شود و هنوز بسته نشده است.

## محدودیت محیط
این بسته سورس کاری توسعه‌یافته است و مجوز اجرای Migration یا انتشار Production محسوب نمی‌شود.


## اصلاح تکمیلی ۱۳ دسامبر ۲۰۲۶ — فازهای ۷ و ۱۰

Migration جدید:
`backend/supabase/migrations/20261213110000_v14_phase7_10_hardening.sql`

- RPCهای ساخت/فهرست/حمایت/بررسی درخواست رویداد
- محدودکردن تغییر وضعیت درخواست رویداد به RPC ادمین و بستن UPDATE مستقیم
- RPC ساخت، claim، پاسخ و لغو دعوت‌نامه؛ بستن INSERT/UPDATE/DELETE مستقیم
- کنترل مالکیت دعوت‌نامه، token claim، انقضا و سقف plus-one
- اصلاح ظرفیت رویداد قبلی و جدید در تغییر event_id رزرو
- بستن check-in رویدادهای بسته و جلوگیری از اعلان تکراری
- حذف EXECUTE پیش‌فرض PUBLIC/anon از SECURITY DEFINERها و اعطای دسترسی صریح به authenticated/service_role بر اساس allow-list
- اتصال درخواست رویداد AppState به RPC و Realtime

کنترل‌ها:
- `python3 tool/preflight_v14_working.py`: PASS
- `python3 tool/preflight_v14_phase5_10.py`: 73/73 PASS
- `python3 tool/audit_v14_security.py`: 0 blocking static findings؛ 20 جدول RLS بدون policy صریح برای بررسی انسانی فهرست شدند.
- بررسی delimiterهای 137 فایل Dart: بدون عدم‌توازن
- Flutter/Dart CLI و Supabase در محیط بسته‌سازی در دسترس نبودند؛ compile/test/SQL execution و Staging RLS همچنان تأیید نشده‌اند.

گزارش تفصیلی:
`docs/PATOGH_V14_PHASE7_10_REPAIR_REPORT_FA.md`
