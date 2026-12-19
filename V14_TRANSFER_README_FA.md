# راهنمای انتقال سورس کاری پاتوق V14

## وضعیت این بسته

این بسته، snapshot کاری بر پایه سورس V14 ارسالی کاربر (commit پایه `f508dff`) است. تغییرات تازه داخل فایل‌ها اعمال شده‌اند، اما **نسخه نهایی تأییدشده یا آماده انتشار نیست**. در محیط ساخت این بسته، Flutter/Dart CLI در دسترس نبود؛ بنابراین `flutter analyze`، `flutter test`، ساخت APK و تست واقعی چنددستگاهی اجرا نشده‌اند. اسکریپت کنترل ساختاری Python اجرا شده و موفق بوده است؛ این جایگزین کامپایل Dart نیست.

## تغییرات اصلی موجود در این snapshot

- خانه با شبکه ۱۲ دسته مرجع و هدر پروفایل/لوگو/اعلان.
- دکمه راهنمای سراسری در تمام مسیرهای برنامه؛ محتوای آن گسترش یافته تا ۱۲ دسته، onboarding، پیشنهاد افراد، نقش‌ها و تست ده‌نفره را توضیح دهد. راهنمای کاملاً اختصاصی/پویا برای تک‌تک صفحه‌ها هنوز محدودیت دارد.
- ۲۸ گزینه علاقه و پرسش‌نامه ۸ سؤالی؛ پاسخ‌ها در مدل پروفایل ذخیره می‌شوند.
- ذخیره/بازیابی فیلدهای V14 پروفایل از Supabase.
- RPC پیشنهاد هم‌پاتوقی با داده‌های محدود و رعایت `show_age` و بلاک دوطرفه.
- refresh مشترک Realtime برای داده‌های اصلی.
- زیرساخت سروری اتاق بازی (ساخت، فهرست، عضویت و ترک) به‌علاوه وضعیت نوبتی و صفحه قابل بازی برای دوز و مار و پله؛ موتور شطرنج و تخته‌نرد هنوز کامل نیست.
- برنامه تست بتای ۱۰ نفره و ماتریس پذیرش در پوشه `docs/`.
- اصلاح رشته چندخطی خراب در خطای `MatchingPage` که مانع کامپایل Dart می‌شد.
- تازه‌سازی پیشنهاد هم‌پاتوقی پس از تغییرات مشترک AppState؛ همچنان نیازمند تست Realtime واقعی است.

## قبل از ساخت APK

1. روی شاخه `v14-test` و در یک working tree پشتیبان‌گرفته‌شده کار کن.
2. ابتدا `python3 tool/preflight_v14_working.py` اجرا کن؛ سپس `flutter pub get`، `flutter analyze` و `flutter test` را اجرا کن.
3. اگر تحلیل یا تست خطا داد، تا رفع آن APK نساز.
4. Migrationهای جدید فقط پس از backup و بررسی schema روی **Staging** اجرا شوند:
   - `backend/supabase/migrations/20261020130000_v14_profile_personality.sql`
   - `backend/supabase/migrations/20261020140000_v14_shared_game_rooms.sql`
   - `backend/supabase/migrations/20261021100000_v14_turn_based_game_state.sql`
5. Migration تایم‌لاین `20261003160000_v14_timeline_social.sql` در داشبورد قبلی به‌عنوان آخرین migration دیده شده بود؛ پیش از هر اقدام دوباره تاریخچه migration را بررسی کن و آن را کورکورانه تکرار نکن.
6. **به Production با شناسه `dzbslxoquiwgabdtwjbv` دست نزن.** محیط تست ثبت‌شده `sxglkafhprigkeqdtanr` است.
7. پس از اعمال Migrationها، RPCهای پیشنهاد پروفایل و اتاق بازی، RLS، publication و عملیات کاربر عادی را آزمایش کن.
8. سپس از Workflow مخصوص `build-staging-apk.yml` روی `v14-test` APK بساز و commit اجراشده را کنترل کن.

