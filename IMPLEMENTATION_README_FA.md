# بسته اجرایی معماری پاتوق V14 — گام اول

این بسته از Snapshot `patogh-14-unified-qa.zip` استخراج شده و فایل‌های معماری نقش حرفه‌ای را اضافه می‌کند.

## مبنای سورس

SHA256 سورس ورودی: `5ee85ddb38f560dfafb17eb2dd379d193f039a8db903a227dc6b0b044767270a`

مانیفست داخل ZIP، پایه `f508dff` به‌علاوه تغییرات Snapshot یکپارچه را اعلام می‌کند. این بسته را با `d92dcf5` یکسان فرض نکنید؛ ابتدا روی شاخه هدف diff بگیرید.

## تغییرات افزوده‌شده

- مدل Dart درخواست نقش حرفه‌ای و اسناد.
- RPC ثبت اتمیک درخواست و پروفایل اختصاصی.
- سه جدول پروفایل حرفه‌ای میزبان، هماهنگ‌کننده و برگزارکننده.
- bucket خصوصی اسناد حرفه‌ای با محدودیت مسیر مالک و حجم/MIME.
- ثبت metadata سند، حذف فایل orphan در صورت شکست ثبت metadata.
- RPC بازبینی ادمین با سه تصمیم تأیید، رد و درخواست اصلاح.
- عدم تغییر `profiles.role` هنگام تأیید جدید تا مدل چندنقشی با فیلد تک‌نقشی قدیمی overwrite نشود.
- سند معماری هدف و فهرست صفحات Snapshot.

## فایل‌های تغییرکرده/افزوده‌شده

1. `lib/models/professional_role_application.dart` (جدید)
2. `lib/services/platform_services.dart` (افزودن APIهای submit/review/upload/signed URL)
3. `backend/supabase/migrations/20261212120000_v14_professional_role_architecture.sql` (جدید)
4. `docs/PATOGH_V14_TARGET_ARCHITECTURE_FA.md` (جدید)
5. `docs/PATOGH_V14_PHASE1_IMPLEMENTATION_REPORT_FA.md` (جدید)
6. `docs/PATOGH_V14_PAGE_INVENTORY_FA.md` (جدید)

## اعتبارسنجی انجام‌شده

- `python3 tool/preflight_v14_working.py`: 28 کنترل PASS.
- کنترل‌های ساختاری اختصاصی migration: انجام‌شده.
- `flutter analyze`, `flutter test`, Build APK: اجرا نشده؛ Flutter/Dart CLI در محیط حاضر نصب نیست.
- اجرای Migration روی Supabase: اجرا نشده.

## نصب امن

1. روی شاخه کاری مستقل، این patch را اعمال کنید.
2. ابتدا diff را بازبینی کنید.
3. از Supabase Staging backup بگیرید و schema موجود را بررسی کنید.
4. Migration را فقط روی Staging اجرا کنید.
5. با دو حساب کاربری و یک حساب ادمین، RLS و RPC را تست کنید.
6. تا تکمیل UI فرم‌ها و پنل ادمین، مسیرهای قدیمی RoleCenter را به‌عنوان مسیر legacy در نظر بگیرید.
7. روی Production اجرا نکنید.

## چه چیزهایی هنوز تکمیل نشده‌اند

این بسته بازنویسی کل برنامه نیست. فرم‌های UI اختصاصی، ادغام RoleCenter/ProfileSetup/AdminApprovals، بازنگری کامل سیاست‌های RLS سایر دامنه‌ها، state machine رویداد، تکمیل سرویس‌ها/اجتماع و تست نهایی هنوز در شاخه‌های بعدی کار هستند.


## فاز دوم — فرم‌های حرفه‌ای و بررسی ادمین

جزئیات تغییرات، محدودیت‌ها و تست‌های انجام‌نشده در `docs/PATOGH_V14_PHASE2_IMPLEMENTATION_REPORT_FA.md` ثبت شده است. این بسته هنوز نیازمند اجرای `dart format`, `flutter analyze`, `flutter test` و تست Migration/RLS در Staging است.


## فاز سوم — چرخه درخواست نقش حرفه‌ای

گزارش تغییرات، migration مبنا، تست‌های انجام‌شده و موارد باز در `docs/PATOGH_V14_PHASE3_IMPLEMENTATION_REPORT_FA.md` و چک‌لیست `docs/PATOGH_V14_PHASE3_CHECKLIST_FA.md` آمده است.


فاز سوم همچنین گردش تصاویر عمومی میزبان، تفکیک bucket عمومی و خصوصی، و تازه‌سازی Realtime نقش‌ها را یکپارچه می‌کند. صفحه عمومی/نمایشگاهی میزبان هنوز نیازمند فاز بعدی است.


## فاز چهارم — پروفایل عمومی حرفه‌ای

- صفحه عمومی venue/coordinator/organizer اضافه شده است.
- RPC عمومی فقط فیلدهای allow-list را پس از فعال بودن نقش در `user_roles` برمی‌گرداند.
- مدارک، شماره تماس مستقیم، نشانی دقیق و شناسه‌های حقوقی در خروجی عمومی نیستند.
- Migration جدید: `20261212150000_v14_public_professional_profiles.sql`.
- وضعیت اجرا: فقط سورس؛ Staging هنوز اجرا/تأیید نشده است.
- نقشه راه ادامه: `docs/PATOGH_V14_POST_PHASE3_ROADMAP_FA.md`.


