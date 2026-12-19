# گزارش کنترل کیفیت پاتوق V14 — Batch 3

## کنترل‌های ایستای اجراشده

- `python3 tool/preflight_v14_batch3.py` — **۱۷۹ از ۱۷۹ موفق**.
- `python3 tool/preflight_v14_batch2.py` — **۷۴ از ۷۴ موفق**.
- `python3 tool/preflight_calendar_v14.py` — **۳۳ از ۳۳ موفق**.
- `python3 tool/preflight_memorial_v14.py` — **۲۸ از ۲۸ موفق**.
- سلامت ZIP ورودی Batch 2 — `testzip` بدون خطا؛ SHA-256 ورودی: `dd82317be01c521d21af8dd35297692d95af1d1b310c024de1eb077cafa3f4bb`.
- ممیزی امنیتی ایستا `tool/audit_v14_security.py`: **۲۱۲ تابع SECURITY DEFINER** با `search_path` ثابت؛ ۱۴۲ جدول دارای RLS؛ ۲۷ جدول بدون Policy صریح (رفتار deny-by-default و نیازمند بازبینی قصد طراحی)؛ صفر یافته مسدودکننده.
- Migrationهای جدید: تراکنش و dollar-quoteها متوازن؛ ۳۳ RPC جدید در دو Migration تعریف شده‌اند و تمام RPCهای جدید در اسکن ایستا `SECURITY DEFINER` و `search_path` ثابت دارند.
- اتصال Dart برای باشگاه، همایش، اسپانسری، سازمان، B2B، B2E و دعوت کارکنان کنترل شد.
- feature gate سرویس‌های Batch 3 به‌صورت پیش‌فرض خاموش است.
- Realtime subscription برای جدول‌های سازمانی، حمایت، دعوت کارمند و همایش افزوده شد.

## مواردی که اجرا نشده‌اند

- `dart format`, `flutter analyze`, `flutter test` و Build واقعی Android/Web؛ Flutter/Dart CLI در محیط فعلی در دسترس نیست.
- اجرای Migrationها روی PostgreSQL/Supabase Staging؛ دسترسی دیتابیس و `psql` در این محیط در دسترس نیست.
- تست واقعی Auth/RLS/RPC/Realtime با پنج حساب مستقل.
- تست پرداخت اشتراک باشگاه و بلیت پولی همایش؛ این مسیرها عمداً fail-closed هستند و در Batch 3 فعال نشده‌اند.
- تولید/اسکن QR تصویری؛ در این بسته check-in با کد متنی ثبت‌نام انجام می‌شود.
- پرداخت پیش‌فاکتور سازمانی، مصرف اعتبار B2E در checkout و دریافت/تسویه واقعی وجه اسپانسر؛ این موارد به جریان مالی مستقل نیاز دارند.
- تست دستگاه واقعی و بتای چندکاربره.

## مرز ادعا

۱۷۹/۱۷۹ فقط نتیجه کنترل ایستای سورس و تطبیق رشته‌های RPC/UI است؛ این عدد به معنی کامپایل Dart، اجرای SQL، موفقیت دیتابیس زنده یا قبولی پنج نقش نیست.

## وضعیت انتشار

Batch 3 یک کاندید پیاده‌سازی است، نه Release عمومی. Migrationهای جدید فقط روی Staging اجرا شوند. فلگ `PATOGH_V14_BATCH3_SERVICES_ENABLED` تا پایان آزمون پنج‌نقشی خاموش بماند. هیچ تغییر Production در این بسته انجام نشده است.
