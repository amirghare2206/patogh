from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
checks = []

def read(path):
    return (ROOT / path).read_text(encoding='utf-8')

def check(name, ok):
    checks.append((name, bool(ok)))
    print(('PASS' if ok else 'FAIL') + ': ' + name)

migration_path = 'backend/supabase/migrations/20261215180000_v14_universal_multi_location_venues.sql'
sql = read(migration_path)
locations = read('lib/pages/venue_locations_page.dart')
spaces = read('lib/pages/venue_spaces_page.dart')
create_event = read('lib/pages/create_event_page.dart')
menu_page = read('lib/pages/venue_menu_page.dart')
reputation = read('lib/pages/venue_reputation_page.dart')
public_profile = read('lib/pages/professional_public_profile_page.dart')
event_detail = read('lib/pages/event_detail_page.dart')
event_model = read('lib/models/patogh_event.dart')
profile_edit = read('lib/pages/venue_profile_edit_page.dart')
dashboard = read('lib/pages/venue_dashboard_page.dart')
types_page = read('lib/pages/venue_types_page.dart')
services = read('lib/services/platform_services.dart')

check('Universal venue migration is present and transaction wrapped', sql.strip().startswith('--') and 'begin;' in sql and sql.strip().endswith('commit;'))
check('Business/brand layer supports multiple businesses per host', 'create table if not exists public.venue_businesses' in sql and 'venue_businesses_owner_name_active_v15' in sql)
check('Existing venue rows are preserved and linked to business groups', 'update public.venues v set business_id=pb.id' in sql and 'on delete set null' in sql)
check('Venue locations have primary, active, custom type and capability fields', all(x in sql for x in ['custom_type_label','is_primary','is_active','capabilities jsonb','booking_mode']))
check('Bookable subspaces support capacity, equipment and amenities', 'create table if not exists public.venue_spaces' in sql and all(x in sql for x in ['capacity_min','capacity_max','equipment jsonb','amenities text[]']))
check('Event schema supports a selected venue space', 'add column if not exists venue_space_id uuid' in sql)
check('Venue type catalog is data-driven and includes common and custom categories', all(x in sql for x in ["'cinema'","'restaurant'","'cafe'","'gallery'","'museum'","'other'"]))
check('Venue types carry JSON capabilities rather than an enum-only design', 'add column if not exists capabilities jsonb' in sql and 'capabilities=excluded.capabilities' in sql)
check('Legacy host locations receive category defaults and explicit custom labels', "venue_type_id='other'" in sql and 'نیازمند تعیین نوع' in sql)
check('Location-level capability values are stored as overrides against category defaults', 'capabilityOverrides' in locations and 'capabilities: capabilityOverrides' in locations)
check('Custom host type can be stored without requiring a catalog row', 'VENUE_TYPE_OR_CUSTOM_LABEL_REQUIRED' in sql and 'custom_type_label' in sql)
check('Old single-location sync no longer disables secondary locations', 'where owner_id=p_user_id and is_primary=true and is_active=true' in sql and 'owner_id <> p_user_id' not in sql)
check('Host can list and create/update multiple owned locations', 'list_my_venue_locations_v15' in sql and 'save_my_venue_location_v15' in sql and 'ACTIVE_VENUE_ROLE_REQUIRED' in sql)
check('Host can archive a location only when it has no active events', 'archive_my_venue_location_v15' in sql and 'VENUE_HAS_ACTIVE_EVENTS' in sql)
check('Host can manage independent spaces within an owned location', all(x in sql for x in ['list_my_venue_spaces_v15','save_my_venue_space_v15','archive_my_venue_space_v15']))
check('Space capacity is enforced at event creation', 'EVENT_CAPACITY_EXCEEDS_SPACE_CAPACITY' in sql and 'EVENT_CAPACITY_EXCEEDS_VENUE_CAPACITY' in sql)
check('Event creation requires explicit venue selection when multiple locations exist', 'VENUE_SELECTION_REQUIRED' in sql and "p_event->>'venue_id'" in sql)
check('Event creation checks venue ownership, approval and active status', "where v.id=(p_event->>'venue_id')::uuid and v.owner_id=v_user" in sql and 'v.approved=true and v.is_active=true' in sql)
check('Event idempotency compares both venue and space identifiers', 'v_existing.venue_id is distinct from v_venue_id' in sql and 'v_existing.venue_space_id is distinct from v_venue_space_id' in sql)
check('Menu management is scoped to selected location and capability', 'list_my_venue_menu_v15' in sql and 'save_my_venue_menu_item_v15' in sql and 'VENUE_MENU_NOT_SUPPORTED' in sql)
public_profile_sql = sql[sql.rfind('create or replace function public.get_public_professional_profile_v14('):]
check('Public profile exposes multiple locations without exact addresses or contact phones', "'locations', coalesce" in public_profile_sql and "'address',v.address" not in public_profile_sql and "'contact_phone',v.contact_phone" not in public_profile_sql)
check('Public profile includes public location spaces and capabilities', "'spaces',(select coalesce(jsonb_agg" in sql and "'capabilities',coalesce(t.capabilities" in sql)
check('Public event detail can retrieve the selected venue and space without private address fields', 'get_public_event_venue_info_v15' in sql and "'venue_name',v.name" in sql and "'space_name',s.name" in sql and "'address',v.address" not in sql)
check('Location manager supports custom types and per-location capabilities', 'customTypeLabel' in locations and 'p_custom_type_label' in services and 'capabilities: capabilityOverrides' in locations and 'قابلیت‌های همین مکان' in locations)
check('Location manager supports business names and multiple branches', 'businessName: business.text.trim()' in locations and 'required String businessName' in services and 'نام کسب‌وکار / برند' in locations)
check('Space manager is reachable from location cards', 'VenueSpacesPage' in locations and 'fetchMyVenueSpacesV15' in spaces)
check('Host dashboard exposes business/location/space management', 'VenueLocationsPage' in dashboard and 'مدیریت کسب‌وکارها، مکان‌ها و سالن‌ها' in dashboard)
check('Event creation loads locations and submits venue_id and venue_space_id', '_loadVenueChoices' in create_event
      and 'createVenueEventWithDurationV15' in create_event
      and 'venueId: _selectedVenueId!' in create_event
      and 'venueSpaceId: _selectedVenueSpaceId' in create_event)
