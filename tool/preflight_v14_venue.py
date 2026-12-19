#!/usr/bin/env python3
"""Static acceptance checks for the venue/host role audit patch."""
from pathlib import Path
import re
ROOT = Path(__file__).resolve().parents[1]
checks = []
def read(path):
    p = ROOT / path
    return p.read_text(errors="ignore") if p.exists() else ""
def check(label, ok):
    checks.append((label, bool(ok)))

migration = read("backend/supabase/migrations/20261215150000_v14_venue_host_audit_hardening.sql")
panel = read("lib/widgets/role_operations_panel.dart")
dashboard = read("lib/pages/venue_dashboard_page.dart")
organizer_migration = read("backend/supabase/migrations/20261215130000_v14_organizer_workflow_hardening.sql")
participant_migration = read("backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql")
create_page = read("lib/pages/create_event_page.dart")
root_shell = read("lib/pages/root_shell.dart")

check("Host audit migration exists", bool(migration))
check("Migration follows organizer audit migration", (ROOT / "backend/supabase/migrations/20261215130000_v14_organizer_workflow_hardening.sql").exists())
check("Migration has explicit transaction boundaries", "\nbegin;" in migration and migration.strip().endswith("commit;"))
check("Migration dollar quotes are balanced", migration.count("$$") % 2 == 0)
lexical = re.sub(r"--[^\n]*", "", migration)
lexical = re.sub(r"'(?:''|[^'])*'", "''", lexical)
check("Migration parentheses are balanced", lexical.count("(") == lexical.count(")"))
check("SECURITY DEFINER functions fix search_path", all("set search_path = pg_catalog, public" in b for b in re.findall(r"create or replace function.*?as \$\$.*?\$\$;", migration, re.S | re.I)))

check("Rejected event fetch accepts active venue and organizer roles", "role in ('organizer','venue')" in migration and "ACTIVE_PROFESSIONAL_ROLE_REQUIRED" in migration)
check("Rejected event fetch is owner-scoped for venue_id and host_id", "e.host_id=v_user" in migration and "v.id=e.venue_id and v.owner_id=v_user" in migration)
check("Rejected event resubmission accepts active venue and organizer roles", migration.count("role in ('organizer','venue')") >= 2)
check("Rejected event resubmission checks approved venue ownership", "v.id=e.venue_id and v.owner_id=v_user and v.approved=true" in migration)
check("Rejected event resubmission retains capacity protection", "CAPACITY_BELOW_EXISTING_RESERVATIONS" in migration)
check("Rejected event resubmission preserves atomic event/policy/conference updates", "on conflict(event_id) do update" in migration and "conference_ticket_tiers" in migration)
check("Draft to submitted lifecycle transition permits active venue role", "p_role in ('venue','organizer','admin')" in migration)
check("Existing check-in payment guard remains in predecessor migration", "RESERVATION_PAYMENT_NOT_SETTLED" in participant_migration)
check("Venue rejected events expose edit/resubmit action", "widget.role == 'organizer' || widget.role == 'venue'" in panel and "status == 'rejected'" in panel)
check("Venue dashboard exposes server-backed B2B/sponsorship shortcuts behind Batch 3", "AppConfig.batch3ServicesEnabled" in dashboard and "EnterprisePage()" in dashboard and "SponsorshipPage()" in dashboard)
check("Venue dashboard exposes conference and club shortcuts behind Batch 3", "ConferenceCenterPage()" in dashboard and "MembershipClubsPage()" in dashboard)
check("Demo-only menu/reputation/type tools are not presented as live Supabase features", "if (!AppConfig.useSupabase)" in dashboard and "منوی میزبان" not in dashboard)
check("Venue profile public page and event operations remain accessible", "ProfessionalPublicProfilePage(" in dashboard and "RoleOperationsPanel(" in dashboard)
check("Venue role retains shared Social, Services, Games and Profile navigation", "case UserRole.venue:" in root_shell and all(x in root_shell for x in ["SocialHubPage()", "ServicesHubPage()", "GamePage()", "ProfilePage()"]))
check("Create event form still routes create/resubmit through protected RPCs", "createProfessionalEventV14" in create_page and "resubmitRejectedOrganizerEventV14" in create_page)


profile_migration = read("backend/supabase/migrations/20261215160000_v14_venue_profile_management.sql")
profile_page = read("lib/pages/venue_profile_edit_page.dart")
platform = read("lib/services/platform_services.dart")
check("Venue profile management migration exists with transaction boundaries",
      bool(profile_migration) and "begin;" in profile_migration and profile_migration.strip().endswith("commit;"))
check("Venue profile RPCs require authenticated active venue role",
      "ACTIVE_VENUE_ROLE_REQUIRED" in profile_migration and "auth.uid()" in profile_migration)
check("Venue profile update validates fields and list payloads",
      all(x in profile_migration for x in ["INVALID_VENUE_NAME","INVALID_VENUE_ADDRESS","INVALID_VENUE_LIST_FIELDS","INVALID_VENUE_CAPACITY"]))
check("Venue profile changes synchronize the provider entity",
      "sync_venue_entity_from_profile_v14" in profile_migration and "ensure_venue_entity_v14" in profile_migration)
check("Venue role activation/deactivation synchronizes provider approval",
      "sync_venue_entity_from_role_v14" in profile_migration and "approved=false" in profile_migration)
check("Venue profile editor uses server RPCs, not AppState demo data",
      "fetchMyVenueProfileV14" in profile_page and "updateMyVenueProfileV14" in profile_page)
check("Venue dashboard exposes profile editor only in Supabase mode",
      "VenueProfileEditPage()" in dashboard and "if (AppConfig.useSupabase)" in dashboard)
