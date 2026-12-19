# مانیفست تغییرات — Patogh V14 Batch 1

مبنای مقایسه: سورس `PATOGH_V14_COMPLETION_TRANCHE1_20261213.zip` با سورس تحویلی این بسته.

- SHA-256 سورس ورودی تأییدشده: `d364a86fe71ebb99849696fff8fb9cd2c6d5302953745c53de7a9b4b0931e4d4`

- فایل‌های مبنای قابل مقایسه: 340
- فایل‌های بسته فعلی: 354
- فایل‌های جدید: 14
- فایل‌های تغییرکرده: 29
- فایل‌های حذف‌شده: 11 فایل کش Python (`__pycache__`/`.pyc`) که خروجی اجرایی محسوب نمی‌شوند؛ هیچ فایل منبعی حذف نشده است.

## فایل‌های جدید

- `.github/workflows/build-staging-web.yml`
- `BATCH1_README_FA.md`
- `backend/supabase/functions/sync-calendar-feeds/index.ts`
- `backend/supabase/migrations/20261214150000_v14_push_circle_calendar_feeds.sql`
- `backend/supabase/migrations/20261214160000_v14_memories_private_events.sql`
- `docs/PATCH_MANIFEST_BATCH1_FA.md`
- `docs/QA_RESULTS_BATCH1_FA.md`
- `docs/RELEASE_NOTES_BATCH1_FA.md`
- `docs/V14_BATCH1_CALENDAR_PUSH_MEMORIES_PRIVATE_INVITES_FA.md`
- `tool/deno_globals.d.ts`
- `tool/generate_firebase_messaging_sw.py`
- `tool/preflight_v14_batch1.py`
- `web/firebase-config.js.example`
- `web/firebase-messaging-sw.js`

## فایل‌های تغییرکرده

- `.github/workflows/build-staging-apk.yml`
- `LATEST_VERSION.txt`
- `README.md`
- `SHA256SUMS.txt`
- `.gitignore`
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/kotlin/ir/patogh/app/MainActivity.kt`
- `backend/supabase/config.toml`
- `backend/supabase/functions/get-media-url/index.ts`
- `backend/supabase/functions/push-send/index.ts`
- `lib/app.dart`
- `lib/models/v9_models.dart`
- `lib/pages/admin/time_engine_admin_page.dart`
- `lib/pages/ecosystem_hub_page.dart`
- `lib/pages/event_memories_page.dart`
- `lib/pages/home_page.dart`
- `lib/pages/memorial_center_page.dart`
- `lib/pages/memories_library_page.dart`
- `lib/pages/my_circle_page.dart`
- `lib/pages/private_events_page.dart`
- `lib/pages/profile_page.dart`
- `lib/pages/root_shell.dart`
- `lib/pages/services_hub_page.dart`
- `lib/pages/time_occasion_hub_page.dart`
- `lib/services/media_service.dart`
- `lib/services/platform_services.dart`
- `lib/state/v11_state.dart`
- `lib/state/v9_state.dart`
- `tool/preflight_calendar_v14.py`

## فایل‌های حذف‌شده

- هیچ فایل مبنایی حذف نشده است.

## اصلاحات ممیزی تکمیلی در همین بسته

- تغییر نام RPC پاسخ دعوت خصوصی به `respond_private_event_invitation_v14` برای جلوگیری از تعارض با تابع قدیمی هم‌امضا اما با خروجی `jsonb`.
- اصلاح ترتیب `LIMIT` و `FOR UPDATE SKIP LOCKED` در صف Push.
- پاک‌سازی رکوردهای تکراری یادآورهای زمان‌بندی‌شده پیش از ایجاد Unique Index.
- محدودسازی رسانه‌های pending به نویسنده/ادمین در RPC و Signed URL.
- افزودن کنترل پخش/بازکردن رسانه و محدودکردن نوع فید ورزشی/فصلی به ICS یا ثبت دستی.

## یادداشت

تغییرات کد به دو موضوع اول محدود شده‌اند. مسیرهای سایر قابلیت‌های ناقص در محیط متصل پنهان/غیرفعال باقی مانده‌اند؛ پیاده‌سازی آن‌ها به بسته‌های بعدی موکول است. فایل‌های `__pycache__` و `.pyc` در بسته خروجی قرار نمی‌گیرند.
