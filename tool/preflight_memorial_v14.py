#!/usr/bin/env python3
from pathlib import Path
import re, sys
root = Path(__file__).resolve().parents[1]
checks = []
def check(name, ok):
    checks.append((name, bool(ok)))
    print(('PASS' if ok else 'FAIL') + ': ' + name)

migration = root/'backend/supabase/migrations/20261213130000_v14_memorial_core.sql'
sql = migration.read_text() if migration.exists() else ''
check('memorial migration exists', migration.exists())
check('memorial migration transaction boundaries', re.sub(r'^--.*$', '', sql, flags=re.M).lstrip().startswith('begin;') and sql.rstrip().endswith('commit;'))
for table in ['memorials_v14','memorial_members_v14','memorial_messages_v14']:
    check(f'RLS enabled for {table}', f'alter table public.{table} enable row level security' in sql)
    check(f'direct table grants revoked for {table}', table in sql and 'revoke all on public.memorials_v14,public.memorial_members_v14,public.memorial_messages_v14' in sql)
for fn in ['create_memorial_v14','list_memorials_v14','add_memorial_message_v14','list_memorial_messages_v14','review_memorial_v14']:
    check(f'RPC defined: {fn}', f'function public.{fn}(' in sql)
    check(f'RPC authenticated grant: {fn}', bool(re.search(r'grant execute on function public\.'+fn+r'\([^;]*?\) to authenticated;',sql,re.S)))
services=(root/'lib/services/platform_services.dart').read_text()
for method in ['fetchMemorialsV14','createMemorialV14','fetchMemorialMessagesV14','addMemorialMessageV14']:
    check(f'Dart service method: {method}', f'{method}(' in services)
state=(root/'lib/state/v11_state.dart').read_text()
check('V11 state loads memorials from server', 'PlatformServices.fetchMemorialsV14()' in state)
check('V11 state creates memorials via RPC', 'PlatformServices.createMemorialV14(' in state)
check('V11 state adds messages via RPC', 'PlatformServices.addMemorialMessageV14(' in state)
page=(root/'lib/pages/memorial_center_page.dart').read_text()
check('memorial anniversary button opens event creation', 'initialTitle: \'مراسم سالگرد' in page)
check('memorial page loads remote records', 'v11State.loadMemorials()' in page)
create=(root/'lib/pages/create_event_page.dart').read_text()
check('event form supports prefilled title and description', 'initialTitle' in create and 'initialDescription' in create)
print(f'\n{sum(ok for _,ok in checks)}/{len(checks)} memorial checks passed')
sys.exit(0 if all(ok for _,ok in checks) else 1)
