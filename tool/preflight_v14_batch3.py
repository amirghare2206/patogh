#!/usr/bin/env python3
"""Static guard for Patogh V14 Batch 3; not a PostgreSQL or Flutter runtime test."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))

a_path = ROOT / "backend/supabase/migrations/20261214180000_v14_clubs_conferences.sql"
b_path = ROOT / "backend/supabase/migrations/20261214190000_v14_sponsorship_enterprise.sql"
a = a_path.read_text(encoding="utf-8") if a_path.exists() else ""
b = b_path.read_text(encoding="utf-8") if b_path.exists() else ""
platform = (ROOT / "lib/services/platform_services.dart").read_text(encoding="utf-8")
clubs = (ROOT / "lib/pages/membership_clubs_page.dart").read_text(encoding="utf-8")
conference = (ROOT / "lib/pages/conference_center_page.dart").read_text(encoding="utf-8")
sponsor = (ROOT / "lib/pages/sponsorship_page.dart").read_text(encoding="utf-8")
enterprise = (ROOT / "lib/pages/enterprise_page.dart").read_text(encoding="utf-8")
services_hub = (ROOT / "lib/pages/services_hub_page.dart").read_text(encoding="utf-8")
ecosystem_hub = (ROOT / "lib/pages/ecosystem_hub_page.dart").read_text(encoding="utf-8")
create_event = (ROOT / "lib/pages/create_event_page.dart").read_text(encoding="utf-8")
config = (ROOT / "lib/config/app_config.dart").read_text(encoding="utf-8")
pulse_path = ROOT / "backend/supabase/migrations/20261215090000_v14_cross_role_realtime_and_permissions.sql"
pulse_sql = pulse_path.read_text(encoding="utf-8") if pulse_path.exists() else ""
app_state = (ROOT / "lib/state/app_state.dart").read_text(encoding="utf-8")

for path, sql, label in [(a_path, a, "clubs/conferences"), (b_path, b, "sponsorship/enterprise")]:
    check(f"{label} migration exists", path.exists())
    check(f"{label} migration transaction", "begin;" in sql[:400].lower() and sql.rstrip().lower().endswith("commit;"))
    check(f"{label} migration dollar quotes balanced", sql.count("$$") % 2 == 0, f"count={sql.count('$$')}")

a_functions = [
    "list_membership_clubs_v14", "create_membership_club_v14",
    "join_membership_club_v14", "leave_membership_club_v14",
    "list_conferences_v14", "register_conference_v14",
    "list_my_conference_registrations_v14", "checkin_conference_registration_v14",
    "configure_conference_event_v14", "add_conference_ticket_tier_v14",
    "add_conference_speaker_v14", "add_conference_session_v14",
    "set_conference_registration_open_v14",
]
b_functions = [
    "list_my_organizations_v14", "create_organization_v14",
    "create_organization_budget_v14", "create_corporate_request_v14",
    "list_corporate_requests_v14", "create_corporate_proposal_v14",
    "list_corporate_proposals_v14", "decide_corporate_proposal_v14",
    "grant_employee_credit_v14", "list_my_employee_credits_v14",
    "invite_organization_employee_v14", "list_my_organization_invites_v14",
    "respond_organization_invite_v14", "list_my_provider_entities_v14",
    "list_sponsorship_eligible_events_v14", "create_event_sponsorship_v14",
    "list_my_sponsorships_v14", "invite_sponsored_user_v14",
    "list_my_sponsored_invitations_v14", "respond_sponsored_invitation_v14",
]
for fn in a_functions:
    check(f"SQL RPC {fn}", f"function public.{fn}" in a)
for fn in b_functions:
    check(f"SQL RPC {fn}", f"function public.{fn}" in b)

for label, sql, fns in [("A", a, a_functions), ("B", b, b_functions)]:
    for fn in fns:
        m = re.search(rf"create or replace function public\.{fn}\b(.*?)(?=\ncreate or replace function|\nrevoke all on function|\ncommit;)", sql, re.S | re.I)
        body = m.group(1).lower() if m else ""
        check(f"RPC {fn} is SECURITY DEFINER", "security definer" in body)
        check(f"RPC {fn} pins search_path", "set search_path" in body)

check("club paid join fails closed", "PAID_CLUB_PAYMENT_FLOW_NOT_ENABLED" in a)
check("paid club creation fails closed", "PAID_CLUB_CREATION_DISABLED_UNTIL_PAYMENT_FLOW" in a)
check("conference paid ticket fails closed", "CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED" in a)
check("conference event-level paid pricing fails closed", "CONFERENCE_EVENT_PRICE_NOT_SUPPORTED_UNTIL_PAYMENT_FLOW" in a and "CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED" in a)
check("conference registration serializes capacity", "for update" in a and "CONFERENCE_CAPACITY_REACHED" in a)
check("conference check-in requires host/staff/admin", "CONFERENCE_CHECKIN_FORBIDDEN" in a and "event_staff" in a)
check("membership join/leave are RPC-only", "revoke all on public.membership_clubs" in a and "revoke all on function public.join_membership_club_v14" in a)
check("conference tables are RLS protected", all(f"alter table public.{t} enable row level security" in a for t in ["conference_details","conference_ticket_tiers","conference_sessions","conference_speakers","conference_registrations"]))
check("organization tables are RLS protected", all(f"alter table public.{t} enable row level security" in b for t in ["organizations","organization_members","organization_budgets","employee_credits","corporate_requests","corporate_proposals","organization_invoices","sponsors","event_sponsorships","sponsored_invitations"]))
check("direct client writes to organization/sponsor tables revoked", "from public, anon, authenticated" in b and "public.organization_member_invites_v14" in b)
check("organization invitations require owner/HR", "role in ('owner','hr')" in b and "ORGANIZATION_INVITE_PERMISSION_REQUIRED" in b)
check("organization invitations create in-app notification", "دعوت همکاری سازمانی" in b and "'type','organization_invite'" in b)
check("employee credits require employee membership and budget", "ACTIVE_ORGANIZATION_EMPLOYEE_REQUIRED" in b and "ORGANIZATION_BUDGET_EXCEEDED" in b)
check("proposal provider ownership validated", "APPROVED_OWNED_VENUE_REQUIRED" in b and "APPROVED_OWNED_ORGANIZER_REQUIRED" in b)
check("proposal decisions restricted to org managers", "PROPOSAL_DECISION_FORBIDDEN" in b)
check("proposal decision controls are permission-aware", "'can_decide'" in b and "request['can_decide'] == true" in enterprise)
check("sponsor invite capacity limited", "SPONSORED_CAPACITY_REACHED" in b)
check("sponsored invitation acceptance does not fake reservation", "reservation_created',false" in b)
check("sponsorship requires event owner/admin", "EVENT_SPONSORSHIP_OWNER_REQUIRED" in b)

service_methods = [
    "fetchMembershipClubsV14","createMembershipClubV14","joinMembershipClubV14",
    "leaveMembershipClubV14","fetchConferencesV14","registerConferenceV14",
    "fetchMyConferenceRegistrationsV14","checkinConferenceRegistrationV14",
    "configureConferenceEventV14","addConferenceTicketTierV14","addConferenceSpeakerV14",
    "addConferenceSessionV14","setConferenceRegistrationOpenV14",
    "fetchMyOrganizationsV14","createOrganizationV14","createOrganizationBudgetV14",
    "createCorporateRequestV14","fetchCorporateRequestsV14","createCorporateProposalV14",
    "fetchCorporateProposalsV14","decideCorporateProposalV14","grantEmployeeCreditV14",
    "fetchMyEmployeeCreditsV14","inviteOrganizationEmployeeV14",
    "fetchMyOrganizationInvitesV14","respondOrganizationInviteV14",
    "fetchMyProviderEntitiesV14","fetchSponsorshipEligibleEventsV14",
    "createEventSponsorshipV14","fetchMySponsorshipsV14","inviteSponsoredUserV14",
    "fetchMySponsoredInvitationsV14","respondSponsoredInvitationV14",
]
for method in service_methods:
    check(f"Dart service {method}", method in platform)

check("clubs page reads and writes remote RPCs", all(x in clubs for x in ["fetchMembershipClubsV14","joinMembershipClubV14","leaveMembershipClubV14","createMembershipClubV14"]))
check("club paid membership is not falsely activated", "payment_required" in clubs and "عضویت ثبت نشد" in clubs)
check("conference page uses remote data and registration", all(x in conference for x in ["fetchConferencesV14","registerConferenceV14","checkinConferenceRegistrationV14"]))
check("conference host management tools present", all(x in conference for x in ["addConferenceSpeakerV14","addConferenceSessionV14","addConferenceTicketTierV14","setConferenceRegistrationOpenV14"]))
check("conference paid ticket is gated", "پرداخت بلیت همایش" in conference)
check("conference creation mode available through atomic event RPC", "eventMode == 'conference'" in create_event and "createProfessionalEventV14" in create_event and "create_professional_event_v14" in platform)
check("sponsorship page uses remote list/create/invite", all(x in sponsor for x in ["fetchMySponsorshipsV14","createEventSponsorshipV14","inviteSponsoredUserV14","respondSponsoredInvitationV14"]))
check("enterprise page uses remote organization and B2B/B2E", all(x in enterprise for x in ["createOrganizationV14","createCorporateRequestV14","createCorporateProposalV14","grantEmployeeCreditV14","inviteOrganizationEmployeeV14"]))
check("connected services feature gate defaults false", "PATOGH_V14_BATCH3_SERVICES_ENABLED" in config and "defaultValue: false" in config)
check("services hub respects Batch 3 feature gate", "AppConfig.batch3ServicesEnabled" in services_hub)
check("ecosystem hub exposes Batch 3 only when enabled", "if (AppConfig.batch3ServicesEnabled)" in ecosystem_hub)
pulse_table_modules = {
    "organizations": "enterprise",
    "organization_members": "enterprise",
    "organization_member_invites_v14": "enterprise",
    "organization_budgets": "enterprise",
    "employee_credits": "enterprise",
    "sponsors": "sponsorship",
    "sponsored_invitations": "sponsorship",
    "conference_details": "conferences",
    "conference_ticket_tiers": "conferences",
    "conference_sessions": "conferences",
    "conference_speakers": "conferences",
}
for table, module in pulse_table_modules.items():
    check(
        f"Realtime pulse refreshes {table}",
        f"('{table}', '{module}')" in pulse_sql
        and "module_sync_pulses_v14" in platform
        and "payload.newRecord['module_key']" in platform
        and f"'{module}':" in app_state,
    )

passed = sum(ok for _, ok, _ in checks)
for name, ok, detail in checks:
    print(f"{'PASS' if ok else 'FAIL'} | {name}" + (f" | {detail}" if detail else ""))
print(f"\nRESULT: {passed}/{len(checks)} static checks passed")
if passed != len(checks):
    sys.exit(1)
