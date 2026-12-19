# PATOQ V14 — Cross-Role R8

## مبنا
سورس کامل R7، شامل چهار نقش و گردش‌کار درخواست/پذیرش مکان میزبان مستقل.

## تغییرات R8
- جلوگیری از تغییر زمان/مدت/ظرفیت رویداد تا زمان پاسخ میزبان به درخواست pending.
- جلوگیری از کاهش ظرفیت مکان/سالن به میزانی که درخواست pending را نامعتبر کند.
- لغو درخواست‌های accepted و pending هنگام لغو یا رد رویداد و ارسال اعلان به هر دو طرف.
- جلوگیری از حذف یا انتقال سالن دارای رویداد فعال یا درخواست pending/accepted.
- افزودن SQL smoke probe برای Staging.
- افزودن گیت مستقل انتشار عمومی `PATOGH_VENUE_BOOKING_STAGING_VERIFIED`.
- اصلاح خطای indentation در Workflowهای انتشار عمومی Android و iOS.

## محدودیت اعتبارسنجی
کنترل‌های ایستای سورس، YAML، Python و ساختار لغوی SQL اجرا می‌شوند. Build واقعی Flutter، اجرای PostgreSQL و آزمون چندحسابی Supabase Staging در این محیط ممکن نیست. R8 کاندید Staging است و Production-certified نیست.


## نتایج کنترل آفلاین
- preflight نقش‌ها و گردش‌کار رزرو مکان: موفق
- YAML Workflowها: 8/8 بدون خطا
- Python compileall: موفق
- ممیزی امنیتی: 306 SECURITY DEFINER و 177 نام RPC بررسی شد
- SQL lexical structure: Migrationهای R7/R8 و SQL probe متوازن

## ترتیب Migration
ابتدا Migrationهای قبلی تا `20261215190000`، سپس:
- `20261215200000_v14_cross_role_integration_hardening.sql`
- `20261215210000_v14_organizer_venue_booking_requests.sql`
- `20261215220000_v14_venue_booking_edge_case_hardening.sql`

## انتشار
گیت `PATOGH_VENUE_BOOKING_STAGING_VERIFIED` باید فقط پس از آزمون واقعی Staging و ثبت شواهد true شود. هیچ آزمون آفلاینی جایگزین آن نیست.
