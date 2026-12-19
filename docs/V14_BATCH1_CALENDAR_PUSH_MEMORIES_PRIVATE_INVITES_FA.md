# پاتوق V14 — بسته ۱: تقویم، اعلان‌ها، خاطرات و دعوت‌نامه خصوصی

این بسته فقط دو مورد اول برنامه تکمیل را پوشش می‌دهد:

1. زیرساخت مشترک تقویم، فیدهای معتبر، FCM و اعلان‌های حلقه.
2. خاطرات، آلبوم و دعوت‌نامه خصوصی.

هیچ‌یک از قابلیت‌های سورپرایز، گل‌ریزون، پرداخت، باشگاه، همایش، اسپانسری، سازمانی، دستیار هوشمند یا موتورهای بازی در این بسته به‌عنوان قابلیت تکمیل‌شده معرفی نمی‌شود.

## تغییرات اصلی

### تقویم و حلقه

- همگام‌سازی فیدهای Nager.Holidays v4، Timestamp.ir، AlAdhan Hijri و iCalendar/ICS.
- فیدهای ICS فقط از میزبان‌هایی دریافت می‌شوند که در `CALENDAR_FEED_ALLOWED_HOSTS` مجاز شده باشند؛ Redirect به میزبان دیگر پذیرفته نمی‌شود.
- مدیریت منبع و فعال/غیرفعال‌سازی فید از پنل تقویم ادمین.
- ثبت وضعیت آخرین همگام‌سازی، تعداد رکورد و خطای هر منبع.
- یادآورهای شخصی و مناسبت‌های حلقه در دیتابیس نگهداری می‌شوند.
- اعضای حلقه فقط در صورت پذیرش عضویت و فعال‌کردن دریافت یادآور، اعلان مناسبت دریافت می‌کنند.
- صف پایدار ارسال Push و Edge Function مستقل برای ارسال FCM.
- ثبت/حذف توکن دستگاه، پاک‌سازی توکن هنگام خروج، نمایش اعلان در حالت foreground و مسیریابی اعلان‌های بازشده.
- ساخت کانال اعلان Android با شناسه ثابت `patogh_notifications`.

### خاطرات، آلبوم و دعوت‌نامه خصوصی

- ایجاد و نمایش کپسول خاطرات رویدادها از سرور.
- ثبت خاطره متنی، دفتر یادگاری، تصویر، ویدئو و صوت با فایل خصوصی Storage.
- سطح دسترسی خاطره: خصوصی، شرکت‌کنندگان رویداد یا حلقه انتخاب‌شده.
- انتشار خاطره در تایم‌لاین عمومی تا آماده‌شدن مسیر کامل بررسی/تأیید محتوا در UI و Backend نمایش داده نمی‌شود و RPC نیز آن را رد می‌کند.
- کنترل دسترسی URL امضاشده بر اساس عضویت، مجوز، وضعیت بررسی و مهلت نگهداری فایل.
- ایجاد مراسم خصوصی، دعوت کاربر ثبت‌نام‌شده با شماره موبایل یا دعوت اعضای پذیرفته‌شده یک حلقه.
- جلوگیری از دعوت تکراری فعال، کنترل ظرفیت با احتساب همراهان و محدودکردن تعداد همراه مطابق تنظیم صاحب مراسم.
- ثبت پاسخ RSVP و تعداد همراه؛ نشانی دقیق فقط پس از پذیرش دعوت به مهمان نمایش داده می‌شود.
- ارسال دعوت و پاسخ‌ها به مرکز اعلان‌ها و صف Push.
- ارسال پیامک و انتشار عمومی دعوت‌نامه در این بسته فعال نیست؛ این دو مورد به زیرساخت پرداخت/پیامک و آزمون جداگانه نیاز دارند.

## منابع فید تقویم

- **Nager.Date v4:** تعطیلات عمومی کشورهای موجود در فهرست پشتیبانی‌شده؛ ایران در فهرست فعلی آن نیست، بنابراین برای تقویم ایران از Timestamp.ir یا ICS رسمی استفاده کن. پیش از استفاده تجاری، شرایط استفاده ارائه‌دهنده را بررسی کن. مستندات و فهرست کشورها: https://nagerholidays.com/api
- **Timestamp.ir:** فید رویدادهای تقویم ایران؛ نیازمند Secret سمت سرور `TIMESTAMP_IR_API_KEY`. این منبع ارائه‌دهنده تقویم است و به‌تنهایی مرجع ابلاغ رسمی دولتی تلقی نمی‌شود.
- **AlAdhan:** تاریخ‌های قمری محاسباتی؛ روش پیش‌فرض HJCoSA است و ممکن است با تقویم مبتنی بر رؤیت محلی اختلاف داشته باشد. مستندات: https://aladhan.com/prayer-times-api
- **ICS:** فقط با HTTPS و میزبان allowlist شده در `CALENDAR_FEED_ALLOWED_HOSTS`. در این نسخه، رویدادهای ساده `VEVENT` با `UID` و `DTSTART` خوانده می‌شوند؛ تکرارهای `RRULE` و استثناهای `EXDATE` هنوز گسترش داده نمی‌شوند.

