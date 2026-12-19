from pathlib import Path
import re, sys
ROOT=Path(__file__).resolve().parents[1]
def read(path): return (ROOT/path).read_text(encoding='utf-8')
checks=[]
def check(name, ok):
    checks.append((name,bool(ok)))
    print(('PASS' if ok else 'FAIL')+': '+name)
sql=read('backend/supabase/migrations/20261215190000_v14_coordinator_leader_workflow_hardening.sql')
ui=read('lib/widgets/role_operations_panel.dart')
dash=read('lib/pages/coordinator_dashboard_page.dart')
service=read('lib/services/platform_services.dart')
check('Coordinator role operations expose exact staff assignment roles','my_staff_roles' in sql and 'direct_coordinator' in sql)
check('Direct coordinator ownership is scoped to the current authenticated user','c.id=e.coordinator_id and c.user_id=v_user' in sql)
check('Staff event visibility includes only assignments owned by current user','s.event_id = e.id and s.user_id = v_user' in sql)
check('Check-in-only assignments do not receive lifecycle management in UI',"staffRoles.contains('checkin_only')" in ui and 'canManageLifecycle' in ui)
check('Check-in UI is limited to open, full or in-progress events',"'booking_open', 'full', 'in_progress'" in ui)
check('Check-in UI requires a settled eligible reservation',"'reserved', 'confirmed'" in ui and "'not_required', 'paid'" in ui)
check('Check-in server rejects unpaid reservations','RESERVATION_PAYMENT_NOT_SETTLED' in sql)
check('Check-in server rejects closed events','EVENT_CHECKIN_CLOSED' in sql)
check('Check-in server enforces event assignment and active professional role',"ur.role='coordinator' and ur.status='active'" in sql and 'EVENT_ACCESS_DENIED' in sql)
check('Check-in audit captures previous and new state','previous_checked_in' in sql)
check('Duplicate check-in requests do not create duplicate attendee notifications','if v_previous is distinct from coalesce(p_checked_in,true)' in sql)
check('Operational changes publish realtime pulses','trg_sync_pulse_coordinator_checkins_v14' in sql and 'trg_sync_pulse_coordinator_staff_v14' in sql)
check('Coordinator dashboard explains role boundaries','حدود مسئولیت‌ها' in dash and 'مدیریت مالی' in dash)
check('Client uses server RPCs for event operations','get_my_role_operations_v24' in service or 'get_my_role_operations_v14' in service and 'record_event_checkin_v14' in service)
check('Migration is transaction wrapped',sql.strip().startswith('--') and 'begin;' in sql and sql.strip().endswith('commit;'))
check('Migration SQL dollar quoting balanced',sql.count('$$')%2==0)
clean=re.sub(r'--[^\n]*','',sql); clean=re.sub(r"'(?:''|[^'])*'","''",clean)
bal=0; low=0
for ch in clean:
    if ch=='(': bal+=1
    elif ch==')': bal-=1; low=min(low,bal)
check('Migration SQL parentheses balanced',bal==0 and low>=0)
integration=read('backend/supabase/migrations/20261215200000_v14_cross_role_integration_hardening.sql')
check('Assigned manager/coordinator can retrieve private event location while checkin_only cannot',
      "s.staff_role in ('manager','coordinator')" in integration and 'get_my_event_private_location_v14' in integration)
check('Coordinator operations panel exposes exact location only to lifecycle-capable assignments',
      "widget.role == 'coordinator' && canManageLifecycle" in ui and '_showPrivateLocation(id)' in ui)
failed=[name for name,ok in checks if not ok]
print(f'\nRESULT: {len(checks)-len(failed)}/{len(checks)} coordinator static checks passed')
if failed: sys.exit(1)
