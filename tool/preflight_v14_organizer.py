#!/usr/bin/env python3
"""Static acceptance checks for the organizer workflow in Patogh V14."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def read(rel):
    path = ROOT / rel
    return path.read_text(errors="ignore") if path.exists() else ""

def check(label, condition):
    checks.append((label, bool(condition)))

migration_path = "backend/supabase/migrations/20261215130000_v14_organizer_workflow_hardening.sql"
migration = read(migration_path)
services = read("lib/services/platform_services.dart")
create_page = read("lib/pages/create_event_page.dart")
role_panel = read("lib/widgets/role_operations_panel.dart")
organizer_dashboard = read("lib/pages/organizer_dashboard_page.dart")
staff_widget = read("lib/widgets/event_staff_manager_button.dart")
role_model = read("lib/models/user_role.dart")

check("Organizer workflow migration exists", bool(migration))
check("Organizer workflow migration is ordered after participant patch", (ROOT / migration_path).exists() and (ROOT / "backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql").exists())
check("Migration has transaction boundaries", migration.lstrip().startswith("--") and "\nbegin;" in migration and migration.strip().endswith("commit;"))
check("Migration dollar quotes are balanced", migration.count("$$") % 2 == 0)
lexical = re.sub(r"--[^\n]*", "", migration)
lexical = re.sub(r"'(?:''|[^'])*'", "''", lexical)
check("Migration parentheses are balanced", lexical.count("(") == lexical.count(")"))
check("Every SECURITY DEFINER function fixes search_path", all("set search_path = pg_catalog, public" in block for block in re.findall(r"create or replace function.*?as \$\$.*?\$\$;", migration, re.S | re.I)))

check("Approved organizer role creates/updates legacy provider entity", "ensure_organizer_entity_v14" in migration and "insert into public.organizers(owner_id,name,description,approved)" in migration)
check("Existing active organizer profiles are backfilled", "join public.organizer_profiles op on op.user_id=ur.user_id" in migration and "perform public.ensure_organizer_entity_v14(v_user_id)" in migration)
check("Organizer profile edits synchronize the provider entity", "trg_sync_organizer_entity_profile_v14" in migration and "sync_organizer_entity_from_profile_v14" in migration)
check("Organizer role revocation disables provider eligibility without deleting historical rows", "update public.organizers set approved=false where owner_id=new.user_id" in migration)
check("Legacy events are linked to the organizer entity", "set organizer_id=(" in migration and "o.owner_id=e.host_id" in migration)

check("Professional event creation uses one atomic server RPC", "create_professional_event_v14" in migration and "createProfessionalEventV14" in services)
check("Organizer event is linked to organizer_id", "v_organizer_id := public.ensure_organizer_entity_v14(v_user)" in migration and "id,host_id,organizer_id,venue_id" in migration)
check("Event policy is created in the same transaction as the event", "insert into public.event_policies_v14" in migration and "create_professional_event_v14" in migration)
check("Conference details and free ticket are created atomically", "insert into public.conference_details" in migration and "insert into public.conference_ticket_tiers" in migration)
check("New events are submitted for moderation, not published directly", "false,'submitted','pending',v_event_mode" in migration)
check("Admin moderation notifications are created on event submission", "رویداد جدید برای بررسی" in migration)
check("Rejected organizer event fetch is owner- and role-scoped", "get_rejected_organizer_event_for_edit_v14" in migration and "ACTIVE_ORGANIZER_ROLE_REQUIRED" in migration and "EVENT_NOT_REJECTED" in migration)
check("Rejected event resubmission updates event and policy atomically", "resubmit_rejected_organizer_event_v14" in migration and "on conflict(event_id) do update" in migration and "lifecycle_status='submitted'" in migration)
check("Resubmission cannot reduce capacity below existing confirmed reservations", "CAPACITY_BELOW_EXISTING_RESERVATIONS" in migration)
check("Client event form uses atomic create and resubmit RPCs", "createProfessionalEventV14" in create_page and "resubmitRejectedOrganizerEventV14" in create_page)
check("Client no longer chains separate conference/policy/lifecycle writes on creation", "configureConferenceEventV14(id)" not in create_page and "transitionEventLifecycleV14(" not in create_page)
check("Rejected event form loads original values from server", "fetchRejectedOrganizerEventForEditV14" in create_page and "editEventId" in create_page)
check("Organizer operations panel offers correction/resubmission for rejected events", "status == 'rejected'" in role_panel and "اصلاح و ارسال مجدد برای بررسی" in role_panel)

check("Event staff list is owner-scoped", "list_event_staff_v14" in migration and "EVENT_STAFF_MANAGEMENT_FORBIDDEN" in migration)
check("Staff candidates require active coordinator role and professional profile", "ur.role='coordinator' and ur.status='active'" in migration and "join public.coordinator_profiles cp" in migration)
check("New staff assignment is limited to least-privilege event roles while legacy roles remain removable", "p_assigned and p_staff_role not in ('manager','coordinator','checkin_only')" in migration and "not p_assigned and p_staff_role not in ('manager','coordinator','checkin_only','finance','support')" in migration)
check("Only event owner or admin can assign/remove staff", "EVENT_STAFF_MANAGEMENT_FORBIDDEN" in migration and "v_event.host_id=v_user" in migration)
check("Staff assignment sends an in-app notification only on a new assignment", "مسئولیت اجرایی جدید" in migration and "get diagnostics v_inserted = row_count" in migration)
check("Staff assignment changes emit the event operations pulse", "trg_sync_pulse_event_staff" in migration and "touch_module_sync_pulse_v14('event_operations')" in migration)
check("Organizer entity changes emit the enterprise pulse", "trg_sync_pulse_organizers" in migration and "touch_module_sync_pulse_v14('enterprise')" in migration)
check("Staff assignment UI is wired into the organizer operations panel", "EventStaffManagerButton(eventId: id)" in role_panel and "event_staff_manager_button.dart" in role_panel)
check("Staff UI explains shared coordinator/leader profile", "هماهنگ‌کننده و لیدر در پاتوق یک پرونده حرفه‌ای مشترک دارند" in staff_widget)
check("Client staff service methods call the protected RPCs", all(x in services for x in ["list_event_staff_v14", "search_event_staff_candidates_v14", "set_event_staff_v14"]))

check("Organizer check-in button is shown only for eligible reservation and payment states", "const {'reserved', 'confirmed'}.contains(statusCode)" in role_panel and "const {'not_required', 'paid'}.contains(paymentCode)" in role_panel)
check("Server continues to reject unsettled paid check-ins", "RESERVATION_PAYMENT_NOT_SETTLED" in read("backend/supabase/migrations/20261215110000_v14_participant_access_and_engagement.sql"))

check("No standalone leader or agency roles are introduced", "'leader'" not in role_model and "'agency'" not in role_model)
check("Organizer dashboard links conference, clubs, enterprise and sponsorship when Batch 3 is enabled", all(x in organizer_dashboard for x in ["ConferenceCenterPage()", "MembershipClubsPage()", "EnterprisePage()", "SponsorshipPage()"]) and "AppConfig.batch3ServicesEnabled" in organizer_dashboard)
check("Campaigns and demo reputation are not shown as connected live features", "if (!AppConfig.useSupabase)" in organizer_dashboard and "CampaignsPage()" in organizer_dashboard)

check("Atomic create is retry-safe for a committed event ID", "on conflict(id) do nothing" in migration and "EVENT_ID_CONFLICT" in migration and "idempotent" in migration)
check("Rejected-event resubmission is retry-safe after a committed request", "EVENT_NOT_REJECTED" in migration and "idempotent" in migration)
check("Legacy finance/support event-staff assignments remain removable", "not p_assigned and p_staff_role not in ('manager','coordinator','checkin_only','finance','support')" in migration and "'finance' => 'مسئول مالی'" in staff_widget)
check("Sponsorship page refreshes after organizer entity or event changes", "event_operations" in read("lib/pages/sponsorship_page.dart") and "organizations" in read("lib/pages/sponsorship_page.dart"))
check("Staff removal sends a notification only when an assignment existed", "مسئولیت اجرایی پایان یافت" in migration and "get diagnostics v_deleted = row_count" in migration)
check("Rejected-event edit preserves or updates the event mode atomically", "p_event_mode text default null" in migration and "event_mode=v_event_mode" in migration and "eventMode: eventMode" in create_page)
failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(("PASS" if ok else "FAIL") + ": " + label)
print(f"\nRESULT: {len(checks)-len(failed)}/{len(checks)} organizer static checks passed")
if failed:
    raise SystemExit(1)
