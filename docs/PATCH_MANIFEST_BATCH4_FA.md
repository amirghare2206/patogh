# مانیفست تغییرات V14 Batch 4

## مبنا

`PATOGH_V14_BATCH3_20261214.zip`

SHA-256 مبنا:
`cd4d9c4f7776754cc8d5df2a184e3ab5c33f228e2782357b127f99385a662910`

## Migrationهای جدید

- `backend/supabase/migrations/20261214200000_v14_discovery_assistant.sql`
- `backend/supabase/migrations/20261214210000_v14_chess_backgammon_engines.sql`

## Edge Function جدید

- `backend/supabase/functions/patogh-assistant/index.ts`
- `backend/supabase/config.toml` — `verify_jwt=true`

## فایل‌های Dart تغییرکرده

- `lib/config/app_config.dart`
- `lib/services/platform_services.dart`
- `lib/pages/ai_concierge_page.dart`
- `lib/pages/social_discovery_page.dart`
- `lib/pages/services_hub_page.dart`
- `lib/pages/ecosystem_hub_page.dart`
- `lib/pages/game_page.dart`
- `lib/pages/game_detail_page.dart`
- `lib/pages/game_room_play_page.dart`

## ابزارهای کنترل

- `tool/preflight_v14_batch4.py`
- به‌روزرسانی `tool/preflight_market_readiness_v14.py`
- `tool/supabase_edge_globals.d.ts` — تعریف TypeScript برای بررسی استاتیک Edge Function

## مستندات جدید

- `docs/V14_BATCH4_STAGE7_DISCOVERY_ASSISTANT_FA.md`
- `docs/V14_BATCH4_STAGE8_CHESS_BACKGAMMON_FA.md`
- `docs/QA_RESULTS_BATCH4_FA.md`
- `docs/DEPLOYMENT_GUIDE_BATCH4_FA.md`
- `docs/PATCH_MANIFEST_BATCH4_FA.md`
- `BATCH4_README_FA.md`

## Feature Gate

- `PATOGH_V14_BATCH4_SERVICES_ENABLED` در Flutter، پیش‌فرض `false`.
- `public.patogh_feature_flags_v14` در PostgreSQL، کلید `batch4` با پیش‌فرض `false`.
- فعال‌سازی فقط روی Staging و پس از اجرای Migrationها.

## مرز قابلیت‌ها

- دستیار مولد به رضایت کاربر و `OPENAI_API_KEY` نیاز دارد؛ fallback قطعی بدون مدل وجود دارد.
- سقف ۲۰ درخواست مدل در روز برای هر حساب.
- پیشنهاد مکان شهرمحور است؛ جست‌وجوی GPS/شعاعی نیست.
- تخته‌نرد بدون doubling cube و match scoring.
- شطرنج بدون clock/rating/engine analysis.
- Flutter Build، PostgreSQL runtime و پنج نقش Staging در محیط ساخت اجرا نشده‌اند.

## پاک‌سازی امنیتی بسته

- Workflow آزمایشی `.github/workflows/test-keystore.yml` که طول GitHub Secret امضای اندروید را در Summary می‌نوشت، از خروجی حذف شد.
- هیچ فایل Keystore، PEM خصوصی یا Service Account JSON در ZIP نیست.
- `android/app/google-services.json` کلاینت Firebase موجود در سورس پایه است و به `patogh-production` اشاره می‌کند؛ پیش از build استیجینگ باید جایگزین شود.
