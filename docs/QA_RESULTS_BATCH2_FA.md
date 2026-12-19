# گزارش کنترل کیفیت پاتوق V14 — Batch 2

## کنترل‌های ایستای اجراشده

- `python3 tool/preflight_v14_batch2.py` — **۷۴ از ۷۴ موفق**.
- `python3 tool/preflight_v12.py` — موفق.
- TypeScript check برای پنج Edge Function پرداخت با `tsc --noEmit` — موفق.
- ممیزی امنیتی ایستا: ۱۷۹ تعریف `SECURITY DEFINER` با `search_path`، تطبیق ۹۶ RPC، صفر یافته مسدودکننده.
- ممیزی RLS: ۱۴۱ جدول دارای RLS؛ ۲۶ جدول بدون Policy صریح ثبت شده‌اند که رفتار پیش‌فرض آن‌ها deny-by-default است و باید در Staging از نظر قصد طراحی بررسی شوند.
- کنترل‌های قبلی حفظ‌شده: Batch 1 (۱۰۰/۱۰۰)، تقویم (۳۳/۳۳)، مموریال (۲۸/۲۸)، آمادگی بازار (۲۸/۲۸) و preflight پایه موفق.
- کنترل تعادل dollar quote در Migration — ۵۴ delimiter، متوازن.
- کنترل وجود RPCها، Edge Functionها، تنظیمات `verify_jwt` و اتصال Dart — موفق.

## مواردی که در این محیط اجرا نشدند

- `flutter analyze`، `dart format`، `flutter test` و Build واقعی Android/Web؛ Flutter/Dart SDK در محیط ساخت در دسترس نیست.
- اجرای Migration روی PostgreSQL/Supabase Staging؛ دسترسی به دیتابیس و `psql` در این محیط موجود نیست.
- تست واقعی provider (Zarinpal یا provider عمومی)؛ Merchant ID و secrets واقعی ارائه نشده‌اند.
- تست callback واقعی و تست انقضای scheduler؛ از جمله Verify موفق دیررس و پاسخ موقت provider.
- تست چندحسابی پنج نقش، RLS و Realtime در Staging.
- تست انتقال وجه واقعی؛ این بسته فقط workflow ثبت و تأیید دستی رسید تسویه را فراهم می‌کند.

## نتیجه

این خروجی **کاندید پیاده‌سازی Batch 2** است، نه نسخه تأییدشده بازار. هیچ پرداخت واقعی یا تسویه بانکی از این محیط انجام نشده است. قبل از Production باید Migration و Edge Functions روی Staging deploy و تست شوند.