برای تعطیلاتی که نیازمند قطعیت رسمی در ایران هستند، منبع رسمی تأییدشده باید جداگانه از طریق ICS مجاز یا ثبت دستی ادمین اضافه شود؛ Nager و AlAdhan به‌تنهایی مرجع اعلام رسمی ایران محسوب نمی‌شوند.

## ترتیب Migration

روی **Supabase Staging** و پس از اطمینان از نصب Bootstrap V12 و Migrationهای قبلی، به ترتیب اجرا شود:

1. `backend/supabase/migrations/20261213130000_v14_memorial_core.sql`
2. `backend/supabase/migrations/20261213140000_v14_calendar_reminders.sql`
3. `backend/supabase/migrations/20261214150000_v14_push_circle_calendar_feeds.sql`
4. `backend/supabase/migrations/20261214160000_v14_memories_private_events.sql`

Migration چهارم در این بسته فقط شامل خاطرات و دعوت‌نامه خصوصی است؛ بخش همایش عمداً از این بسته جدا شده است.

## Edge Functions و Secrets

Deploy این Functionها:

- `process-occasion-reminders`
- `push-send`
- `sync-calendar-feeds`
- `get-media-url`
- `validate-media` (موجود در نسخه پایه)

Secrets سمت Supabase:

- `PATOGH_REMINDER_CRON_SECRET` — حداقل ۳۲ کاراکتر.
- `PATOGH_PUSH_CRON_SECRET` — حداقل ۳۲ کاراکتر.
- `PATOGH_CALENDAR_SYNC_SECRET` — حداقل ۳۲ کاراکتر.
- `FCM_SERVICE_ACCOUNT_JSON` — JSON حساب سرویس Firebase با دسترسی ارسال پیام.
- `FCM_PROJECT_ID` — شناسه پروژه Firebase؛ باید دقیقاً با `project_id` داخل JSON حساب سرویس یکسان باشد.
- `PATOGH_WEB_APP_URL` — نشانی HTTPS نسخه Web برای بازکردن مستقیم برنامه با لمس Push؛ در صورت تنظیم‌نشدن، Service Worker از scope نصب‌شده استفاده می‌کند.
- `TIMESTAMP_IR_API_KEY` — کلید API ارائه‌دهنده Timestamp.ir.
- `CALENDAR_FEED_ALLOWED_HOSTS` — فهرست hostnameهای مجاز ICS، جداشده با کاما.

`SUPABASE_URL` و `SUPABASE_SERVICE_ROLE_KEY` باید در محیط Edge Functions در دسترس باشند. کلید Service Role یا JSON حساب Firebase نباید داخل برنامه Flutter، Git یا فایل ZIP قرار گیرد.

## زمان‌بندی پیشنهادی سمت سرور

- `process-occasion-reminders`: هر یک دقیقه.
- `push-send`: هر یک دقیقه؛ صف خودش retry و backoff دارد.
- `sync-calendar-feeds`: هر ۶ تا ۲۴ ساعت، متناسب با محدودیت ارائه‌دهنده و مقدار `sync_interval_minutes` منبع.

هر درخواست باید Secret مربوط به همان Function را در Header بفرستد:

- `x-patogh-reminder-secret`
- `x-patogh-push-secret`
- `x-patogh-calendar-secret`

زمان‌بندی تا زمان تنظیم Cron/HTTP Scheduler در پروژه Staging فعال محسوب نمی‌شود. جدول صف Push و جدول اجرای فیدها عمداً Policy کاربری ندارند و فقط با Service Role از Edge Functionها قابل دسترسی‌اند؛ RLS بدون Policy دسترسی کاربران را مسدود می‌کند.

## Firebase Staging

برای ساخت Android Staging این GitHub Secrets لازم‌اند:

- `PATOGH_STAGING_FIREBASE_API_KEY`
- `PATOGH_STAGING_FIREBASE_AUTH_DOMAIN`
- `PATOGH_STAGING_FIREBASE_PROJECT_ID`
- `PATOGH_STAGING_FIREBASE_STORAGE_BUCKET`
- `PATOGH_STAGING_FIREBASE_MESSAGING_SENDER_ID`
- `PATOGH_STAGING_FIREBASE_APP_ID`

برای Web علاوه بر موارد بالا:

- `PATOGH_STAGING_FCM_VAPID_KEY`

Workflowهای Staging در صورت نبود پیکربندی Firebase/VAPID متوقف می‌شوند تا خروجی‌ای که Push در آن خاموش است به‌اشتباه نسخه Push-ready تلقی نشود.

## محدودیت آزمون این بسته

این محیط Flutter/Dart، Deno، PostgreSQL CLI و دسترسی به Supabase Staging ندارد. بنابراین:

- کنترل‌های Python ایستا و TypeScript با `tsc` قابل اجرا هستند.
- اجرای `flutter analyze`، `flutter test` و Build واقعی Android/Web در این محیط تأیید نمی‌شود.
- Migrationها در این محیط روی دیتابیس اجرا نشده‌اند.
- دریافت واقعی FCM، Cron، Storage و RLS باید در Staging با Secrets واقعی آزمایش شود.

Production در این مرحله نباید تغییر کند.
