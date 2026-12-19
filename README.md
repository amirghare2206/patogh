# پاتوق — V29 Market Release Candidate

نسخه کاری فعلی: `PATOGH_V29_MARKET_RELEASE_CANDIDATE_20261218`؛ مبتنی بر V28.

**دامنه V29:** منوی سرویس‌های نقش‌محور و واکنش‌گرا، مرکز اجتماع با شش مقصد اجتماعی، رنگ تأکیدی مستقل برای پنج نقش، و افزایش عرض محتوای نمایشگرهای عریض بدون تغییر محدودیت موبایل.

**وضعیت انتشار:** Release Candidate؛ هنوز Production-certified نیست. گیت‌های پرداخت، SMS/OTP، Push، RLS، Migrationهای Staging و پذیرش پنج نقش باید تکمیل شوند. هیچ Migration جدیدی در V29 اضافه نشده است.

راهنمای این نسخه:
- `RELEASE_NOTES_V29_MARKET_RC_FA.md`
- `BUILD_STATUS_V29_FA.md`
- `docs/V29_MARKET_RC_ACCEPTANCE_FA.md`
- `tool/preflight_v29_market_rc.py`

---

# پاتوق — V28 Reference Design Alignment

نسخه کاری فعلی: `PATOGH_V28_REFERENCE_DESIGN_20261218`؛ مبتنی بر سورس کامل V27 و دو تصویر مرجع تأییدشده Android.

**هدف V28:** حفظ هویت واقعی اپلیکیشن پاتوق و اصلاح اختلاف‌های V27 با صفحه خانه مرجع؛ شامل پالت برند، نوار چهارگزینه‌ای شرکت‌کننده، حلقه استوری و کنترل‌های مشترک.

**وضعیت انتشار:** نامزد Staging، نه نسخه Production-certified. Flutter Analyze/Test، Build واقعی Android/Web، اجرای Staging و پذیرش پنج نقش هنوز باید تکمیل شوند. V28 Migration جدیدی ندارد و Migrationهای V24 تا V27 بدون تغییر باقی مانده‌اند.

راهنمای اصلی:
- `README_V28_REFERENCE_DESIGN_FA.md`
- `docs/V28_REFERENCE_DESIGN_GUIDE_FA.md`
- `docs/V28_REFERENCE_DESIGN_AUDIT_REPORT_FA.md`
- `docs/V28_STAGING_CHECKLIST_FA.md`
- `BUILD_STATUS_V28_FA.md`

---

## تاریخچه نسخه‌های قبلی (مستندات تاریخی)

### Latest delivery — Patogh V21 Admin Command Center (2026-12-16)

The V21 tranche upgrades the existing admin landing page into a server-backed command center. It adds a unified operational overview, a cross-service review queue, a combined audit timeline, and navigation to the existing specialist admin modules.

- `RELEASE_NOTES_V21_ADMIN_COMMAND_CENTER_FA.md` — delivered scope and runtime limitations.
- `docs/V21_ADMIN_COMMAND_CENTER_STAGING_RUNBOOK_FA.md` — Staging-only deployment and acceptance sequence.
- `docs/V21_ADMIN_COMMAND_CENTER_STAGING_SQL_CHECKS.sql` — SQL smoke checks for the three admin RPCs, grants, audit trigger and index.
- `backend/supabase/migrations/20261216170000_v21_admin_command_center.sql` — additive V21 migration.
- `tool/preflight_v21_admin_command_center.py` — 10 offline source checks.

V21 is a Staging candidate. It does not activate feature flags, alter GitHub release secrets, process payments, or claim FCM/Scheduler health. Apply the migration only after V20 on Staging; complete the admin/non-admin account tests and Flutter Web/mobile build before any release decision.

---

# PATOQ V14 — Cross-Role R9

Current continuation release: **R9**. The complete cross-service audit is documented in `docs/V14_CROSS_SERVICE_AUDIT_R9_FA.md`; deployment checks are in `docs/V14_CROSS_SERVICE_STAGING_SQL_CHECKS.sql` and behavioral scenarios are in `docs/V14_CROSS_ROLE_STAGING_TEST_PLAN_FA.md`.

R9 is a **Staging candidate**, not a Production-certified build. Apply migrations in timestamp order and complete the multi-account Staging plan before enabling public release gates.

---

# Patogh V14 — Batch 2 Candidate (Surprise, Payments & Golrizon)

This candidate is based on the delivered V14 Batch 1 source and continues the V14 Phase 5–10 repaired source supplied by the project owner. It is **not approved for public release** until Flutter checks, Staging migrations, payment/SMS/Push verification, and five-role device/multi-user acceptance tests have passed.

`SHA256SUMS.txt` is the current full-source checksum manifest. The older `PATOGH_V14_PHASE5_10_REPAIR_SHA256SUMS.txt` is a historical baseline manifest.

