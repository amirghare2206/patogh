#!/usr/bin/env python3
"""Static source contract checks for Patogh V14 Phase 5-10 working bundle."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(label, condition):
    checks.append((label, bool(condition)))

migration = ROOT / 'backend/supabase/migrations/20261213100000_v14_operational_lifecycle_and_notifications.sql'
sql = migration.read_text() if migration.exists() else ''
service = (ROOT / 'lib/services/platform_services.dart').read_text()
panel = (ROOT / 'lib/widgets/role_operations_panel.dart').read_text()
notifications = (ROOT / 'lib/pages/notifications_page.dart').read_text()
games = (ROOT / 'lib/pages/game_page.dart').read_text()

check('migration exists', bool(sql))
check('migration transaction boundaries', '\nbegin;' in sql and sql.strip().endswith('commit;'))
for fn in ['get_my_role_operations_v14', 'transition_event_lifecycle_v14', 'record_event_checkin_v14', 'mark_notification_read_v14', 'mark_all_notifications_read_v14']:
    check(f'RPC defined: {fn}', f'function public.{fn}' in sql)
for table in ['event_checkins_v14', 'event_operations_audit_v14']:
    check(f'RLS enabled: {table}', f'alter table public.{table} enable row level security' in sql)
    check(f'direct grants revoked: {table}', f'revoke all on public.{table} from anon, authenticated' in sql)
for fn in ['get_my_role_operations_v14', 'transition_event_lifecycle_v14', 'record_event_checkin_v14', 'mark_notification_read_v14', 'mark_all_notifications_read_v14']:
    check(f'public execute revoked: {fn}', f'revoke all on function public.{fn}' in sql)
    check(f'authenticated execute granted: {fn}', f'grant execute on function public.{fn}' in sql)
check('event lifecycle statuses present', all(x in sql for x in ['draft','submitted','approved','published','booking_open','full','in_progress','completed','archived','cancelled']))
check('capacity synchronization trigger present', 'trg_sync_event_reservation_capacity_v14' in sql)
check('durable event notifications present', "'event_lifecycle'" in sql and "'event_checkin'" in sql)
for method in ['fetchMyRoleOperationsV14', 'transitionEventLifecycleV14', 'recordEventCheckinV14', 'fetchNotificationsV14', 'markNotificationReadV14', 'markAllNotificationsReadV14']:
    check(f'Dart service method: {method}', method in service)
check('shared operational panel has RPC-backed loading', 'fetchMyRoleOperationsV14' in panel)
for role in ['venue','coordinator','organizer']:
    file = {'venue':'venue_dashboard_page.dart','coordinator':'coordinator_dashboard_page.dart','organizer':'organizer_dashboard_page.dart'}[role]
    content = (ROOT / 'lib/pages' / file).read_text()
    check(f'{role} dashboard wired', 'RoleOperationsPanel' in content and f"role: '{role}'" in content)
check('notifications page uses persistent backend', 'fetchNotificationsV14' in notifications and 'markAllNotificationsReadV14' in notifications)
check('fake notification examples removed', 'پیشنهاد پاتوق' not in notifications and 'رزرو تأیید شد' not in notifications)
check('chess engine is Staging-only behind the independent Batch 4 gate',
      "title: 'شطرنج آنلاین'" in games and "AppConfig.isStaging" in games and
      "AppConfig.batch4ServicesEnabled" in games and "AppConfig.batch3ServicesEnabled" not in games)
check('backgammon engine is Staging-only behind the independent Batch 4 gate',
      "title: 'تخته نرد'" in games and "AppConfig.isStaging" in games and
      "AppConfig.batch4ServicesEnabled" in games and "AppConfig.batch3ServicesEnabled" not in games)
check('no production ref in new migration', 'dzbslxoquiwgabdtwjbv' not in sql)


phase7_10 = ROOT / 'backend/supabase/migrations/20261213110000_v14_phase7_10_hardening.sql'
phase7_sql = phase7_10.read_text() if phase7_10.exists() else ''
app_state = (ROOT / 'lib/state/app_state.dart').read_text()
services = (ROOT / 'lib/services/platform_services.dart').read_text()

check('phase 7/10 hardening migration exists', bool(phase7_sql))
check('phase 7/10 migration transaction boundaries',
      phase7_sql.lstrip().startswith('--') and '\nbegin;' in phase7_sql and phase7_sql.strip().endswith('commit;'))
for fn in [
    'create_event_request_v14',
    'list_event_requests_v14',
    'support_event_request_v14',
    'create_event_invitation_v14',
    'claim_event_invitation_v14',
    'review_event_request_v14',
    'respond_event_invitation_v14',
    'revoke_event_invitation_v14',
    'reconcile_event_reservation_capacity_v14',
]:
    check(f'phase 7/10 RPC/helper defined: {fn}', f'function public.{fn}' in phase7_sql)
check('event request direct update revoked',
      'revoke all on public.event_requests from public, anon, authenticated' in phase7_sql)
check('event invitation direct insert/update/delete revoked',
      'revoke insert, update, delete on public.event_invitations from public, anon, authenticated' in phase7_sql)
check('event request review requires admin',
      'if not public.is_admin() then raise exception \'ADMIN_REQUIRED\'; end if;' in phase7_sql)
check('event request review RPC is authenticated allow-listed',
      "'review_event_request_v14'" in phase7_sql and
      'grant execute on function %s to authenticated' in phase7_sql)
check('invitation response validates recipient ownership',
      'v_inv.invitee_user_id is distinct from v_uid' in phase7_sql)
check('invitation response limits plus ones',
      'PLUS_ONE_LIMIT_EXCEEDED' in phase7_sql)
check('capacity trigger reconciles old and new event ids',
      'old.event_id is distinct from new.event_id' in phase7_sql and
      'perform public.reconcile_event_reservation_capacity_v14(old.event_id)' in phase7_sql)
check('check-in closed event guard',
      'EVENT_CHECKIN_CLOSED' in phase7_sql)
check('check-in avoids duplicate notifications',
      'v_previous is distinct from coalesce(p_checked_in,true)' in phase7_sql)
check('global SECURITY DEFINER public execute revocation present',
      'revoke all on function %s from public, anon' in phase7_sql)
check('trusted service role retains backend execution',
      'grant execute on function %s to service_role' in phase7_sql)
check('RLS helper is re-granted to authenticated',
      "'can_access_chat_room_v12'" in phase7_sql)
check('public professional profile anonymous exception retained',
      "v_function.proname = 'get_public_professional_profile_v14'" in phase7_sql and
      'to anon, authenticated' in phase7_sql)
for method in [
    'fetchEventRequestsV14',
    'createEventRequestV14',
    'supportEventRequestV14',
    'createEventInvitationV14',
    'claimEventInvitationV14',
    'respondEventInvitationV14',
    'revokeEventInvitationV14',
]:
    check(f'phase 7/10 Dart API: {method}', method in services)
check('AppState remote event request refresh wired',
      'refreshEventRequestsV14(notify: false)' in app_state)
check('AppState remote event request create wired',
      'PlatformServices.createEventRequestV14' in app_state)
check('AppState remote event request support wired',
      'PlatformServices.supportEventRequestV14' in app_state)

failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(('PASS' if ok else 'FAIL') + ': ' + label)
print(f'\n{len(checks)-len(failed)}/{len(checks)} static checks passed')
if failed:
    sys.exit(1)
