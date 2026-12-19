# راهنمای اجرای Staging یکپارچگی سرویس‌ها — R9

## ۱. مرز اجرا

این راهنما فقط برای پروژه Supabase/Firebase مخصوص Staging است. روی Production اجرا نکنید. پیش از Migration از دیتابیس Staging نسخه پشتیبان بگیرید و مطمئن شوید اپ Staging به همان پروژه متصل است.

## ۲. ترتیب Migration

تمام Migrationهای قبلی باید در همان پروژه Staging اعمال شده باشند. سپس به ترتیب زیر اجرا/بررسی شوند:

1. `20261215200000_v14_cross_role_integration_hardening.sql`
2. `20261215210000_v14_organizer_venue_booking_requests.sql`
3. `20261215220000_v14_venue_booking_edge_case_hardening.sql`
4. `20261215230000_v14_cross_service_consistency_hardening.sql`

تاریخچه `supabase_migrations.schema_migrations` را بررسی کنید؛ Migration اعمال‌شده را دوباره اجرا نکنید و تاریخچه را برای اجرای مجدد حذف نکنید.

## ۳. SQL smoke checks

در SQL Editor همان پروژه Staging، به ترتیب اجرا کنید:

1. `docs/V15_VENUE_BOOKING_STAGING_SQL_CHECKS.sql`
2. `docs/V14_CROSS_SERVICE_STAGING_SQL_CHECKS.sql`

نتیجه مورد انتظار فایل دوم:
`R9_STAGING_SCHEMA_OK: conference capacity/check-in/management, role operations, discovery and social-link privacy verified`

این دو فایل فقط ساختار، RLS، مجوزها و Triggerها را بررسی می‌کنند؛ آزمون چندحسابی را جایگزین نمی‌کنند.

## ۴. ساخت حساب‌های آزمون مستقل

- A: شرکت‌کننده فعال؛
- B: برگزارکننده فعال؛
- C: میزبان فعال با مکان تأییدشده و دارای قابلیت رزرو؛
- D: هماهنگ‌کننده فعال با تخصیص `checkin_only` به یک رویداد؛
- D2: هماهنگ‌کننده فعال با تخصیص `finance` یا `support`؛
- D3: هماهنگ‌کننده غیرفعال که تخصیص قدیمی دارد.

برای تست شبکه اجتماعی، حداقل دو حساب واقعی مستقل A و B لازم است. برای تست block، یک‌بار A مسدودکننده و بار دیگر B مسدودکننده باشد.

## ۵. فعال‌سازی مستقل Batchها در Build Staging

در `workflow_dispatch`:
- Batch 1 را فقط پس از Migrationهای آن فعال کنید؛
- Batch 2 را فقط پس از Migrationهای آن فعال کنید؛
- Batch 3 را پس از آزمون باشگاه/همایش/سازمانی فعال کنید؛
- Batch 4 را فقط در Staging فعال کنید.

برای آزمون یکپارچگی چهار نقش، هر چهار گزینه را فعال کنید. در Production این گزینه‌ها از Secretهای پذیرش واقعی خوانده می‌شوند.

## ۶. ترتیب آزمون رفتاری

سناریوهای 43 تا 62 در `docs/V14_CROSS_ROLE_STAGING_TEST_PLAN_FA.md` را اجرا کنید. ترتیب پیشنهادی:

1. تفکیک conference از رزرو عادی و Payment Intent؛
2. ظرفیت و lifecycle ثبت‌نام همایش؛
3. فهرست شرکت‌کنندگان در داشبورد چهار نقش؛
4. مجوزهای check-in برای D، D2 و D3؛
5. اعلان و Audit پس از check-in؛
6. رد/لغو رویداد دارای مکان accepted و الزام درخواست جدید؛
7. CRUD شبکه‌های اجتماعی، Realtime و پنج سطح دسترسی؛
8. آزمون مسدودسازی در هر دو جهت؛
9. آزمون Feature Flag از Home، Profile، Ecosystem و Notification؛
10. آزمون گیت انتشار با Batchها و گیت جامع.

## ۷. شواهد الزامی

برای هر سناریو:
- شناسه پروژه Staging و تاریخ/نسخه Build؛
- شناسه حساب آزمون و نقش فعال سروری؛
- شناسه رویداد، ثبت‌نام، مکان/سالن یا لینک اجتماعی؛
- پاسخ RPC و وضعیت نهایی ردیف‌ها؛
- Audit و اعلان مربوط؛
- تصویر دو دستگاه برای Realtime؛
- نتیجه مثبت و نتیجه منفی هر مجوز.

کلیدهای سرویس، JWT، رمز عبور و داده شخصی واقعی را در گزارش یا چت قرار ندهید.

## ۸. گیت انتشار R9

پس از موفقیت همه سناریوها و تأیید شواهد، Secret زیر را در GitHub Actions تنظیم کنید:

`PATOGH_CROSS_SERVICE_STAGING_VERIFIED=true`

این گیت علاوه بر گیت‌های مستقل `PATOGH_BATCH1_STAGING_VERIFIED` تا `PATOGH_BATCH4_STAGING_VERIFIED` لازم است. اجرای preflight، Build موفق یا SQL smoke به‌تنهایی مجوز تنظیم این Secret نیست.

## ۹. محدودیت‌های خارج از پذیرش R9

پرداخت بلیت پولی همایش، عضویت پولی باشگاه، تسویه واقعی اسپانسر/گل‌ریزون، پرداخت فاکتور B2B، SMS دعوت برای شماره بدون حساب، QR اسکن دوربین و ابزارهای اجرایی دستیار هنوز در محدوده فعال این Build نیستند. فعال‌سازی آن‌ها نیازمند مرحله مستقل، قراردادهای پرداخت/پیامک و آزمون‌های جداگانه است.
