# Patogh V20 — Social, Comments, Moderation & Direct Messaging

این نسخه روی سورس V17 کار می‌کند و Migration موجود V18 را حفظ می‌کند.

## افزوده/اصلاح‌شده
- کامنت و پاسخ یک‌سطحی، ویرایش، حذف امن، گزارش و محدودیت سرعت.
- سیاست‌های RLS/SELECT برای Realtime و فیلتر block دوطرفه.
- نقش فعال انتخاب‌شده برای پست، استوری و بازخورد حرفه‌ای.
- ایجاد اتمیک پست/استوری/پیام همراه رسانه.
- گزارش و پنهان‌سازی/بازگردانی مدیریتی پست، کامنت، دیدگاه رویداد، امتیاز رویداد، استوری و پیام.
- مدیریت اعضای گروه/کانال و مجوز ارسال بر مبنای نقش مالک/مدیر/عضو.
- پیام خصوصی یک‌به‌یک، اعلان پیام جدید و بازکردن DM از پروفایل و تایم‌لاین.
- چرخه کامل block/unblock و صفحه کاربران مسدودشده.
- هم‌ترازسازی Signed URL رسانه با سیاست‌های دسترسی محتوای والد.

## Migration order
1. V18 — `20261216130000_v18_social_comment_community_chat_hardening.sql`
2. V19 — `20261216150000_v19_social_policy_realtime_and_moderation.sql`
3. V20 — `20261216160000_v20_private_direct_messaging.sql`

Migrationها فقط در Staging اجرا شوند؛ تاریخچه اعمال‌شده را پاک نکنید و Migration قبلی را دوباره اجرا نکنید. Edge Function `get-media-url` نسخه جدید نیز باید Deploy شود.

## اعتبارسنجی
- تمام preflightهای موجود V12 تا V17: بدون FAIL.
- V19: 27/27 PASS.
- V20: 12/12 PASS.
- Python compileall، YAML parsing و TypeScript syntax check: موفق.
- Flutter/Dart analyzer، اجرای PostgreSQL/Supabase، Build و تست چندحسابی هنوز در محیط واقعی اجرا نشده‌اند.

**وضعیت:** کاندید Staging؛ نه گواهی Production.
