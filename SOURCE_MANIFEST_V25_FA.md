# مانیفست سورس PATOGH V25 Market Readiness Candidate

شناسه نسخه: `PATOGH_V25_MARKET_READINESS_RC_20261217`
مبنای سورس: V24 Five Role Integration؛ شامل Migration اصلاح‌شده V24 و Migration جدید V25.
تعداد فایل‌های سورس پیش از افزودن این مانیفست و فایل checksum: 528
حجم مجموع فایل‌ها: 8,060,507 bytes

## فایل‌های کلیدی V25
- `backend/supabase/migrations/20261217210000_v24_five_role_integration_hardening.sql`
- `backend/supabase/migrations/20261217230000_v25_market_readiness_attendance_reputation.sql`
- `tool/preflight_all.py`
- `tool/preflight_v25_market_readiness.py`
- `docs/V25_MARKET_READINESS_AUDIT_REPORT_FA.md`
- `docs/V25_ROLE_SERVICE_MATRIX_FA.md`
- `docs/V25_FIVE_ROLE_TEST_PLAN_FA.md`
- `docs/V25_STAGING_ACCEPTANCE_RUNBOOK_FA.md`
- `docs/V25_STAGING_SQL_CHECKS.sql`

## وضعیت کنترل
- Preflight: ۲۹ اسکریپت، صفر شکست، ۱٬۰۲۹/۱٬۰۲۹ کنترل گزارش‌شده.
- Preflight V25: ۳۳/۳۳.
- Workflow YAML: ۸/۸ Parse.
- Build Flutter، اجرای PostgreSQL و پذیرش واقعی پنج حساب هنوز اجرا نشده‌اند.
- وضعیت: Staging Candidate؛ نه Production-certified.

برای بررسی تمام فایل‌ها و هش‌ها از `SHA256SUMS_V25.txt` استفاده کنید.
