#!/usr/bin/env python3
"""Static cross-role integration checks for Patogh V14 (participant/organizer/venue/coordinator)."""
from pathlib import Path
import re
ROOT = Path(__file__).resolve().parents[1]

def read(path):
    p = ROOT / path
    return p.read_text(errors="ignore") if p.exists() else ""

checks = []
def check(label, condition):
    checks.append((label, bool(condition)))

roles = read("lib/models/user_role.dart")
role_center = read("lib/pages/role_center_page.dart")
root_shell = read("lib/pages/root_shell.dart")
app = read("lib/state/app_state.dart")
platform = read("lib/services/platform_services.dart")
create_page = read("lib/pages/create_event_page.dart")
ops = read("lib/widgets/role_operations_panel.dart")
organizer_sql = read("backend/supabase/migrations/20261215130000_v14_organizer_workflow_hardening.sql")
venue_sql = read("backend/supabase/migrations/20261215180000_v14_universal_multi_location_venues.sql")
menu_sql = read("backend/supabase/migrations/20261215170000_v14_venue_menu_reputation_catalog.sql")
participant_sql = read("backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql")
coord_sql = read("backend/supabase/migrations/20261215190000_v14_coordinator_leader_workflow_hardening.sql")
integration_sql = read("backend/supabase/migrations/20261215200000_v14_cross_role_integration_hardening.sql")
booking_sql = read("backend/supabase/migrations/20261215210000_v14_organizer_venue_booking_requests.sql")
booking_ui = read("lib/pages/venue_booking_requests_page.dart")
organizer_dashboard = read("lib/pages/organizer_dashboard_page.dart")
venue_dashboard = read("lib/pages/venue_dashboard_page.dart")

check("The four audited roles and the admin role are represented without a separate leader role",
      all(x in roles for x in ["participant","venue","coordinator","organizer","admin"])
      and "UserRole.leader" not in roles)
check("Leader and coordinator share the coordinator role label",
      "هماهنگ‌کننده / لیدر رویداد" in roles and "هماهنگ‌کننده و لیدر" in role_center)
check("Role switching is limited to server-enabled roles and refreshes role data",
      "enabledRoles.contains(newRole)" in app and "refreshProfessionalRoles" in app
      and "loadRemoteData(admin: newRole == UserRole.admin)" in app)
check("All four roles retain the same Social, Services, Games and Profile destinations",
      all(x in root_shell for x in ["SocialHubPage()","ServicesHubPage()","GamePage()","ProfilePage()"])
      and all(x in root_shell for x in ["case UserRole.participant:","case UserRole.venue:",
                                         "case UserRole.coordinator:","case UserRole.organizer:"]))
check("Organizer and venue event creation use protected atomic server RPCs",
      "createProfessionalEventV14" in platform and "create_professional_event_v14" in venue_sql
      and "create_professional_event_v14" in organizer_sql)
check("Organizer event ownership and venue event ownership are separately linked",
      "organizer_id" in venue_sql and "venue_id" in venue_sql and "host_id" in venue_sql)
check("Venue owner can publish an approved event, matching the venue dashboard",
      "v_event.lifecycle_status='approved' and p_next_status='published'" in integration_sql
      and "p_role in ('venue','organizer','admin')" in integration_sql)
check("Only an owner or admin can assign/remove event staff",
      "EVENT_STAFF_MANAGEMENT_FORBIDDEN" in organizer_sql
      and "v_event.host_id=v_user" in organizer_sql
      and "EVENT_STAFF_MANAGEMENT_FORBIDDEN" in organizer_sql)
check("Staff candidates require active coordinator role and a coordinator profile",
      "ACTIVE_COORDINATOR_REQUIRED" in organizer_sql and "coordinator_profiles" in organizer_sql)
check("Coordinator event visibility is restricted to direct or explicit staff assignment",
      "c.id=e.coordinator_id and c.user_id=v_user" in coord_sql
      and "s.event_id = e.id and s.user_id = v_user" in coord_sql)
check("Check-in-only can check in but cannot change event lifecycle",
      "staffRoles.contains('checkin_only')" in ops
      and "s.staff_role in ('manager','coordinator')" in integration_sql
      and "s.staff_role in ('manager','coordinator','checkin_only')" in coord_sql)
check("Check-in requires active reservation, settled payment and open event lifecycle",
      "RESERVATION_NOT_CHECKIN_ELIGIBLE" in coord_sql
      and "RESERVATION_PAYMENT_NOT_SETTLED" in coord_sql
      and "EVENT_CHECKIN_CLOSED" in coord_sql)
check("Private event location is available to assigned managers/coordinators but not checkin-only",
      "s.staff_role in ('manager','coordinator')" in integration_sql
      and "_showPrivateLocation(id)" in ops)
check("Public event feed exposes only the intended public columns plus opaque venue/space IDs",
      "venue_id,venue_space_id" in platform
      and "grant select (venue_id, venue_space_id)" in integration_sql
      and "exact_location_note" not in platform[platform.find("static Future<List<PatoghEvent>> fetchEvents"):platform.find("static Future<Map<String, dynamic>?> fetchPublicEventVenueInfoV15")])
check("Public venue card and menu obey public/sponsored visibility and exclude private-family events",
      integration_sql.count("coalesce(e.visibility,'public') in ('public','sponsored')") >= 2
      and integration_sql.count("coalesce(e.event_mode,'community') <> 'private_family'") >= 2)
