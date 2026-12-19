# گزارش اصلاح خطاهای واقعی Flutter — V31 Compilation Candidate

**مرجع:** فایل `PATOGH_V30_TEST_RESULTS.log` تولیدشده در Codespaces، ۱۹ دسامبر ۲۰۲۶.

## وضعیت منبع
- `flutter pub get` برابر با exit code **0**.
- `flutter analyze` برابر با exit code **1**، و شامل **440 issue** و 148 خطای سطح `error` در 13 فایل بود؛ شمار زیادی از خطاهای صفحه تقویم مدیر ناشی از یک خطای اصلی رشته‌نویسی بودند.
- `flutter test` برابر با exit code **1**؛ ده تست واحد مستقل موفق شدند، اما `test/widget_test.dart` به‌علت خطاهای Compile بارگذاری نشد.

## اصلاحات هدفمند روی سورس
- اصلاح بستن پرانتز صفحه قیمت‌گذاری مدیر.
- اصلاح رشته درون‌یابی‌شده و پیام خطای تقویم/منابع مدیر.
- اصلاح رشته چندبخشی صفحه همایش.
- حذف `const` نابجا در رزرو و تغییر وضعیت رویداد.
- افزودن import نقش به صفحات پروفایل و ایجاد رویداد.
- سازگاری theme با API فعلی Flutter بدون تغییر فونت برند.
- سازگاری FilePicker با نسخه نصب‌شده.
- افزودن import MediaService در اتصال پیام‌رسان.
- حذف پارامتر دیگر پشتیبانی‌نشده `ownerId` در ساخت پست نمایشی.
- سازگار کردن خروجی `joinWaitlist` با امضای `Future<void>`.
- اصلاح استفاده از `BuildContext` در صفحه Stateless تایم‌لاین.
- اصلاح null-promotion در صفحه بازخورد پس از رویداد.
- اصلاح چهار مقدار int غیرnullable پس از اعتبارسنجی ورودی در ساخت رویداد.

## محدودیت بسیار مهم
در این محیط SDK Flutter/Dart موجود نیست. این بسته صرفاً **اصلاح سورس براساس خروجی واقعی Codespaces** است. هیچ ادعایی مبنی بر موفقیت `flutter analyze`, `flutter test`, `flutter build`, آزمون پنج نقش یا اتصال Supabase نداریم. برای پذیرش، همان تست‌ها باید دوباره در Codespaces اجرا شوند.

## خطرهای جانبی
- نسخه جدید `FilePicker` ممکن است رفتار انتخاب فایل در پلتفرم‌های مختلف را متفاوت کند؛ تست Android/Web الزامی است.
- جابه‌جایی import MediaService باید با آزمون رسانه/پیام واقعی تأیید شود.
- تغییرات به DB و RLS دست نزده‌اند.
- اگر تست‌های تازه خطای جدید نشان دادند، فقط همان خطاها را اصلاح کنید و بدون شواهد Runtime، انتشار عمومی انجام نشود.

## فایل‌های اصلاح‌شده
- `lib/pages/admin/admin_pricing_intelligence_page.dart`
- `lib/pages/admin/time_engine_admin_page.dart`
- `lib/pages/booking_builder_page.dart`
- `lib/pages/conference_center_page.dart`
- `lib/pages/create_event_page.dart`
- `lib/pages/post_event_feedback_page.dart`
- `lib/pages/profile_page.dart`
- `lib/pages/timeline_page.dart`
- `lib/services/media_service.dart`
- `lib/services/platform_services.dart`
- `lib/state/app_state.dart`
- `lib/theme/patogh_theme.dart`
- `lib/widgets/role_operations_panel.dart`
- `pubspec.yaml`
- `tool/preflight_v28_reference_design.py`
- `tool/preflight_v30_market_rc.py`
