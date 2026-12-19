# Patogh V14 — Batch 1

این بسته روی سورس آخر `PATOGH_V14_COMPLETION_TRANCHE1_20261213` ساخته شده و فقط دو مورد اول برنامه تکمیل را پوشش می‌دهد.

## از کجا شروع کنم؟

- راهنمای اجرا و Secrets: `docs/V14_BATCH1_CALENDAR_PUSH_MEMORIES_PRIVATE_INVITES_FA.md`
- گزارش کنترل کیفیت: `docs/QA_RESULTS_BATCH1_FA.md`
- یادداشت انتشار: `docs/RELEASE_NOTES_BATCH1_FA.md`
- مانیفست فایل‌به‌فایل: `docs/PATCH_MANIFEST_BATCH1_FA.md`
- Preflight اختصاصی: `python3 tool/preflight_v14_batch1.py`

## ترتیب کار بعد از دریافت

1. ابتدا Migrationها و Edge Functionها را فقط روی Supabase Staging اجرا کن.
2. Secrets Firebase و Supabase را مطابق راهنما تنظیم کن.
3. Cronهای یادآور، Push و Calendar Feed را فعال کن.
4. سپس Flutter Analyze/Test و Buildهای واقعی را اجرا و پنج نقش را در Staging آزمایش کن.

این بسته به معنی انتشار Production نیست؛ Production عمداً تغییر داده نشده است.

## نتیجه کنترل بسته

- ۳۵۴ فایل در بسته؛ ۱۴ فایل جدید و ۲۹ فایل موجود اصلاح‌شده نسبت به سورس مبنا.

- ۱۰۰/۱۰۰ کنترل ایستای اختصاصی بسته اول موفق.
- ۷۳/۷۳ کنترل فازهای ۵ تا ۱۰ موفق.
- ۳۳/۳۳ کنترل تقویم و یادآورها موفق.
- ۲۸/۲۸ کنترل مموریال و ۲۸/۲۸ کنترل آمادگی بازار موفق.
- TypeScript توابع Edge جدید و تابع Signed URL اصلاح‌شده با `tsc` بررسی شد.

این نتایج جایگزین Flutter Analyze/Test، اجرای Migration روی Staging، دریافت واقعی Push یا تست پنج نقش نیستند.