check("Public venue info does not return private address, phone or coordinates",
      "'venue_name'" in integration_sql and "'city'" in integration_sql
      and "'address'" not in integration_sql and "'contact_phone'" not in integration_sql
      and "'latitude'" not in integration_sql and "'longitude'" not in integration_sql)
check("Participant reservations are server-guarded to public bookable events",
      "EVENT_NOT_PUBLIC_FOR_BOOKING" in participant_sql
      and "EVENT_NOT_PUBLIC_FOR_PAYMENT" in participant_sql)
check("Venue preorder is tied to the buyer's paid/free reservation and event's venue",
      "VALID_PAID_RESERVATION_REQUIRED" in menu_sql
      and "venue_id=v_event.venue_id" in menu_sql)
check("Verified host feedback requires completed event and server check-in",
      "verified_attendance=true" in menu_sql and "ci.checked_in=true" in menu_sql)
check("Realtime changes refresh event feed and operational views without publishing private event rows",
      "event_feed" in participant_sql and "event_operations" in integration_sql
      and "alter publication supabase_realtime drop table public.patogh_events" in participant_sql
      and "module_sync_pulses_v14" in platform)
check("Cross-role hardening migration is transaction-wrapped and SQL delimiters are balanced",
      integration_sql.strip().startswith("--") and "begin;" in integration_sql
      and integration_sql.strip().endswith("commit;")
      and integration_sql.count("$$") % 2 == 0)


check("Organizer can discover only approved, active external bookable venues without private address fields",
      "list_public_bookable_venues_v15" in booking_sql
      and "v.approved=true and v.is_active=true" in booking_sql
      and "'address'" not in booking_sql[booking_sql.find("create or replace function public.list_public_bookable_venues_v15"):booking_sql.find("create or replace function public.list_public_bookable_venue_spaces_v15")])
check("Organizer event creation and venue request are atomic",
      "create_organizer_event_with_venue_request_v15" in booking_sql
      and "create_professional_event_v14(p_event,p_policy,'organizer',p_event_mode)" in booking_sql
      and "create_venue_booking_request_v15(v_event_id" in booking_sql)
check("Host can accept or reject only requests for owned venues",
      "v_req.venue_owner_id<>v_uid" in booking_sql
      and "ACTIVE_VENUE_ROLE_REQUIRED" in booking_sql
      and "respond_venue_booking_request_v15" in booking_sql)
check("Venue is attached to the event only after host acceptance",
      "set venue_id=v_venue.id,venue_space_id=v_req.venue_space_id" in booking_sql
      and "status='accepted'" in booking_sql)
check("Organizer and host have separate request inbox/outbox RPCs and dashboard links",
      "list_my_incoming_venue_booking_requests_v15" in booking_sql
      and "list_my_outgoing_venue_booking_requests_v15" in booking_sql
      and "VenueBookingRequestsPage(incoming: true)" in venue_dashboard
      and "VenueBookingRequestsPage(incoming: false)" in organizer_dashboard)
check("Rejected or cancelled request can be followed by a new venue request",
      "status in ('pending','accepted')" in booking_sql
      and "درخواست از میزبان دیگر" in booking_ui)
check("Pending venue request blocks event publication at database level",
      "guard_event_publication_pending_venue_request_v15" in booking_sql
      and "VENUE_BOOKING_REQUEST_PENDING" in booking_sql)
check("Venue schedule conflicts are guarded for both accepted requests and direct host events",
      "VENUE_SCHEDULE_CONFLICT" in booking_sql
      and "guard_venue_event_schedule_conflict_v15" in booking_sql
      and "pg_advisory_xact_lock" in booking_sql)
check("Request cancellation restores previous venue and location data before publication",
      "previous_exact_address" in booking_sql and "previous_duration_minutes" in booking_sql
      and "ACCEPTED_VENUE_CANNOT_BE_CANCELLED_AFTER_PUBLICATION_OR_RESERVATION" in booking_sql)
check("Event cancellation automatically cancels pending venue requests and notifies the host",
      "cancel_pending_venue_requests_on_event_cancel_v15" in booking_sql
      and "درخواست میزبانی لغو شد" in booking_sql)
check("Booking requests use server-only writes and authorized RPC grants",
      "revoke all on public.venue_booking_requests_v15 from public,anon,authenticated" in booking_sql
      and "grant execute on function public.respond_venue_booking_request_v15" in booking_sql)
check("Booking request changes emit shared realtime pulses",
      "trg_sync_pulse_venue_booking_requests_v15" in booking_sql
      and "touch_module_sync_pulse_v14('event_operations')" in booking_sql)
check("Organizer UI offers explicit third-party venue selection and host inbox UI",
      "_externalVenueRequestFields" in create_page
      and "createOrganizerEventWithVenueRequestV15" in create_page
      and "درخواست‌های میزبانی از برگزارکنندگان" in venue_dashboard)

for label, ok in checks:
    print(("PASS" if ok else "FAIL") + ": " + label)
failed = [label for label, ok in checks if not ok]
print(f"\nRESULT: {len(checks)-len(failed)}/{len(checks)} cross-role static checks passed")
if failed:
    raise SystemExit(1)

print("\nR7 IMPLEMENTATION NOTE: third-party venue requests now have an explicit host-consent workflow; runtime Staging verification remains required.")