Start with:

- `BATCH2_README_FA.md` — راهنمای سریع بسته دوم.
- `docs/V14_BATCH2_SURPRISE_PAYMENTS_GOLRIZON_FA.md` — دامنه، Migration، Secrets، زمان‌بند و محدودیت‌ها.
- `docs/PAYMENT_PROVIDER_CONTRACT_BATCH2_FA.md` — قرارداد درگاه Zarinpal و generic.
- `docs/QA_RESULTS_BATCH2_FA.md` — نتایج کنترل ایستا و تست‌های باقیمانده.
- `docs/DEPLOYMENT_GUIDE_BATCH2_FA.md` — راهنمای اجرای Staging و Secrets.
- `docs/PATCH_MANIFEST_BATCH2_FA.md` — فهرست تغییرات فایل‌به‌فایل.
- `V14_TRANSFER_README_FA.md` — safe transfer and Staging-only migration order.
- `docs/PATOGH_V14_MARKET_READINESS_STATUS_FA.md` — latest changes, real test status, and blockers before public release.
- `PATOGH_V14_MARKET_READINESS_PATCH_MANIFEST_FA.md` — exact file-level patch manifest and static test results.
- `tool/preflight_market_readiness_v14.py` — static checks for Production gates and five-role event operations.
- `V14_INTEGRATED_PROGRESS_FA.md` — implemented vs pending work.
- `docs/V14_BETA_10_TEST_PLAN_FA.md` — ten-user beta acceptance checklist.
- `python3 tool/preflight_v14_working.py` — static repository guard checks (not a Dart/SQL compiler).

Do not run V14 migrations against Production. Signing files and local secrets are intentionally excluded from the transfer archive.

- `docs/PATOGH_V14_POST_PHASE3_ROADMAP_FA.md` — نقشه راه فازهای ۴ تا ۱۰.
- `docs/PATOGH_V14_PHASE4_IMPLEMENTATION_REPORT_FA.md` — گزارش فاز چهارم.


## Service Completion Tranche 1 — Calendar and Personal Reminders

This tranche connects the personal calendar and occasion reminders to server-side RPCs, adds a protected reminder worker entry point, removes sample-only calendar data from connected mode, and connects memorial approval to the admin RPC.

- `docs/PATOGH_V14_COMPLETION_TRANCHE1_FA.md` — scope, deployment order, and remaining validation.
- `backend/supabase/migrations/20261213140000_v14_calendar_reminders.sql` — Staging-only calendar/reminder RPC migration.
- `backend/supabase/functions/process-occasion-reminders/index.ts` — protected Edge Function for the scheduled reminder worker.
- `python3 tool/preflight_calendar_v14.py` — 28 static checks for this tranche.

The reminder worker only creates durable in-app notifications. Configure and schedule the Edge Function before claiming reminder delivery is active. Audience notifications and external calendar feeds remain pending.

## V14 Post-Phase-10 Market Readiness Update

This candidate adds fail-closed Production configuration, prevents new events from becoming public before moderation, persists event audience policies, adds real admin overview/user/entity RPCs, and gates local/demo-only service modules in Production.

The new migration `backend/supabase/migrations/20261213120000_v14_market_readiness_core.sql` must be reviewed and applied to Staging only. No migration in this package has been applied to Production.

- `docs/PATOGH_V14_PHASE7_10_REPAIR_REPORT_FA.md` — اصلاحات تکمیلی درخواست رویداد، دعوت‌نامه، ظرفیت و سخت‌سازی RPC.
- `tool/audit_v14_security.py` — فهرست ایستای SECURITY DEFINER، RPCهای استفاده‌شده و جدول‌های RLS.

### Additional V14 memorial checks

```bash
python3 tool/preflight_memorial_v14.py
```

Apply the new migration `20261213130000_v14_memorial_core.sql` on Staging only, after reviewing the migration chain and taking a backup. Do not apply it to Production before the Staging role/access tests pass.


## Latest delivery — V14 Batch 1 (2026-12-14)

This source snapshot implements the first two completion items: server-managed calendar feeds, circle occasion reminders, FCM device registration/delivery, event memories/media albums, and private-event invitations/RSVP. It is still a Staging candidate, not a public release.

- `docs/V14_BATCH1_CALENDAR_PUSH_MEMORIES_PRIVATE_INVITES_FA.md` — deployment order, feed providers, Edge Function secrets, scheduler setup, and limitations.
- `docs/QA_RESULTS_BATCH1_FA.md` — current static validation results and checks that remain unrun.
- `backend/supabase/migrations/20261214150000_v14_push_circle_calendar_feeds.sql`
- `backend/supabase/migrations/20261214160000_v14_memories_private_events.sql`
- `tool/preflight_v14_batch1.py` — run with `python3 tool/preflight_v14_batch1.py`.

