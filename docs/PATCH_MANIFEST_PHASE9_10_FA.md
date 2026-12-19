# مانیفست تغییرات V14 — مراحل ۹ و ۱۰

مبنا: `PATOGH_V14_BATCH4_20261214.zip`  
تاریخ: ۱۵ دسامبر ۲۰۲۶

## فایل‌های جدید (۹)

- `backend/supabase/migrations/20261215090000_v14_cross_role_realtime_and_permissions.sql`
- `backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql`
- `docs/PARTICIPANT_ROLE_AUDIT_V14_FA.md`
- `tool/preflight_v14_participant.py`
- `docs/PATCH_MANIFEST_PHASE9_10_FA.md`
- `docs/PHASE9_10_STAGING_CHECKLIST_FA.md`
- `docs/QA_RESULTS_PHASE9_10_FA.md`
- `docs/V14_PHASE9_10_DELIVERY_STATUS_FA.md`
- `tool/preflight_v14_phase9_10.py`

## فایل‌های اصلاح‌شده (تکمیلی بر فهرست قبلی)

- `.github/workflows/build-market-release.yml`
- `.github/workflows/build-public-android.yml`
- `.github/workflows/build-public-ios.yml`
- `.github/workflows/build-staging-apk.yml`
- `.github/workflows/build-staging-web.yml`
- `BATCH4_README_FA.md`
- `LATEST_VERSION.txt`
- `README.md`
- `SHA256SUMS.txt`
- `V14_INTEGRATED_PROGRESS_FA.md`
- `V14_TRANSFER_README_FA.md`
- `V14_WORKING_SNAPSHOT_MANIFEST_FA.md`
- `docs/DEPLOYMENT_GUIDE_BATCH4_FA.md`
- `docs/PATOGH_V14_PHASE5_10_DELIVERY_STATUS_FA.md`
- `docs/PATOGH_V14_TARGET_ARCHITECTURE_FA.md`
- `docs/public_release/PUBLIC_RELEASE_CHECKLIST_FA.md`
- `docs/public_release/PUBLIC_RELEASE_SECRETS_FA.md`
- `lib/models/user_role.dart`
- `lib/pages/admin/admin_approvals_page.dart`
- `lib/pages/admin/admin_dashboard_page.dart`
- `lib/pages/admin/admin_entities_page.dart`
- `lib/pages/admin/admin_users_page.dart`
- `lib/pages/ai_concierge_page.dart`
- `lib/pages/auth/profile_setup_page.dart`
- `lib/pages/conference_center_page.dart`
- `lib/pages/coordinator_dashboard_page.dart`
- `lib/pages/ecosystem_hub_page.dart`
- `lib/pages/enterprise_page.dart`
- `lib/pages/event_detail_page.dart`
- `lib/pages/feedback_center_page.dart`
- `lib/pages/game_detail_page.dart`
- `lib/pages/game_page.dart`
- `lib/pages/game_room_play_page.dart`
- `lib/pages/membership_clubs_page.dart`
- `lib/pages/my_circle_page.dart`
- `lib/pages/notifications_page.dart`
- `lib/pages/organizer_dashboard_page.dart`
- `lib/pages/post_event_feedback_page.dart`
- `lib/pages/professional_public_profile_page.dart`
- `lib/pages/profile_page.dart`
- `lib/pages/role_center_page.dart`
- `lib/pages/root_shell.dart`
- `lib/pages/services_hub_page.dart`
- `lib/pages/social_discovery_page.dart`
- `lib/pages/sponsorship_page.dart`
- `lib/services/platform_services.dart`
- `lib/state/app_state.dart`
- `lib/state/v10_state.dart`
- `lib/state/v11_state.dart`
- `lib/state/v9_state.dart`
- `lib/widgets/role_operations_panel.dart`
- `tool/preflight_v14_batch3.py`
- `tool/preflight_v14_phase5_10.py`
- `tool/preflight_v14_working.py`
- `tool/public_release_preflight.py`

## فایل‌های اصلاح‌شده در Patch شرکت‌کننده

- `.github/workflows/build-staging-apk.yml`
- `.github/workflows/build-staging-web.yml`
- `BATCH4_README_FA.md`
- `LATEST_VERSION.txt`
- `docs/DEPLOYMENT_GUIDE_BATCH4_FA.md`
- `docs/PHASE9_10_STAGING_CHECKLIST_FA.md`
- `docs/QA_RESULTS_PHASE9_10_FA.md`
- `docs/V14_PHASE9_10_DELIVERY_STATUS_FA.md`
- `lib/models/patogh_event.dart`
- `lib/pages/archive_page.dart`
- `lib/pages/category_events_page.dart`
- `lib/pages/chat_page.dart`
- `lib/pages/chat_room_page.dart`
- `lib/pages/event_detail_page.dart`
- `lib/pages/feedback_center_page.dart`
- `lib/pages/home_page.dart`
- `lib/pages/payment_page.dart`
- `lib/pages/payment_return_page.dart`
- `lib/pages/payment_success_page.dart`
- `lib/pages/profile_page.dart`
- `lib/pages/reservation_page.dart`
- `lib/pages/reservation_reminder_page.dart`
- `lib/pages/reputation_page.dart`
- `lib/pages/root_shell.dart`
- `lib/pages/services_hub_page.dart`
- `lib/services/platform_services.dart`
- `lib/state/app_state.dart`
- `lib/widgets/event_card.dart`
- `tool/preflight_v14_phase9_10.py`
- `tool/preflight_market_readiness_v14.py`

## حذف فایل

هیچ فایلی از بسته مبنا حذف نشده است.

## مرز تحویل

این مانیفست تغییرات سورس و کنترل‌های ایستا را فهرست می‌کند. اجرای Migration، Flutter Build، تست PostgreSQL/RLS/Realtime، استقرار Edge Function و پذیرش پنج حساب واقعی Staging هنوز لازم است. وضعیت کامل و چک‌لیست اجرا در `docs/V14_PHASE9_10_DELIVERY_STATUS_FA.md` و `docs/PHASE9_10_STAGING_CHECKLIST_FA.md` آمده است.