check('Public event list and model retain venue and space identifiers', 'venue_id,venue_space_id' in services and "map['venue_id']" in event_model and "map['venue_space_id']" in event_model)
check('Event detail renders the selected venue and space', '_loadVenueInfo' in event_detail and 'مکان میزبان' in event_detail and 'سالن / فضای انتخاب‌شده' in event_detail)
check('Event creation filters out locations that cannot host Patoq bookings', "caps['event_booking'] != false" in create_event and "v['booking_mode'] != 'none'" in create_event)
check('Menu page selects among multiple venues and keeps non-menu order queues visible', '_venues = venues' in menu_page and 'fetchMyVenueOrdersV15' in menu_page and '_selectedVenueSupportsMenu' in menu_page)
check('Reputation page selects the venue whose reviews are being viewed', 'fetchMyVenueLocationsV15' in reputation and 'DropdownButtonFormField<String>' in reputation)
check('Public host profile renders the location list', "data['locations']" in public_profile and 'مکان‌ها و شعبه‌های میزبان' in public_profile)
check('Venue type admin can configure default capabilities', 'capabilities: capabilities' in types_page and 'capabilityLabels' in types_page)
check('Legacy host profile is clearly identified as the primary/base profile', 'پروفایل پایه میزبان' in profile_edit)
check('Current reservation/payment boundary is disclosed in the UI', 'فروش بلیت پولی' in locations and 'انتخاب صندلی' in locations)
check('New RPCs are owner-scoped and execution grants are explicit', 'revoke all on function public.save_my_venue_location_v15' in sql and 'grant execute on function public.save_my_venue_location_v15' in sql)
check('Realtime pulses cover businesses, locations and spaces', all(x in sql for x in ['trg_sync_pulse_venue_businesses_v15','trg_sync_pulse_venues_v15','trg_sync_pulse_venue_spaces_v15']))

# SQL lexical checks: dollar quoting and parentheses after removing comments and string literals.
clean = re.sub(r'--[^\n]*', '', sql)
clean = re.sub(r"'(?:''|[^'])*'", "''", clean)
balance = 0
minimum = 0
for ch in clean:
    if ch == '(':
        balance += 1
    elif ch == ')':
        balance -= 1
        minimum = min(minimum, balance)
check('Universal venue SQL has balanced dollar quotes', sql.count('$$') % 2 == 0 and sql.count('$$') >= 20)
check('Universal venue SQL has balanced parentheses', balance == 0 and minimum >= 0)

# Lightweight delimiter checks on changed Dart files; compiler/build is still required in Staging.
def balanced_dart(source):
    stack = []
    i = 0
    quote = None
    raw = False
    line_comment = False
    block_comment = False
    while i < len(source):
        c = source[i]
        n = source[i+1] if i+1 < len(source) else ''
        if line_comment:
            if c == '\n': line_comment = False
            i += 1; continue
        if block_comment:
            if c == '*' and n == '/': block_comment = False; i += 2; continue
            i += 1; continue
        if quote:
            if c == '\\': i += 2; continue
            if c == quote:
                if n == quote and quote in ('"', "'"):
                    i += 2; continue
                quote = None; raw = False
            i += 1; continue
        if c == '/' and n == '/': line_comment = True; i += 2; continue
        if c == '/' and n == '*': block_comment = True; i += 2; continue
        if c in ('r','R') and n in ('"', "'"):
            quote = n; raw = True; i += 2; continue
        if c in ('"', "'"):
            quote = c; i += 1; continue
        if c in '([{': stack.append(c)
        elif c in ')]}':
            if not stack: return False
            opening = stack.pop()
            if (opening,c) not in [('(',')'),('[',']'),('{','}')]: return False
        i += 1
    return not stack and quote is None and not block_comment

for path in [
    'lib/pages/venue_locations_page.dart',
    'lib/pages/venue_spaces_page.dart',
    'lib/pages/create_event_page.dart',
    'lib/pages/venue_menu_page.dart',
    'lib/pages/venue_reputation_page.dart',
    'lib/pages/venue_types_page.dart',
    'lib/pages/professional_public_profile_page.dart',
    'lib/pages/venue_dashboard_page.dart',
    'lib/pages/event_detail_page.dart',
    'lib/models/patogh_event.dart',
    'lib/services/platform_services.dart',
]:
    check(f'Dart delimiters balanced: {path}', balanced_dart(read(path)))

failed = [name for name, ok in checks if not ok]
print(f'\nRESULT: {len(checks)-len(failed)}/{len(checks)} universal venue static checks passed')
if failed:
    raise SystemExit(1)
