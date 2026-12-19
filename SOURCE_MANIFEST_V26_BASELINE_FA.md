# مانیفست سورس PATOGH V26 — Pre-Staging Repairs

شناسه نسخه: `PATOGH_V26_PRE_STAGING_REPAIRS_20261217`
مبنای سورس: بسته کامل V25 Market Readiness Candidate به‌همراه اصلاحات V26.
تعداد فایل‌های منبع (بدون مانیفست و checksum): 536
حجم مجموع فایل‌ها (بدون مانیفست و checksum): 8,139,763 bytes

## اصلاحات V26
- اصلاح Realtime صف گزارش‌های تخلف مدیر.
- افزودن Realtime برای درخواست‌ها/پیشنهادهای سازمانی، سازمان و اعضا، حامیان، حمایت‌ها و دعوت‌های اسپانسری.
- اعلان تصمیم به مالک پیشنهاد سازمانی قدیمی در صورت خالی بودن `proposer_user_id`.
- الزام صریح حضور شخصی در صفحات بازخورد؛ حذف fallback به حضور کلی رزرو.
- حذف محبوبیت محلی/دمو از حساب‌های متصل.
- افزودن Gate انتشار عمومی `PATOGH_V26_PRE_STAGING_REPAIRS_VERIFIED`.

## فایل‌های کلیدی
- `backend/supabase/migrations/20261217210000_v24_five_role_integration_hardening.sql`
- `backend/supabase/migrations/20261217230000_v25_market_readiness_attendance_reputation.sql`
- `backend/supabase/migrations/20261217233000_v26_pre_staging_cross_role_realtime.sql`
- `tool/preflight_v25_market_readiness.py`
- `tool/preflight_v26_pre_staging_repairs.py`
- `docs/V26_PRE_STAGING_REPAIR_REPORT_FA.md`
- `docs/V25_FIVE_ROLE_TEST_PLAN_FA.md`
- `docs/V25_STAGING_ACCEPTANCE_RUNBOOK_FA.md`
- `RELEASE_BLOCKERS_FA.md`

## کنترل‌های تأییدشده در این بسته
- V25 Preflight: ۳۳/۳۳.
- V26 Preflight: ۱۸/۱۸.
- Flutter Analyze/Test/Build و اجرای PostgreSQL/Supabase Staging در این محیط اجرا نشده‌اند.
- اجرای جامع `preflight_all.py` در این محیط به‌دلیل توقف زمان اجرا/خطای warm-up ابزار جانبی کامل نشد.
- وضعیت: اصلاحات پیش از Staging؛ نه Production-certified و نه نسخه نهایی فروشگاهی.

هش‌های فایل‌ها در `SHA256SUMS_V26.txt` آمده‌اند.
