# PATOGH V26 — اصلاحات پیش از آزمون واقعی

این بسته، سورس کامل V25 به‌همراه اصلاحات V26 است.

## ترتیب Migration
1. Migrationهای پایه و V23
2. `20261217210000_v24_five_role_integration_hardening.sql`
3. `20261217230000_v25_market_readiness_attendance_reputation.sql`
4. `20261217233000_v26_pre_staging_cross_role_realtime.sql`

## Preflight
```bash
python tool/preflight_v25_market_readiness.py
python tool/preflight_v26_pre_staging_repairs.py
```

## وضعیت
این نسخه فقط پس از اعمال Migrationها و اجرای پذیرش Staging می‌تواند نامزد انتشار بازار شود. Build واقعی Flutter، اجرای PostgreSQL و آزمون پنج حساب مستقل هنوز انجام نشده‌اند.

برای جزئیات به `docs/V26_PRE_STAGING_REPAIR_REPORT_FA.md` و `RELEASE_BLOCKERS_FA.md` مراجعه کنید.