## فایل‌های حساس

فایل‌های ریشه `keystore.base64` و `secret.txt` عمداً در این بسته نیستند. آن‌ها را از چت، ZIP، commit یا Artifact عمومی منتشر نکن. GitHub Actions باید کلید امضا را از GitHub Secrets دریافت کند.

## مواردی که هنوز مانع ادعای «V14 کامل» هستند

- تست واقعی compile/analyze/test و APK روی دستگاه.
- اجرای کنترل‌شده Migrationها روی Staging و آزمون امنیت RPC/RLS.
- موتور قوانین، صفحه بازی و همگام‌سازی نوبت برای شطرنج و تخته‌نرد؛ دوز و مار و پله پس از اعمال Migration باید روی Staging تست شوند.
- تکمیل تمام امکانات درخواستی پیام‌رسان، مدیریت گروه/کانال و اعلان‌ها.
- تست نهایی هر پنج نقش و سناریوهای ۱۰ کاربر هم‌زمان.
- راهنمای دقیق و اختصاصی هر صفحه؛ در این snapshot یک راهنمای سراسری در همه صفحه‌ها قابل دسترسی است، اما هنوز route-by-route content جداگانه ندارد.

**این ZIP را به‌عنوان سورس کاری یکپارچه در نظر بگیر، نه APK و نه تأییدیه آماده انتشار.**


## گزارش‌های همراه

- `docs/V14_BETA_10_TEST_PLAN_FA.md`: سناریوهای تست ۱۰ نفره، نقش‌ها و معیار Pass/Fail.
- `docs/V14_ACCEPTANCE_MATRIX_FA.md`: تفکیک پیاده‌سازی سورس از قابلیت تست‌شده و تأییدشده.
- `V14_INTEGRATED_PROGRESS_FA.md`: خلاصه وضعیت و محدودیت‌های تأیید.


## Batch 3 — Clubs, Conferences, Sponsorship and Enterprise

The Batch 3 candidate adds the Staging-only migrations:
- `20261214180000_v14_clubs_conferences.sql`
- `20261214190000_v14_sponsorship_enterprise.sql`

See `BATCH3_README_FA.md` and `docs/DEPLOYMENT_GUIDE_BATCH3_FA.md`. Keep `PATOGH_V14_BATCH3_SERVICES_ENABLED` false until both migrations and the five-role Staging matrix pass. Paid club/conference tickets, invoice payment, B2E checkout redemption, sponsor transfer and QR image scanning remain out of scope for this tranche.


## Batch 4 — Discovery, Assistant, Chess and Backgammon

The next candidate tranche adds:
- `20261214200000_v14_discovery_assistant.sql`
- `20261214210000_v14_chess_backgammon_engines.sql`
- authenticated Edge Function `patogh-assistant`

Read `BATCH4_README_FA.md` and `docs/DEPLOYMENT_GUIDE_BATCH4_FA.md`. Both client and server Batch 4 feature flags default to false. Enable only on Staging after reviewing the SQL and running the acceptance matrix. No production migration or deployment was performed. Flutter Build, PostgreSQL runtime and five-role Staging tests remain required.


## آخرین تحویل — مراحل ۹ و ۱۰ (۱۵ دسامبر ۲۰۲۶)

- Migration جدید Realtime/مجوزها: `20261215090000_v14_cross_role_realtime_and_permissions.sql`.
- ساختار نقش قبلی حفظ شده است: coordinator و leader در یک پرونده/مجوز حرفه‌ای؛ agency دسته organizer.
- وضعیت، QA و چک‌لیست: `docs/V14_PHASE9_10_DELIVERY_STATUS_FA.md`، `docs/QA_RESULTS_PHASE9_10_FA.md`، `docs/PHASE9_10_STAGING_CHECKLIST_FA.md`.
- این بسته هنوز کاندید Staging است؛ Build، Migration و تست واقعی پنج حساب Staging باید اجرا شوند.


