# راهنمای استقرار Staging — پاتوق V14 Batch 2

> این بسته فقط برای Staging است. روی Production اجرا نکنید.

## ۱. پیش‌نیاز و نسخه مبنا

- سورس را از `PATOGH_V14_BATCH2_20261214.zip` استخراج کنید.
- مطمئن شوید مبنای پروژه همان Batch 1 است.
- از دیتابیس Staging و Storage backup بگیرید.
- migration chain را با فهرست موجود در `V14_BATCH2_SURPRISE_PAYMENTS_GOLRIZON_FA.md` تطبیق دهید.
- اگر Migrationهای Batch 1 اجرا نشده‌اند، ابتدا آن‌ها را به ترتیب اجرا کنید.

## ۲. اجرای Migration جدید

فقط روی Supabase Staging:

`backend/supabase/migrations/20261214170000_v14_surprise_payments_golrizon.sql`

پس از اجرا، وجود جدول‌های `payment_intents_v14`، `payment_ledger_v14` و `golrizon_settlements_v14` و RPCهای جدید را بررسی کنید. هیچ جدول یا رکورد Production را تغییر ندهید.

## ۳. Deploy Edge Functions

این توابع را deploy کنید:

- `payment-create`
- `payment-callback`
- `payment-status`
- `payment-verify`
- `expire-payment-intents`

تنظیمات `verify_jwt` در `backend/supabase/config.toml` آمده است. پس از deploy، با حساب staging هر تابع را طبق سطح دسترسی‌اش تست کنید.

## ۴. تنظیم Secrets در Edge

حداقل:

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY` یا `SUPABASE_PUBLISHABLE_KEY`
- `SUPABASE_SERVICE_ROLE_KEY`
- `PAYMENT_ENABLED=true`
- `PAYMENT_ENVIRONMENT=staging`
- `PAYMENT_PROVIDER_KIND=zarinpal` یا `generic`
- `PAYMENT_MERCHANT_ID`
- `PATOGH_PAYMENT_EXPIRY_SECRET` (تصادفی، حداقل ۳۲ کاراکتر)
- `PATOGH_PAYMENT_RETURN_URL` یا `PATOGH_WEB_APP_URL`
- `PATOGH_ALLOWED_APP_ORIGIN`

برای provider نوع generic، `PAYMENT_PROVIDER_CREATE_URL`، `PAYMENT_PROVIDER_VERIFY_URL` و `PAYMENT_PROVIDER_ALLOWED_HOSTS` نیز لازم است. جزئیات دقیق در `PAYMENT_PROVIDER_CONTRACT_BATCH2_FA.md` آمده است.

## ۵. زمان‌بند انقضا

هر ۵ دقیقه تابع `expire-payment-intents` را با POST فراخوانی کنید و هدر زیر را بفرستید:

`x-patogh-payment-expiry-secret: <PATOGH_PAYMENT_EXPIRY_SECRET>`

این تابع intentهای دارای مرجع را ابتدا با API درگاه verify می‌کند؛ پاسخ‌های مبهم را pending نگه می‌دارد. فقط intentهای بدون مرجع درگاه مستقیماً expire می‌شوند.

## ۶. Build و آزمون

- در محیط توسعه دارای Flutter/Dart اجرا کنید: `dart format`, `flutter analyze`, `flutter test` و Build Web/Android.
- آزمون سورپرایز را با حساب‌های جداگانه creator، cohost، collaborator، guest و target انجام دهید.
- پرداخت رویداد، صفحه دعوت خصوصی و گل‌ریزون را با provider آزمایشی تست کنید.
- callback موفق، ناموفق، تکراری، دیررس و انقضای intent را بررسی کنید.
- تسویه را با ادمین و رسید آزمایشی انجام دهید؛ انتقال واقعی وجه نزنید.
- RLS/RPC/Realtime را با پنج نقش مستقل بررسی کنید.

## ۷. دروازه Production

تا زمانی که همه تست‌های بالا با گزارش قابل بازتولید موفق نشده‌اند، `PAYMENT_PRODUCTION_APPROVED=true` و `PATOGH_PAYMENT_FLOW_VERIFIED=true` را فعال نکنید. هیچ Migration یا Secret این بسته به Production منتقل نشود.
