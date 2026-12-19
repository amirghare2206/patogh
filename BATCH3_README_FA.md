# پاتوق V14 — بسته سوم

این بسته مستقیماً از سورس تحویل‌شده Batch 2 ساخته شده و موارد ۵ و ۶ نقشه تکمیل را پوشش می‌دهد:

5. باشگاه‌ها و همایش‌ها
6. اسپانسری و سازمانی

## فایل‌های مهم

- `docs/V14_BATCH3_CLUBS_CONFERENCES_SPONSORSHIP_ENTERPRISE_FA.md`
- `docs/QA_RESULTS_BATCH3_FA.md`
- `docs/DEPLOYMENT_GUIDE_BATCH3_FA.md`
- `docs/PATCH_MANIFEST_BATCH3_FA.md`
- `backend/supabase/migrations/20261214180000_v14_clubs_conferences.sql`
- `backend/supabase/migrations/20261214190000_v14_sponsorship_enterprise.sql`

## کنترل

```bash
python3 tool/preflight_v14_batch3.py
```

## راه‌اندازی

ابتدا تمام Migrationهای پایه و Batch 1/2 را روی Staging اجرا کنید؛ سپس Migrationهای 1800 و 1900 را به ترتیب اعمال کنید. پس از تست Staging، برای build آزمایشی:

```bash
--dart-define=PATOGH_MODE=staging
--dart-define=PATOGH_V14_BATCH3_SERVICES_ENABLED=true
```

Feature gate به‌صورت پیش‌فرض خاموش است. Production را تغییر ندهید.

## محدودیت‌های صریح

- عضویت پولی باشگاه و بلیت پولی همایش تا اتصال جریان پرداخت غیرفعال‌اند.
- پرداخت پیش‌فاکتور سازمانی و مصرف اعتبار B2E در checkout هنوز متصل نیست.
- مبلغ اسپانسری در این بخش ثبت تعهد است، نه دریافت وجه یا تسویه بانکی.
- check-in با کد متنی ثبت‌نام انجام می‌شود؛ QR تصویری و اسکن دوربین در این بسته وجود ندارد.
- Flutter Build، اجرای PostgreSQL و آزمون پنج نقش در این محیط انجام نشده است.


## ادامه توسعه — Batch 4 (مراحل ۷ و ۸)

- `BATCH4_README_FA.md`
- `docs/QA_RESULTS_BATCH4_FA.md`
- `docs/DEPLOYMENT_GUIDE_BATCH4_FA.md`
- Migrationهای جدید: `20261214200000_v14_discovery_assistant.sql` و `20261214210000_v14_chess_backgammon_engines.sql`
- Edge Function: `patogh-assistant`
- کنترل ایستا: `python3 tool/preflight_v14_batch4.py`

هر دو feature gate کلاینت و سرور پیش‌فرض خاموش‌اند. این بسته فقط برای Staging است و Release عمومی نیست.