## Patch ممیزی شرکت‌کننده و برگزارکننده — ۱۵ دسامبر ۲۰۲۶

پس از Batch 4 و مراحل ۹/۱۰، دو ممیزی نقش‌محور به سورس اضافه شده‌اند:

- شرکت‌کننده: `20261215110000_v14_participant_access_and_engagement.sql` و `docs/PARTICIPANT_ROLE_AUDIT_V14_FA.md`.
- برگزارکننده: `20261215130000_v14_organizer_workflow_hardening.sql` و `docs/V14_ORGANIZER_AUDIT_REPAIR_FA.md`.
- ترتیب Migration: Patch شرکت‌کننده، سپس Patch برگزارکننده.
- کنترل‌های اختصاصی: `preflight_v14_participant.py` (39/39) و `preflight_v14_organizer.py` (45/45).
- ساخت رویداد/همایش برگزارکننده اتمیک است؛ موجودیت provider پس از تأیید نقش همگام می‌شود؛ تخصیص coordinator/leader، اصلاح و ارسال مجدد رویداد ردشده و کنترل check-in تکمیل شده‌اند.
- انتشار عمومی اکنون به گیت Staging جدید `PATOGH_ORGANIZER_STAGING_VERIFIED=true` نیز وابسته است.

هیچ‌یک از این Patchها روی Production اجرا نشده‌اند. Flutter Build، Migrationها و آزمون‌های واقعی PostgreSQL/Supabase و چندحسابی باید در Staging انجام شوند.


## ممیزی تعامل چهار نقش — Cross-Role Integration R6 (۱۵ دسامبر ۲۰۲۶)

پس از ممیزی جداگانه شرکت‌کننده، برگزارکننده، میزبان و هماهنگ‌کننده/لیدر، ممیزی اتصال بین چهار نقش انجام شد.

Migration تکمیلی:
- `backend/supabase/migrations/20261215200000_v14_cross_role_integration_hardening.sql`

اصلاحات:
- مجوز ستونی امن برای `venue_id` و `venue_space_id` در فید عمومی؛
- تطبیق مجوز انتشار رویداد میزبان با دکمه پنل؛
- دسترسی نشانی دقیق برای مدیر اجرایی/هماهنگ‌کننده تخصیص‌یافته، نه مسئول کنترل ورود؛
- همسان‌سازی فیلترهای عمومی کارت مکان و منوی میزبان با فید عمومی رویداد.

گزارش و آزمون:
- `docs/V14_CROSS_ROLE_INTEGRATION_AUDIT_FA.md`
- `docs/V14_CROSS_ROLE_STAGING_TEST_PLAN_FA.md`
- `tool/preflight_v14_cross_role.py`

نتایج ایستای سورس: شرکت‌کننده 40/40، برگزارکننده 45/45، میزبان 51/51، هماهنگ‌کننده 19/19، تعامل چهار نقش 21/21، فازهای 9/10 برابر 137/137، آمادگی بازار 30/30 و معماری میزبان چندمکانی 52/52.

**خلأ باقی‌مانده:** برگزارکننده هنوز گردش‌کار درخواست و رزرو مکان متعلق به میزبان مستقل را ندارد. اتصال دو حساب مستقل برگزارکننده و میزبان به یک رویداد، نیازمند درخواست، تأیید میزبان، کنترل تداخل زمان و اعلان دوطرفه است. این مسیر نباید با قبول مستقیم `venue_id` از کلاینت دور زده شود.

گیت انتشار عمومی جدید `PATOGH_CROSS_ROLE_STAGING_VERIFIED=true` است و فقط پس از پذیرش واقعی چندحسابی Staging باید تنظیم شود.

این R6 کاندید Staging است. Build Flutter، اجرای PostgreSQL، RLS/RPC واقعی، تست چهار حساب و Realtime چنددستگاهی در این محیط انجام نشده‌اند. Migration فقط پس از Backup و پس از Migrationهای تا R5 روی Staging اجرا شود؛ Production دست‌نخورده بماند.