The new migrations and Edge Functions must be deployed to Supabase Staging only. Configure the FCM service-account JSON and project ID, calendar provider keys, host allowlist, and protected schedulers before claiming real Push/feed delivery. Flutter/Dart builds, PostgreSQL migration execution, device delivery, and five-role Staging tests remain required. Do not deploy to Production.


## Latest delivery — V14 Batch 2 (2026-12-14)

This source snapshot implements completion items 3 and 4: server-backed Surprise plans and companion management; secure payment intents, provider verification and ledger; private-event publication payments; Golrizon contributions and admin settlement workflow.

- `BATCH2_README_FA.md` — concise transfer guide.
- `docs/V14_BATCH2_SURPRISE_PAYMENTS_GOLRIZON_FA.md` — implementation scope, migration order, secrets, scheduler, limitations and Staging tests.
- `docs/PAYMENT_PROVIDER_CONTRACT_BATCH2_FA.md` — Zarinpal adapter and generic provider request/verify contract.
- `docs/QA_RESULTS_BATCH2_FA.md` — 73 static checks and remaining runtime validation.
- `docs/PATCH_MANIFEST_BATCH2_FA.md` — changed files.
- `backend/supabase/migrations/20261214170000_v14_surprise_payments_golrizon.sql` — Staging-only migration.
- `tool/preflight_v14_batch2.py` — Batch 2 static checks.

Payment credentials are not included. Payment provider configuration, Staging migration, callback tests, expiry scheduler, Flutter builds, five-role RLS tests and real settlement receipt tests remain required. Do not deploy to Production.


## Latest delivery — V14 Batch 3 (2026-12-14)

This source snapshot continues from Batch 2 and adds server-backed membership clubs, conference event configuration and registration, sponsorship management, and B2B/B2E organization workflows.

- `docs/V14_BATCH3_CLUBS_CONFERENCES_SPONSORSHIP_ENTERPRISE_FA.md` — scope and known boundaries.
- `docs/QA_RESULTS_BATCH3_FA.md` — static checks and remaining runtime validation.
- `docs/DEPLOYMENT_GUIDE_BATCH3_FA.md` — Staging migration and role-test instructions.
- `docs/PATCH_MANIFEST_BATCH3_FA.md` — file-level change summary.
- `backend/supabase/migrations/20261214180000_v14_clubs_conferences.sql`
- `backend/supabase/migrations/20261214190000_v14_sponsorship_enterprise.sql`
- `python3 tool/preflight_v14_batch3.py` — static source checks.

The Batch 3 feature gate defaults to disabled. After both migrations are reviewed and applied to Staging, use `--dart-define=PATOGH_V14_BATCH3_SERVICES_ENABLED=true` for a Staging build only. Paid club memberships and conference tickets, organization invoice payment, B2E credit redemption at checkout, sponsor money transfer, and QR image scanning are not enabled in this batch. Flutter builds, PostgreSQL execution, and five-role Staging tests remain required. Do not deploy to Production.


## Latest delivery — V14 Batch 4 (Stages 7 and 8, 2026-12-14)

Batch 4 continues from `PATOGH_V14_BATCH3_20261214.zip` and adds:

- Stage 7: server-ranked event and venue discovery, profile suggestions, hide preferences, and the authenticated `patogh-assistant` Edge Function with explicit AI consent and deterministic fallback.
- Stage 8: server-authoritative Chess and Backgammon engines with interactive client boards.
- New migrations: `20261214200000_v14_discovery_assistant.sql` and `20261214210000_v14_chess_backgammon_engines.sql`.
- Static preflight: `python3 tool/preflight_v14_batch4.py`.

Batch 4 has both a Flutter feature gate (default false) and a server feature flag (`patogh_feature_flags_v14.batch4`, default false). Apply migrations and enable only on Staging after review. The optional generative assistant needs Supabase Edge deployment and `OPENAI_API_KEY`; without it, deterministic discovery still works. Backgammon doubling cube/match scoring and chess clock/rating are not included. Flutter Build, live PostgreSQL execution and five-role Staging acceptance remain required. Do not deploy this candidate to Production.


## Latest delivery — V14 Stages 9 and 10 (2026-12-15)

The current candidate continues from Batch 4 and adds cross-role Realtime synchronization, account-cache cleanup, Staging-only gates for Batch 4, Admin global operations, and safer Staging build workflows. The agreed role model is preserved: coordinator/leader share one professional profile and permission role; agency is an organizer entity category, not a separate role. See `docs/V14_PHASE9_10_DELIVERY_STATUS_FA.md`, `docs/QA_RESULTS_PHASE9_10_FA.md`, and `docs/PHASE9_10_STAGING_CHECKLIST_FA.md`.