## R8 — محافظت نهایی گردش‌کار درخواست مکان
Migration `20261215220000_v14_venue_booking_edge_case_hardening.sql` باید پس از R7 اجرا شود. این نسخه تغییر برنامه رویداد هنگام انتظار پاسخ میزبان، کاهش ظرفیت ناسازگار با درخواست‌های معلق، حذف/انتقال سالن دارای رزرو فعال و لغو درخواست پذیرفته‌شده هنگام لغو رویداد را در دیتابیس کنترل می‌کند. راهنمای اجرا در `docs/V15_VENUE_BOOKING_STAGING_RUNBOOK_FA.md` و SQL probe در `docs/V15_VENUE_BOOKING_STAGING_SQL_CHECKS.sql` است.


## R9 — ممیزی یکپارچگی سرویس‌ها
Migration `20261215230000_v14_cross_service_consistency_hardening.sql` پس از R8 اجرا می‌شود. این نسخه چرخه آزادسازی مکان پس از رد/لغو رویداد، تفکیک ثبت‌نام همایش از رزرو عادی، ظرفیت مشترک همایش، کنترل ورود و مدیریت فعال همایش، اتصال واقعی شبکه‌های اجتماعی پروفایل و Feature Flag مستقل Batchها را تکمیل می‌کند. گزارش در `docs/V14_CROSS_SERVICE_AUDIT_R9_FA.md` و SQL probe در `docs/V14_CROSS_SERVICE_STAGING_SQL_CHECKS.sql` است.

## V15 — سیاست‌گذاری قیمت و هوشمندی بازار
Migration `20261215240000_v14_pricing_governance_intelligence.sql` را پس از R9 اجرا کنید. معماری در `docs/V14_PRICING_GOVERNANCE_ARCHITECTURE_FA.md`، راهنمای Staging در `docs/V15_PRICING_GOVERNANCE_STAGING_RUNBOOK_FA.md` و SQL probe در `docs/V15_PRICING_GOVERNANCE_STAGING_SQL_CHECKS.sql` قرار دارد. گیت انتشار مستقل `PATOGH_PRICING_GOVERNANCE_STAGING_VERIFIED` تا پایان آزمون واقعی Staging باید false بماند.


## V16 — اعتبار متقابل و پروفایل حرفه‌ای
Migration `20261215250000_v14_cross_role_reputation_profiles_v16.sql` موتور اعتبار مشترک چهار نقش را اضافه می‌کند. امتیازها فقط از ارتباط‌های تأییدشده در رویدادهای تکمیل‌شده عمومی/اسپانسری ثبت می‌شوند؛ شاخص‌ها بر اساس نقش متفاوت‌اند؛ سطح‌بندی با حداقل تعداد تجربه و امتیاز تعدیل‌شده انجام می‌شود. پروفایل عمومی، داشبورد اعتبار و صفحه جزئیات رویداد از RPCهای سرور استفاده می‌کنند. راهنمای Staging در `docs/V16_ROLE_REPUTATION_STAGING_RUNBOOK_FA.md` است.


## تحویل V17 — ۱۶ دسامبر ۲۰۲۶

آخرین سورس ارسالی V16 مبنای V17 Deep Audit Repair قرار گرفت. گزارش کامل در `docs/V17_DEEP_AUDIT_REPORT_FA.md` و راهنمای پذیرش فقط برای Staging در `docs/V17_DEEP_AUDIT_STAGING_RUNBOOK_FA.md` است. Migration جدید `20261216110000_v17_deep_audit_profile_security_moderation_dependents.sql` است. نتیجه Preflight ایستا ۴۶۱/۴۶۱ و ممیزی ایستای امنیت ۰ یافته مسدودکننده بود؛ Runtime/Build و اجرای SQL روی Staging هنوز انجام نشده‌اند. این بسته Production-ready نیست.


## ادامه توسعه V23
برای عملیات سازمانی و اسپانسری پنل ادمین، مانیفست `SOURCE_MANIFEST_V23_FA.md` و راهنمای `docs/V23_ENTERPRISE_ADMIN_STAGING_RUNBOOK_FA.md` را ببینید. Migration نسخه ۲۳ پس از V22 و فقط در Staging اجرا شود.


## ادامه توسعه V24 — ممیزی پنج‌نقشی
برای اصلاحات یکپارچگی بین شرکت‌کننده، میزبان، هماهنگ‌کننده، برگزارکننده و مدیر سامانه، Migration نسخه ۲۴ و راهنمای `docs/V24_FIVE_ROLE_INTEGRATION_STAGING_RUNBOOK_FA.md` را ببینید. این نسخه پس از V23 و فقط ابتدا در Staging اجرا شود.


## ممیزی پنج‌نقشی V24
گزارش یافته‌ها و اصلاحات یکپارچگی در `docs/V24_FIVE_ROLE_INTEGRATION_AUDIT_REPORT_FA.md` و راهنمای پذیرش در `docs/V24_FIVE_ROLE_INTEGRATION_STAGING_RUNBOOK_FA.md` قرار دارد. اجرای Staging و آزمون واقعی پنج نقش قبل از Production الزامی است.