check("Private address and contact phone remain excluded from public profile allow-list",
      "'address'" not in read("backend/supabase/migrations/20261212150000_v14_public_professional_profiles.sql").split("elsif p_role = 'coordinator'")[0]
      and "'contact_phone'" not in read("backend/supabase/migrations/20261212150000_v14_public_professional_profiles.sql").split("elsif p_role = 'coordinator'")[0])


venue_module = read("backend/supabase/migrations/20261215170000_v14_venue_menu_reputation_catalog.sql")
booking_page = read("lib/pages/booking_builder_page.dart")
menu_page = read("lib/pages/venue_menu_page.dart")
feedback_page = read("lib/pages/post_event_feedback_page.dart")
types_page = read("lib/pages/venue_types_page.dart")
reputation_page = read("lib/pages/venue_reputation_page.dart")
service_layer = read("lib/services/platform_services.dart")
payment_page = read("lib/pages/payment_page.dart")
check("Venue menu and preorder migration is transaction-wrapped",
      venue_module.strip().startswith("--") and "begin;" in venue_module and venue_module.strip().endswith("commit;"))
check("Venue menu writes are owner-scoped and validated through RPC",
      "save_my_venue_menu_item_v14" in venue_module and "MENU_ITEM_NOT_FOUND_OR_FORBIDDEN" in venue_module)
check("Public event menu only exposes active, available items for published events",
      "list_public_event_venue_menu_v14" in venue_module and "m.active=true" in venue_module)
check("Preorders require an owned paid/zero-cost reservation and event-matched menu items",
      "VALID_PAID_RESERVATION_REQUIRED" in venue_module and "venue_id=v_event.venue_id" in venue_module)
check("Preorder stock is locked, decremented atomically, and restored on cancellation",
      "for update" in venue_module.lower() and "stock_limit=stock_limit-v_qty" in venue_module and "stock_limit=m.stock_limit+i.quantity" in venue_module)
check("Cash-at-venue payment requires explicit host confirmation; online menu payment is blocked",
      "confirm_my_venue_order_cash_payment_v14" in venue_module and "ONLINE_MENU_PAYMENT_NOT_CONFIGURED" in venue_module)
check("Venue order status changes require paid status",
      "o.payment_status='paid'" in venue_module)
check("Venue-specific reviews require completed event and verified check-in",
      "upsert_verified_venue_feedback_v14" in venue_module and "ci.checked_in=true" in venue_module)
check("Venue reputation is calculated only from verified venue feedback",
      "get_venue_reputation_v14" in venue_module and "f.verified_attendance=true" in venue_module)
check("Booking flow loads real venue menu and creates reservation-linked preorders",
      "fetchPublicEventVenueMenuV14" in booking_page and "createEventPreorderV14" in service_layer and "_createRemotePreorder" in booking_page)
check("Payment success callback is the point that triggers paid-reservation preorder creation",
      "onPaid" in payment_page and "widget.onPaid?.call()" in payment_page)
check("Host menu dashboard reads server menu and orders, not demo AppState",
      "_RemoteVenueMenuPage" in menu_page and "fetchMyVenueOrdersV15" in menu_page and "fetchMyVenueMenuV15" in menu_page)
check("Verified venue feedback is submitted atomically with event feedback when a venue exists",
      "submitEventFeedbackBundleV25" in feedback_page and "امتیاز فضای میزبان" in feedback_page and
      "_selectedHasVenue" in feedback_page)
check("Venue types catalog is server-backed and admin edit controls are role-gated",
      "fetchVenueTypesV14" in types_page and "_canManage" in types_page and "saveVenueTypeV14" in service_layer)
check("Host reputation page displays verified aggregate from the server",
      "VenueReputationPage" in reputation_page and "fetchMyVenueReputationV14" in service_layer)


check("Cash collection is auditable with confirmer and timestamp",
      "payment_confirmed_by" in venue_module and "payment_confirmed_at" in venue_module)
check("Venue profile business type is mapped to the active shared catalog",
      "sync_venue_catalog_type_v14" in venue_module and "venue_type_id=v_type_id" in venue_module)
check("Buyer checkout displays menu separately from online seat payment",
      "پرداخت نقدی در محل" in booking_page and "onPaid" in booking_page)


check("Menu, order, feedback and catalog changes emit shared realtime pulses",
      all(x in venue_module for x in ["trg_sync_pulse_venue_menu_v14","trg_sync_pulse_event_orders_v14","trg_sync_pulse_venue_feedback_v14","trg_sync_pulse_venue_types_v14"]))


check("Venue workflow migration SQL dollar delimiters are balanced",
      venue_module.count("$$") % 2 == 0 and venue_module.count("$$") >= 10)
check("Venue Staging test plan exists and covers three roles",
      "docs/V14_VENUE_STAGING_TEST_PLAN_FA.md" in [str(p.relative_to(ROOT)) for p in ROOT.rglob("*.md")]
      and all(x in read("docs/V14_VENUE_STAGING_TEST_PLAN_FA.md") for x in ["حساب A","حساب B","حساب C"]))

integration = read("backend/supabase/migrations/20261215200000_v14_cross_role_integration_hardening.sql")
check("Venue owner can publish an approved event, matching the dashboard action",
      "v_event.lifecycle_status='approved' and p_next_status='published'" in integration
      and "p_role in ('venue','organizer','admin')" in integration)
failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("PASS" if ok else "FAIL") + ": " + name)
print(f"\nRESULT: {len(checks)-len(failed)}/{len(checks)} venue/host static checks passed")
if failed:
    raise SystemExit(1)
