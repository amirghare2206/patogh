# راهنمای استقرار پاتوق V14 — Batch 4 روی Staging

## پیش‌نیاز

1. از دیتابیس Staging نسخه پشتیبان بگیرید.
2. تمام Migrationهای پایه و Batch 1، 2 و 3 را با ترتیب مستندشده قبلی اجرا کرده باشید.
3. پروژه Staging جدا از Production باشد.
4. ابتدا Migrationها را بازبینی کنید؛ این بسته در محیط ساخت به PostgreSQL متصل نبوده است.
5. فایل `android/app/google-services.json` در سورس پایه به پروژه `patogh-production` اشاره می‌کند؛ پیش از Staging Build آن را با فایل پروژه Firebase Staging جایگزین کنید و مقادیر `FIREBASE_*` را نیز با همان پروژه هماهنگ کنید.

## ترتیب Migrationهای Batch 4، مرحله ۹ و Patch شرکت‌کننده

1. `backend/supabase/migrations/20261214200000_v14_discovery_assistant.sql`
2. `backend/supabase/migrations/20261214210000_v14_chess_backgammon_engines.sql`
3. پس از Batch 4، Migration یکپارچه‌سازی و Realtime را اجرا کنید: `backend/supabase/migrations/20261215090000_v14_cross_role_realtime_and_permissions.sql`
4. سپس Patch امنیت/عملکرد نقش پایه شرکت‌کننده را اجرا کنید: `backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql`.
5. در پایان Patch ممیزی برگزارکننده را اجرا کنید: `backend/supabase/migrations/20261215130000_v14_organizer_workflow_hardening.sql`.

Migration مرحله ۹ جدول سیگنال `module_sync_pulses_v14` را می‌سازد. جدول‌های RPC-only مستقیماً subscribe نمی‌شوند؛ کلاینت از pulse غیرحساس استفاده می‌کند و سپس داده مجاز را از RPC می‌خواند.
Migration شرکت‌کننده نوشتن مستقیم روی `reservations` را می‌بندد، نشانی دقیق رویداد را از فید و Realtime عمومی حذف می‌کند، و RPCهای آرشیو، اتاق‌های چت، گفت‌وگو و امتیازدهی تأییدشده را اضافه می‌کند. این Migration فقط روی Staging اجرا شود؛ قبل از آن Backup بگیرید و GRANT/RLS را بازبینی کنید.

Migration اول جدول Feature Flag را با مقدار `batch4=false` می‌سازد. تا زمانی که این مقدار خاموش است، RPCهای کشف/دستیار و موتورهای شطرنج/تخته‌نرد از سمت سرور خطای `BATCH4_DISABLED` می‌دهند.

## فعال‌سازی فقط در Staging

پس از اجرای هر چهار Migration و بازبینی RLS/RPC، در SQL Editor همان پروژه Staging اجرا کنید:

```sql
update public.patogh_feature_flags_v14
set enabled = true, updated_at = now()
where feature_key = 'batch4';
```

برای خاموش‌کردن فوری:

```sql
update public.patogh_feature_flags_v14
set enabled = false, updated_at = now()
where feature_key = 'batch4';
```

این Feature Flag سمت سرور است؛ فلگ Flutter به‌تنهایی قابلیت را فعال نمی‌کند.

## Workflowهای Staging

- Workflow `build-staging-apk.yml` فقط Debug APK می‌سازد و از keystore انتشار Production استفاده نمی‌کند.
- Secretهای لازم APK: `STAGING_SUPABASE_URL`، `STAGING_SUPABASE_ANON_KEY`، تمام Secretهای `PATOGH_STAGING_FIREBASE_*` و `PATOGH_STAGING_GOOGLE_SERVICES_JSON_BASE64`.
- `PATOGH_STAGING_GOOGLE_SERVICES_JSON_BASE64` باید Base64 فایل `google-services.json` پروژه Firebase Staging باشد؛ Workflow، project ID، App ID، API key، sender ID و storage bucket را با Secretها تطبیق می‌دهد و پروژه `patogh-production` را رد می‌کند.
- Workflow وب از `PATOGH_STAGING_SUPABASE_URL` و `PATOGH_STAGING_SUPABASE_ANON_KEY` و Secretهای Firebase/VAPID استفاده می‌کند.
- ورودی‌های `enable_batch3_services` و `enable_batch4_services` در هر دو Workflow به‌صورت دستی کنترل می‌شوند و پیش‌فرضشان `false` است. فقط پس از Migration و بازبینی Staging آن‌ها را فعال کنید.
- هر دو Workflow کنترل‌های ایستا از جمله `preflight_v14_participant.py` و `preflight_v14_organizer.py` را اجرا می‌کنند؛ Web همچنین `flutter analyze` و `flutter test` را اجرا می‌کند.

## Edge Function دستیار

```bash
supabase functions deploy patogh-assistant --project-ref <STAGING_PROJECT_REF>
```

برای پاسخ مولد، Secretها را جداگانه تنظیم کنید:

```bash
supabase secrets set OPENAI_API_KEY=<YOUR_KEY> OPENAI_MODEL=gpt-4.1-mini --project-ref <STAGING_PROJECT_REF>
```

اگر Secret مدل تنظیم نشود، جست‌وجو و رتبه‌بندی سروری همچنان کار می‌کند و دستیار پاسخ تطبیقی بدون مدل می‌دهد. کاربر برای هر درخواست مولد باید رضایت صریح بدهد؛ سقف ۲۰ درخواست مدل در روز برای هر حساب اعمال می‌شود.