Static source checks pass, but Flutter builds, PostgreSQL migrations, live RLS/Realtime and the five-account Staging acceptance matrix are still required. This is not a public release.


## Latest V14 participant audit patch — 2026-12-15

The latest Staging candidate includes a participant-role audit and fixes for payment confirmation refresh, reservation write security, exact-location privacy, event discussion/ratings, historical chat rooms, archive, home refresh, and city filtering. See `docs/PARTICIPANT_ROLE_AUDIT_V14_FA.md` and run `python3 tool/preflight_v14_participant.py`. The new migration `20261215110000_v14_participant_access_and_engagement.sql` is Staging-only; runtime acceptance is still required before public release.


## Latest V14 venue/host role audit patch — 2026-12-15

The `venue` role audit adds owner-scoped rejected-event correction/resubmission for venue owners, aligns the venue `draft -> submitted` lifecycle action with the server RPC, and exposes the Batch 3 B2B/B2E, sponsorship, conference and clubs shortcuts in the venue dashboard. See `docs/V14_VENUE_HOST_AUDIT_REPAIR_FA.md` and run `python3 tool/preflight_v14_venue.py`.

New Staging-only migration: `backend/supabase/migrations/20261215150000_v14_venue_host_audit_hardening.sql`. Apply only after the organizer audit migration. Flutter builds, PostgreSQL execution and multi-account Staging acceptance remain required. Demo-only venue menu/reputation/type features remain disabled in connected mode until server-backed workflows exist.

## Latest social repair bundle

The latest offline source bundle is **PATOGH_V20_SOCIAL_REPAIR_20261216**. It adds the V19 social/comment/RLS/moderation hardening and V20 private direct messaging + block/unblock lifecycle. See `RELEASE_NOTES_V20_SOCIAL_REPAIR_FA.md` and the Staging runbooks under `docs/`. This bundle is a Staging candidate only; apply migrations in order and complete the multi-account tests before any Production release.


## نسخه V23 — عملیات سازمانی و اسپانسری ادمین
برای مشاهده و بررسی سازمان‌ها، درخواست‌های سازمانی، حامیان، حمایت‌های رویداد و فاکتورهای سازمانی به صفحه فارسی «مدیریت سازمان‌ها و حامیان» در پنل ادمین مراجعه کنید. راهنمای نصب Staging در `docs/V23_ENTERPRISE_ADMIN_STAGING_RUNBOOK_FA.md` است. این نسخه پس از V22 و فقط ابتدا در Staging اجرا شود.


## ادامه توسعه V24 — ممیزی پنج‌نقشی
برای اصلاحات یکپارچگی بین شرکت‌کننده، میزبان، هماهنگ‌کننده، برگزارکننده و مدیر سامانه، Migration نسخه ۲۴ و راهنمای `docs/V24_FIVE_ROLE_INTEGRATION_STAGING_RUNBOOK_FA.md` را ببینید. این نسخه پس از V23 و فقط ابتدا در Staging اجرا شود.


## ممیزی پنج‌نقشی V24
گزارش یافته‌ها و اصلاحات یکپارچگی در `docs/V24_FIVE_ROLE_INTEGRATION_AUDIT_REPORT_FA.md` و راهنمای پذیرش در `docs/V24_FIVE_ROLE_INTEGRATION_STAGING_RUNBOOK_FA.md` قرار دارد. اجرای Staging و آزمون واقعی پنج نقش قبل از Production الزامی است.


## V25 — ممیزی آمادگی بازار و تعامل پنج نقش (2026-12-17)

- `RELEASE_NOTES_V25_MARKET_READINESS_FA.md` — تغییرات و محدودیت‌های نسخه.
- `docs/V25_ROLE_SERVICE_MATRIX_FA.md` — ماتریس پنج نقش، سرویس‌ها و اثر بین‌صفحه‌ای.
- `docs/V25_FIVE_ROLE_TEST_PLAN_FA.md` — ۲۴ سناریوی پذیرش و آزمون هم‌زمانی.
- `docs/V25_MARKET_READINESS_AUDIT_REPORT_FA.md` — یافته‌ها، اصلاحات ו تصمیم انتشار.
- `docs/V25_STAGING_ACCEPTANCE_RUNBOOK_FA.md` و `docs/V25_STAGING_SQL_CHECKS.sql` — ترتیب Migration و آزمون Staging.
- `backend/supabase/migrations/20261217230000_v25_market_readiness_attendance_reputation.sql` — اصلاح حضور فردی در بازخورد/اعتبار و Realtime.
- `tool/preflight_all.py` و `tool/preflight_v25_market_readiness.py` — Preflight یکپارچه و V25.

V25 فقط پس از موفقیت آزمون Staging و تکمیل موانع مالی/حقوقی/فروشگاهی می‌تواند برای انتشار بازار بررسی شود.
