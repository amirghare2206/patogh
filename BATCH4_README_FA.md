# پاتوق V14 — بسته چهارم (مراحل ۷ و ۸)

این بسته مستقیماً از `PATOGH_V14_BATCH3_20261214.zip` ساخته شده است.

## مرحله ۷
- موتور کشف رویدادهای عمومی و میزبان‌های تأییدشده با رتبه‌بندی شهر، علایق، برچسب‌ها، متن درخواست، بودجه و ظرفیت.
- پیشنهاد هم‌پاتوقی با RPC پروفایل‌های پیشنهادی موجود.
- ثبت ترجیح «کمتر نشان بده».
- دستیار پاتوق از Edge Function احراز هویت‌شده؛ مدل مولد فقط با رضایت صریح و حداکثر ۲۰ درخواست روزانه؛ fallback قطعی بدون مدل.

## مرحله ۸
- موتور سروری شطرنج با حرکت‌های قانونی، قلعه، آن‌پاسان، ارتقا، کیش/مات/پات و قوانین تساوی.
- موتور سروری تخته‌نرد با تاس/دوبل، بار، زدن، خانه بسته، بیرون‌بردن و الزام بیشترین تعداد تاس.
- رابط صفحه شطرنج و تخته‌نرد؛ وضعیت و حرکت‌ها در سرور اعتبارسنجی می‌شوند.

## فایل‌های مهم

- `docs/V14_BATCH4_STAGE7_DISCOVERY_ASSISTANT_FA.md`
- `docs/V14_BATCH4_STAGE8_CHESS_BACKGAMMON_FA.md`
- `docs/QA_RESULTS_BATCH4_FA.md`
- `docs/DEPLOYMENT_GUIDE_BATCH4_FA.md`
- `docs/PATCH_MANIFEST_BATCH4_FA.md`
- Migrationها: `20261214200000_v14_discovery_assistant.sql` و `20261214210000_v14_chess_backgammon_engines.sql`
- Edge Function: `backend/supabase/functions/patogh-assistant/index.ts`
- کنترل ایستا: `python3 tool/preflight_v14_batch4.py`

## راه‌اندازی Staging

پس از اجرای Migrationهای Batch 3 و سپس Batch 4، feature flag سروری را فقط در Staging روشن کنید:

```sql
update public.patogh_feature_flags_v14 set enabled=true,updated_at=now() where feature_key='batch4';
```

برای Flutter هر دو فلگ زیر لازم‌اند:

```bash
--dart-define=PATOGH_V14_BATCH3_SERVICES_ENABLED=true
--dart-define=PATOGH_V14_BATCH4_SERVICES_ENABLED=true
```

برای پاسخ مولد، Edge Function را deploy و `OPENAI_API_KEY` و `OPENAI_MODEL` را به‌عنوان Supabase Secrets تنظیم کنید. بدون Secret، موتور پیشنهاد قطعی همچنان کار می‌کند.

## محدودیت‌ها

- Migrationها روی Staging/Production اجرا نشده‌اند و Flutter Build اجرا نشده است.
- تخته‌نرد فاقد doubling cube و match scoring است.
- شطرنج فاقد ساعت و رتبه‌بندی است.
- جست‌وجوی مکان شهرمحور است، نه GPS/شعاعی.
- این ZIP Release عمومی نیست؛ Production را تغییر ندهید.

## هشدار Firebase

`android/app/google-services.json` موجود در سورس پایه به پروژه `patogh-production` اشاره دارد؛ پیش از هر Staging Build با فایل Firebase Staging جایگزینش کن. هیچ Service Account یا کلید خصوصی امضا در بسته نیست.


## ادامه تحویل — مراحل ۹ و ۱۰

پس از Batch 4، Migration `20261215090000_v14_cross_role_realtime_and_permissions.sql` را فقط روی Staging اجرا کنید. این مرحله Realtime جداول RPC-only را با pulse غیرحساس همگام می‌کند و ناوبری/Stateهای مشترک پنج نقش را تکمیل می‌کند. ساختار نقش‌ها تغییر نمی‌کند: coordinator/leader یک پرونده حرفه‌ای‌اند و agency دسته‌ای از organizer است.

راهنمای اجرای نهایی: `docs/V14_PHASE9_10_DELIVERY_STATUS_FA.md` و `docs/DEPLOYMENT_GUIDE_BATCH4_FA.md`. تا تکمیل چک‌لیست Staging، انتشار Production انجام نشود.


## Patch تکمیلی نقش پایه شرکت‌کننده — ۱۵ دسامبر ۲۰۲۶

پس از Migration مرحله ۹، Migration زیر را فقط روی Staging اجرا کنید:

- `backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql`
- `docs/PARTICIPANT_ROLE_AUDIT_V14_FA.md` — یافته‌ها و اصلاحات نقش شرکت‌کننده.
- `docs/PHASE9_10_STAGING_CHECKLIST_FA.md` — آزمون‌های تکمیلی شرکت‌کننده، رزرو/پرداخت، حریم خصوصی نشانی، چت و آرشیو.
- `python3 tool/preflight_v14_participant.py` — 31 کنترل ایستای اختصاصی.

این Patch ساختار نقش‌ها و Feature Flagهای قبلی را تغییر نمی‌دهد. هنوز Build و آزمون واقعی PostgreSQL/Supabase Staging لازم است؛ Production را تغییر ندهید.


## Patch ممیزی نقش برگزارکننده — ۱۵ دسامبر ۲۰۲۶

پس از Patch نقش شرکت‌کننده، اصلاحات زیر برای نقش برگزارکننده اضافه شده‌اند:

- Migration جدید: `20261215130000_v14_organizer_workflow_hardening.sql`.
- همگام‌سازی خودکار نقش فعال organizer با موجودیت provider در جدول `organizers` و backfill حساب‌های فعال قبلی.
- ساخت اتمیک رویداد/سیاست مخاطب/جزئیات همایش و ارسال برای بررسی.
- مسیر اصلاح و ارسال مجدد همان رویداد ردشده.
- RPC و رابط مالک‌محور برای جست‌وجو، تخصیص و حذف هماهنگ‌کننده/لیدر و مسئول کنترل ورود.
- کنترل UI ثبت حضور برای رزروهای تأییدشده و پرداخت تسویه‌شده.
- دسترسی‌های سریع باشگاه، همایش، B2B/B2E و اسپانسری در داشبورد برگزارکننده در Staging.
- کنترل اختصاصی: `python3 tool/preflight_v14_organizer.py` — 45/45 کنترل ایستا.

ترتیب Staging: ابتدا `20261215110000_v14_participant_access_and_engagement.sql` و سپس Migration برگزارکننده اجرا شود. Flutter Build و PostgreSQL/Supabase Runtime هنوز باید در Staging آزموده شوند؛ Production را تغییر ندهید.
