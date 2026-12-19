# PATOQ V14 — Role Reputation & Professional Profiles V16

## تغییرات اصلی
- موتور امتیازدهی متقابل برای participant, organizer, venue, coordinator.
- شاخص‌های اختصاصی هر نقش و محاسبه امتیاز در سمت سرور.
- ثبت فقط پس از رویداد تکمیل‌شده و حضور/مسئولیت تأییدشده.
- پشتیبانی از coordinator اصلی و اعضای تیم اجرایی مجاز در `event_staff`.
- جلوگیری از خودارزیابی، ارزیابی خارج از رویداد و ارزیابی کاربران مسدودشده.
- پنجره ویرایش ۷ روزه، تأخیر blind برابر ۴۸ ساعت و گزارش سه‌مرحله‌ای برای moderation.
- سطح‌بندی مبتنی بر تعداد تجربه و امتیاز تعدیل‌شده.
- داشبورد اعتبار برای چهار نقش و پروفایل عمومی شرکت‌کننده.
- نمایش اعتبار نقش‌های حرفه‌ای در پروفایل عمومی و صفحه جزئیات رویداد.
- کنترل حریم خصوصی برای خاموش/روشن‌کردن نمایش عمومی اعتبار.
- تفکیک اعتبار حرفه‌ای مالک میزبان از بازخورد هر مکان/شعبه.
- گیت انتشار مستقل برای Staging واقعی.

## Migration
`20261215250000_v14_cross_role_reputation_profiles_v16.sql`

## تست
`tool/preflight_v16_role_reputation.py`
نتیجه کنترل ایستای اختصاصی: `38/38`.

## Staging
راهنما: `docs/V16_ROLE_REPUTATION_STAGING_RUNBOOK_FA.md`
SQL probe: `docs/V16_ROLE_REPUTATION_STAGING_SQL_CHECKS.sql`

## محدودیت
Flutter Build، اجرای واقعی PostgreSQL و آزمون Supabase چندحسابی در این محیط انجام نشده است. نسخه کاندید Staging است و Production-certified نیست.

- Preflight نقش‌ها و سرویس‌های قبلی نیز مجدداً اجرا شد: participant 40/40، organizer 45/45، venue 51/51، coordinator 19/19، cross-service 51/51، universal venues 52/52، venue booking 49/49، pricing 40/40 و phase 9/10 برابر 137/137.
