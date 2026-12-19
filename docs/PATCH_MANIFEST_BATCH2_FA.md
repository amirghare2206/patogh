# مانیفست تغییرات Batch 2

## مبنای نسخه

`PATOGH_V14_BATCH1_20261214.zip` — بسته دوم روی همین نسخه ساخته شده است و تغییرات Batch 1 را حفظ می‌کند.

## فایل‌های تغییرکرده/افزوده‌شده

### Backend و Migration
- `backend/supabase/migrations/20261214170000_v14_surprise_payments_golrizon.sql`
- `backend/supabase/config.toml`
- `backend/supabase/functions/payment-create/index.ts`
- `backend/supabase/functions/payment-callback/index.ts` (جدید)
- `backend/supabase/functions/payment-status/index.ts` (جدید)
- `backend/supabase/functions/payment-verify/index.ts`
- `backend/supabase/functions/expire-payment-intents/index.ts` (جدید)

### Flutter
- `lib/app.dart`
- `lib/config/app_config.dart`
- `lib/models/v9_models.dart`
- `lib/models/v10_models.dart`
- `lib/pages/admin/admin_golrizon_page.dart`
- `lib/pages/booking_builder_page.dart`
- `lib/pages/golrizon_page.dart`
- `lib/pages/payment_page.dart`
- `lib/pages/payment_return_page.dart` (جدید)
- `lib/pages/private_events_page.dart`
- `lib/pages/surprise_page.dart`
- `lib/services/platform_services.dart`
- `lib/state/v9_state.dart`
- `lib/state/v10_state.dart`

### ابزارها و مستندات
- `tool/preflight_v14_batch2.py` (جدید)
- `tool/supabase_edge_globals.d.ts` (جدید؛ فقط برای TypeScript static check)
- `BATCH2_README_FA.md` (جدید)
- `README.md`
- `LATEST_VERSION.txt`
- `SHA256SUMS.txt`
- `docs/V14_BATCH2_SURPRISE_PAYMENTS_GOLRIZON_FA.md` (جدید)
- `docs/PAYMENT_PROVIDER_CONTRACT_BATCH2_FA.md` (جدید)
- `docs/QA_RESULTS_BATCH2_FA.md` (جدید)
- `docs/PATCH_MANIFEST_BATCH2_FA.md` (جدید)
- `docs/RELEASE_NOTES_BATCH2_FA.md` (جدید)
- `docs/DEPLOYMENT_GUIDE_BATCH2_FA.md` (جدید)

## اصول پیاده‌سازی

- سورس پایه Batch 1 حفظ شده و تغییرات Batch 2 به آن افزوده شده‌اند.
- هیچ Secret واقعی، Merchant ID یا Service Role Key در سورس/ZIP قرار ندارد.
- پرداخت‌های `paid` فقط پس از Verify سمت سرور ثبت می‌شوند.
- پرداخت رزرو رویداد و انتشار مراسم از دیتابیس قیمت‌گذاری می‌شود.
- تسویه بانکی خودکار ادعا نشده؛ ثبت رسید پس از انتقال واقعی، مسیر ادمین دارد.
- Production دست‌نخورده باقی مانده است.
