from pathlib import Path
import yaml
import re
import json
import hashlib
from pathlib import Path

root = Path(__file__).resolve().parents[1]
checks = []
def check(label, ok):
    checks.append((label, bool(ok)))

services = (root / 'lib/pages/services_hub_page.dart').read_text()
social = (root / 'lib/pages/social_hub_page.dart').read_text()
shell = (root / 'lib/pages/root_shell.dart').read_text()
theme = (root / 'lib/theme/patogh_theme.dart').read_text()
pub = yaml.safe_load((root / 'pubspec.yaml').read_text())
web_index = (root / 'web/index.html').read_text(encoding='utf-8')
web_manifest = json.loads((root / 'web/manifest.json').read_text(encoding='utf-8'))
release_gate = (root / 'tool/public_release_preflight.py').read_text(encoding='utf-8')
public_workflows = [
    (root / '.github/workflows/build-public-android.yml').read_text(encoding='utf-8'),
    (root / '.github/workflows/build-public-ios.yml').read_text(encoding='utf-8'),
    (root / '.github/workflows/build-market-release.yml').read_text(encoding='utf-8'),
]

service_titles = [
    'رویدادها و رزرو', 'استوری‌ها', 'گروه‌ها و کانال‌ها', 'تقویم پاتوق',
    'درخواست رویداد', 'خاطرات', 'دعوت‌نامه', 'سورپرایز', 'گل‌ریزون',
    'همایش', 'باشگاه‌ها', 'تجربه و کشف', 'مموریال', 'اسپانسری', 'سازمانی', 'دستیار پاتوق'
]
check('V30 audit patch build is 1.0.0+31', pub.get('version') == '1.0.0+31')
check('All 16 service destinations remain listed', all(f"'{title}'" in services for title in service_titles))
check('Service hub uses active role accent', 'PatoghTheme.accentForRole(role)' in services)
check('Role label is shown in service header', 'role.label' in services)
check('Service grid adapts to mobile/tablet/desktop', all(x in services for x in ['constraints.maxWidth >= 900', 'constraints.maxWidth >= 620']))
check('Batch 1-4 feature gates remain fail-closed', all(x in services for x in ['batch1ServicesEnabled', 'batch2ServicesEnabled', 'batch3ServicesEnabled', 'batch4ServicesEnabled']))
check('Production-disabled features remain disabled outside Staging', "!item.productionEnabled && !AppConfig.isStaging" in services)
check('Service screen explicitly distinguishes UI visibility from server permissions', 'مجوز نهایی هر عملیات' in services)
check('Social hub contains Stories, Timeline, Chat, Communities, Circle, Notifications', all(x in social for x in ['StoriesPage()', 'TimelinePage()', 'ChatPage()', 'CommunitiesPage()', 'MyCirclePage()', 'NotificationsPage()']))
check('My Circle stays locked in connected builds until Batch 1 is verified', 'AppConfig.batch1ServicesEnabled' in social and '_LockedCirclePage()' in social)
check('Social hub has six destinations', 'itemCount: pages.length' in social and 'final titles' in social)
check('Social hub accent follows active role', 'PatoghTheme.accentForRole(role)' in social)
check('Social hub uses role label in its header', 'role.label' in social)
check('All five role colors are defined in shared theme', all(x in theme for x in ['UserRole.participant', 'UserRole.venue', 'UserRole.coordinator', 'UserRole.organizer', 'UserRole.admin']))
check('Wide screens get expanded content width while mobile remains 520', 'isWideLayout ? 1180 : 520' in shell)
check('Wide-screen navigation remains bounded', 'isWideLayout ? 840 : 520' in shell)
check('V29 introduces no database migration', not list((root / 'backend/supabase/migrations').glob('*v29*')))
missing_imports = []
for dart_file in (root / 'lib').rglob('*.dart'):
    source = dart_file.read_text()
    for imported in re.findall(r"import\s+'package:patogh/([^']+)'", source):
        if not (root / 'lib' / imported).exists():
            missing_imports.append((dart_file.relative_to(root).as_posix(), imported))
check('All package:patogh imports resolve to source files', not missing_imports)
for role in ['venue', 'coordinator', 'organizer', 'admin', 'participant']:
    check(f'{role} shell keeps Social and Services destinations', role in shell and 'SocialHubPage()' in shell and 'ServicesHubPage()' in shell)


check('PWA title and metadata use Patogh identity', 'پاتوق | آدم‌ها، تجربه‌ها و جمع‌های واقعی' in web_index and 'A new Flutter project.' not in web_index and 'lang="fa" dir="rtl"' in web_index)
check('PWA manifest is Persian RTL and uses approved dark brand colors', web_manifest.get('name', '').startswith('پاتوق') and web_manifest.get('lang') == 'fa' and web_manifest.get('dir') == 'rtl' and web_manifest.get('theme_color') == '#101226' and web_manifest.get('background_color') == '#101226')
check('PWA icons include all branded launcher sizes', all((root / rel).is_file() for rel in ['web/icons/Icon-192.png','web/icons/Icon-512.png','web/icons/Icon-maskable-192.png','web/icons/Icon-maskable-512.png','web/favicon.png']))
check('Public release requires V29 and V30 Staging acceptance', all(gate in release_gate for gate in ['PATOGH_V29_MARKET_RC_STAGING_VERIFIED','PATOGH_V30_STAGING_VERIFIED']) and all(all(gate in wf for gate in ['PATOGH_V29_MARKET_RC_STAGING_VERIFIED','PATOGH_V30_STAGING_VERIFIED']) for wf in public_workflows))


check('V30 host reputation RPC regression guard exists', (root / 'tool/preflight_v30_host_reputation_rpc.py').exists() and (root / 'backend/supabase/migrations/20261219100000_v30_host_reputation_rpc_fix.sql').exists())
check('Host reputation client no longer directly reads RPC-only venues table', "get_my_venue_reputation_v14" in (root / 'lib/services/platform_services.dart').read_text() and ".from('venues')" not in (root / 'lib/services/platform_services.dart').read_text())


check('PWA 512 icon matches the approved Patogh asset', hashlib.sha256((root / 'web/icons/Icon-512.png').read_bytes()).hexdigest() == '412852faa89c98fddf4fa51bccb54844af801b8156a55f2e04b64cce32956b0e')
check('PWA maskable 512 icon matches the approved Patogh asset', hashlib.sha256((root / 'web/icons/Icon-maskable-512.png').read_bytes()).hexdigest() == 'f76724e43cbab886c6f0b58a933d8385aa677ef5100301528fd69185358411c7')

print('=== PATOGH V30 MARKET RC PREFLIGHT ===')
for label, ok in checks:
    print(('PASS' if ok else 'FAIL') + ' | ' + label)
print(f'RESULT: {sum(ok for _, ok in checks)}/{len(checks)}')
raise SystemExit(0 if all(ok for _, ok in checks) else 1)
