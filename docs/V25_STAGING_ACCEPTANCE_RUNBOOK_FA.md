# راهنمای اجرای Staging و پذیرش V25

## ترتیب اجرا

1. از دیتابیس Staging و Storage نسخه پشتیبان بگیرید.
2. مطمئن شوید Migrationهای پایه و V23 قبلاً روی همین Staging اجرا شده‌اند.
3. Migration زیر را اجرا کنید:
   `backend/supabase/migrations/20261217210000_v24_five_role_integration_hardening.sql`
4. پس از موفقیت کامل V24، Migration زیر را اجرا کنید:
   `backend/supabase/migrations/20261217230000_v25_market_readiness_attendance_reputation.sql`
5. پس از موفقیت کامل V25، Migration زیر را اجرا کنید:
   `backend/supabase/migrations/20261217233000_v26_pre_staging_cross_role_realtime.sql`
6. هیچ‌کدام از این Migrationها را روی Production اجرا نکنید.

## کنترل ایستای سورس

```bash
python tool/preflight_all.py
python tool/audit_v14_security.py
```

تمام اسکریپت‌های Preflight باید موفق باشند. خروجی Security Audit شامل جدول‌های RPC-only با RLS بدون Policy صریح است؛ دسترسی مستقیم این جدول‌ها باید در Staging رد شود.

## Build و تحلیل Flutter

```bash
flutter pub get
flutter analyze
flutter test
flutter build web --release --dart-define=PATOGH_MODE=staging
```

برای Android Staging از Workflow `build-staging-apk.yml` و برای Web از `build-staging-web.yml` استفاده کنید تا Supabase/Firebase و پرچم‌های Staging از Secrets وارد شوند. Build محلی بدون کلیدهای Staging جایگزین آزمون واقعی نیست.

## پذیرش دیتابیس

فایل `docs/V25_STAGING_SQL_CHECKS.sql` را پس از Migrationهای V24 و V25 و فایل `docs/V26_STAGING_SQL_CHECKS.sql` را پس از V26 اجرا کنید. باید همه توابع، Triggerها و کلید Realtime وجود داشته باشند. سپس برنامه `docs/V25_FIVE_ROLE_TEST_PLAN_FA.md` را با پنج حساب مستقل و حداقل دو مرورگر/دستگاه اجرا کنید.

## Gate انتشار

فقط پس از اجرای موفق R01 تا R24، تست‌های هم‌زمانی، بررسی RLS/GRANT، Push/SMS/Payment و Buildهای واقعی، در GitHub Secret زیر را دقیقاً `true` کنید:

`PATOGH_V25_MARKET_READINESS_STAGING_VERIFIED=true`
`PATOGH_V26_PRE_STAGING_REPAIRS_VERIFIED=true`

این Secret فقط پذیرش V25 و V26 را ثبت می‌کنند؛ جایگزین کلیدهای واقعی Supabase، Firebase، درگاه پرداخت، SMS، امضای Android/iOS یا تأیید حقوقی نیست.

## توقف فوری

در صورت مشاهده هر یک از موارد زیر، Gate را باز نکنید:

- امکان ورود/ویرایش با نقش نامرتبط یا بدون واگذاری
- بازخورد/اعتبار بدون حضور همان حساب
- تفاوت وضعیت رزرو، حضور، ظرفیت یا آرشیو بین دو نقش
- دعوت اسپانسری پس از توقف یا احراز نامعتبر
- تصمیم سازمانی بدون عضویت مجاز یا دور زدن Hold
- عدم ثبت اعلان/Realtime در عملیات بین‌نقشی
- خطای Migration، Flutter Analyze/Test یا Build