## Build آزمایشی Flutter

پس از اعمال Migrationها و فعال‌کردن Feature Flag روی Staging:

```bash
flutter pub get
dart format lib
flutter analyze
flutter test
flutter build apk --debug \
  --dart-define=PATOGH_MODE=staging \
  --dart-define=PATOGH_V14_BATCH3_SERVICES_ENABLED=true \
  --dart-define=PATOGH_V14_BATCH4_SERVICES_ENABLED=true
```

برای Web:

```bash
flutter build web --release \
  --dart-define=PATOGH_MODE=staging \
  --dart-define=PATOGH_V14_BATCH3_SERVICES_ENABLED=true \
  --dart-define=PATOGH_V14_BATCH4_SERVICES_ENABLED=true
```

## ماتریس آزمون مرحله ۷

- participant: پیشنهاد رویداد عمومی، شهر و علایق، سقف بودجه، ظرفیت، hide، عدم نمایش رویداد خصوصی/مسدودشده.
- venue: پروفایل فعال خودش نباید در پیشنهاد مکان برای خودش ظاهر شود؛ پروفایل فعال میزبان دیگر باید فقط با داده عمومی نمایش داده شود.
- organizer/coordinator/admin: آزمون مشاهده گزینه‌های عمومی و عدم افشای داده خصوصی/تماس/آدرس دقیق. هماهنگ‌کننده و لیدر یک پرونده حرفه‌ای مشترک‌اند؛ آژانس دسته‌ای از برگزارکننده است.
- پروفایل ناقص: باید پیام تکمیل پروفایل بگیرد.
- AI بدون رضایت: هیچ درخواست OpenAI نباید ارسال شود.
- AI با رضایت: فقط متن درخواست و خلاصه عمومی گزینه‌ها ارسال شود؛ سقف روزانه ۲۰ درخواست رعایت شود.
- بدون OpenAI Secret یا هنگام خطای مدل: پاسخ تطبیقی سروری باید کار کند.
- مدل نباید شناسه گزینه‌ای خارج از نتایج سرور برگرداند.

## ماتریس آزمون مرحله ۸ — دو حساب مستقل

### شطرنج

- چیدمان و نوبت آغازین؛ رد حرکت غیرقانونی و حرکت خارج از نوبت.
- مسیر مهره‌های خطی، جلوگیری از گرفتن شاه و جلوگیری از قرارگرفتن شاه در کیش.
- قلعه کوتاه/بلند، رد قلعه از کیش یا از خانه تحت حمله.
- آن‌پاسان، ارتقای سرباز به هر چهار مهره مجاز.
- کیش، مات، پات، تکرار وضعیت و قوانین تساوی.
- پیشنهاد مساوی، رد/پذیرش و تسلیم.
- ارسال هم‌زمان دو حرکت؛ فقط یک حرکت باید commit شود.

### تخته‌نرد

- چیدمان ۱۵ مهره هر طرف، تولید تاس و دوبل چهارحرکتی.
- ورود از بار، الزام بار قبل از هر حرکت دیگر و رد خانه بسته.
- زدن تک‌مهره و انتقال مهره حریف به بار.
- بیرون‌بردن فقط پس از ورود همه مهره‌ها به خانه داخلی؛ بیرون‌بردن دقیق و با تاس بزرگ‌تر.
- الزام بیشترین تعداد تاس و قاعده تاس بزرگ‌تر.
- پایان با بیرون‌بردن ۱۵ مهره و جلوگیری از حرکت خارج از نوبت.
- ارسال هم‌زمان دو حرکت؛ فقط یک حرکت باید commit شود.

### بازی‌های قبلی

پس از جایگزینی RPCها، یک smoke test برای Tic-Tac-Toe و Snakes & Ladders اجرا کنید تا تغییر موتور جدید آن‌ها را مختل نکرده باشد.

## محدودیت‌های فعلی

- تخته‌نرد: مکعب دوبرابرکننده، امتیاز مسابقه، Crawford و امتیاز گامون/بک‌گامون در این بسته نیست.
- شطرنج: ساعت، رتبه‌بندی، تحلیل موتور و حریف هوش مصنوعی در این بسته نیست.
- مرحله ۷: پیشنهاد مکان شهرمحور است، نه فاصله GPS؛ دستیار رزرو/پرداخت/ارسال پیام اجرا نمی‌کند.
- بدون OpenAI Secret، پاسخ مولد ارائه نمی‌شود؛ موتور پیشنهاد قطعی فعال می‌ماند.

## مرحله ۹/۱۰ و پذیرش نهایی

- ماتریس پنج نقش، Realtime، آزمون‌های منفی و گیت‌های انتشار در `docs/PHASE9_10_STAGING_CHECKLIST_FA.md` است.
- گزارش کنترل‌های ایستای سورس در `docs/QA_RESULTS_PHASE9_10_FA.md` و وضعیت تحویل در `docs/V14_PHASE9_10_DELIVERY_STATUS_FA.md` ثبت شده است.
- انتشار عمومی تا تأیید واقعی Staging و تنظیم دقیقاً `true` برای `PATOGH_PHASE9_10_STAGING_VERIFIED`، `PATOGH_BATCH4_STAGING_VERIFIED` و `PATOGH_ORGANIZER_STAGING_VERIFIED` مسدود می‌ماند.

## انتشار

این بسته Release عمومی نیست. پس از قبولی کامل Staging و پنج نقش، تصمیم انتشار جداگانه گرفته شود. هیچ Migration یا Secretی در Production اجرا نشود.
