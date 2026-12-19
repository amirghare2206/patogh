# مانیفست تحویل اصلاحات بازبینی پاتوق V14

- مبنا: سورس کامل ZIP ارسالی کاربر، استخراج‌شده از `PATOGH_LATEST_FULL_SOURCE.zip`.
- نوع تحویل: سورس کامل کاری + اصلاحات ایستای بازبینی + گزارش فنی.
- وضعیت انتشار: NOT A RELEASE.
- Branch/Commit: داخل ZIP مبنا `.git` وجود نداشت؛ از روی ZIP قابل تأیید نیست. لاگ قبلی کاربر Branch `work/v14-phase3-integration` و HEAD `d92dcf5` را نشان داده بود.

## اصلاحات این بسته

1. یکسان‌سازی دسترسی به `SocialHubPage` و `ServicesHubPage` برای participant، venue، coordinator، organizer و admin در `RootShell`.
2. بازنشانی تب ناوبری هنگام تغییر نقش.
3. حذف بلوک تکراری اطلاعات تکمیلی در `ProfileSetupPage`.
4. تکمیل فیلدهای ویژگی‌ها/خدمات و تصاویر اجباری میزبان در فرم حرفه‌ای.
5. افزودن فیلدهای گواهی/نمونه‌کار هماهنگ‌کننده و نمونه‌کار برگزارکننده.
6. اعتبارسنجی ورودی‌های عددی فرم حرفه‌ای.
7. نمایش انصراف در وضعیت `needs_changes`.
8. هدایت کاربر به صفحه پیگیری پس از ثبت درخواست.
9. مهار خطای همگام‌سازی اولیه نقش‌ها و عدم نمایش درخواست آنلاین در Demo.
10. الزام توضیح در UI ادمین برای رد یا درخواست اصلاح.

## کنترل‌ها

- `tool/preflight_v14_working.py`: 53 کنترل ساختاری PASS پس از افزودن کنترل‌های فاز چهارم.
- کنترل‌های ساختاری اختصاصی اصلاحات: PASS.
- Flutter/Dart در محیط بسته‌بندی حاضر نبود؛ format/analyze/test/build نسخه اصلاح‌شده اجرا نشده‌اند.
- Migrationهای Supabase اجرا نشده‌اند.

## موارد باز مسدودکننده Staging

- Migration جدید هنوز روی Staging اجرا نشده و با schema/migration history واقعی تطبیق داده نشده است.
- اگر درخواست باز تکراری از قبل وجود داشته باشد، Migration عمداً fail می‌شود و ابتدا باید موارد تکراری دستی بررسی شوند.
- مسیر RPC/Storage باید با دو حساب متقاضی و ادمین، شامل قطع شبکه و تلاش برای اتصال سند به درخواست کاربر دیگر، تست شود.
- صفحه عمومی پروفایل و گالری اکنون در سورس اضافه شده است؛ اما Migration `20261212150000` و تست anonymous/active-role در Staging هنوز اجرا نشده‌اند.
- سرویس‌های Local-only و داشبوردهای نقش هنوز به backend واقعی وصل نشده‌اند.


## فاز چهارم

- Migration: `backend/supabase/migrations/20261212150000_v14_public_professional_profiles.sql`.
- RPC: `get_public_professional_profile_v14`.
- صفحه: `lib/pages/professional_public_profile_page.dart`.
- گزارش و چک‌لیست: `docs/PATOGH_V14_PHASE4_IMPLEMENTATION_REPORT_FA.md` و `docs/PATOGH_V14_PHASE4_CHECKLIST_FA.md`.
- نقشه ادامه فازهای ۵ تا ۱۰: `docs/PATOGH_V14_POST_PHASE3_ROADMAP_FA.md`.

این بسته نباید مستقیماً به Production منتقل شود.
