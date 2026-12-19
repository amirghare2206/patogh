# یادداشت نسخه V30 — نامزد Staging پاتوق

## اصلاحات محصول
- عنوان، توضیحات، متادیتا و Manifest نسخه وب به هویت فارسی پاتوق اصلاح شد.
- آیکون‌های PWA و favicon با آیکون برند پاتوق جایگزین شدند؛ آیکون پیش‌فرض Flutter حذف شد.
- مسیر دریافت اعتبار میزبان از SELECT مستقیم جدول RPC-only `venues` به RPC مالک‌محور `get_my_venue_reputation_v14` منتقل شد.
- Migration جدید V30 برای RPC میزبان اضافه شد.
- گیت مستقل `PATOGH_V29_MARKET_RC_STAGING_VERIFIED` به مسیرهای انتشار عمومی اضافه شد.

## اصلاحات QA
- assertionهای قدیمی preflight با معماری واقعی V28/V29 همگام شدند.
- preflight اختصاصی V30 برای RPC اعتبار میزبان اضافه شد.
- نسخه Flutter به `1.0.0+30` افزایش یافت.

## وضعیت
این نسخه نامزد ورود به Staging است. Migration جدید هنوز روی PostgreSQL اجرا نشده و Build واقعی Flutter/Android/Web و آزمون پنج‌نقشی انجام‌نشده محسوب می‌شوند.
