#!/usr/bin/env python3
"""Offline source acceptance checks for Patogh V24 five-role integration."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / "backend/supabase/migrations/20261217210000_v24_five_role_integration_hardening.sql").read_text(encoding="utf-8")
SERVICE = (ROOT / "lib/services/platform_services.dart").read_text(encoding="utf-8")
PANEL = (ROOT / "lib/widgets/role_operations_panel.dart").read_text(encoding="utf-8")
SPONSOR = (ROOT / "lib/pages/sponsorship_page.dart").read_text(encoding="utf-8")
ARCHIVE = (ROOT / "lib/pages/archive_page.dart").read_text(encoding="utf-8")
FEEDBACK = (ROOT / "lib/pages/feedback_center_page.dart").read_text(encoding="utf-8")
POST_FEEDBACK = (ROOT / "lib/pages/post_event_feedback_page.dart").read_text(encoding="utf-8")
APP_STATE = (ROOT / "lib/state/app_state.dart").read_text(encoding="utf-8")


def function_block(name):
    start = SQL.find(f"create or replace function public.{name}")
    if start < 0:
        return ""
    end = SQL.find("$$;", start)
    if end < 0:
        return ""
    return SQL[start:end + 3]

checks = {
    "V24 migration follows V23": (ROOT / "backend/supabase/migrations/20261216210000_v23_enterprise_admin_operations.sql").exists(),
    "all five role identities remain explicit": all(x in (ROOT / "lib/models/user_role.dart").read_text(encoding="utf-8") for x in ["participant", "venue", "coordinator", "organizer", "admin"]),
    "SQL dollar quotes and parentheses are balanced": SQL.count("$$") % 2 == 0 and SQL.count("(") == SQL.count(")"),
    "corporate decision no longer has admin bypass": "create or replace function public.decide_corporate_proposal_v14" in SQL and "PROPOSAL_DECISION_FORBIDDEN" in SQL and "public.is_admin() and not exists" not in SQL,
    "corporate decision requires active organization owner/HR/manager": "m.role in ('owner','hr','manager')" in SQL and "m.active=true" in SQL,
    "admin corporate list is oversight-only unless actual org member": "'can_decide',exists(" in SQL,
    "accepted corporate proposals cannot be reopened/redecided": "CORPORATE_PROPOSAL_ALREADY_FINALIZED" in SQL and "CORPORATE_REQUEST_CLOSED" in SQL,
    "corporate decisions are audited": "corporate_proposal_decided" in SQL,
    "admin hold and proposal submission serialize on the same request row": all(x in SQL for x in ["set_admin_corporate_request_hold_v23", "perform 1 from public.corporate_requests", "where id=p_request_id for update", "select * into v_request from public.corporate_requests"]),
    "new sponsorship starts inactive pending verification": "disclosure_text,active,created_by,updated_at" in SQL and "false,v_uid,now()" in SQL,
    "sponsorship creation requires event owner and active professional role": "EVENT_SPONSORSHIP_OWNER_REQUIRED" in SQL and "ACTIVE_PROFESSIONAL_ROLE_REQUIRED" in SQL,
    "admin cannot create sponsorship merely by being admin": "if not exists(select 1 from public.user_roles" in SQL and "where id=p_event_id and host_id=v_uid for update" in SQL,
    "sponsorship activation requires verified sponsor, organization and open event": all(x in SQL for x in ["VERIFIED_SPONSOR_REQUIRED", "VERIFIED_SPONSOR_ORGANIZATION_REQUIRED", "SPONSORSHIP_EVENT_NOT_OPEN"]),
    "invite RPC removes admin-only authorization bypass": "SPONSOR_INVITE_FORBIDDEN" in SQL and "or public.is_admin()" not in SQL[SQL.find("create or replace function public.invite_sponsored_user_v14"):SQL.find("revoke all on function public.invite_sponsored_user_v14")],
    "invites require verified sponsor and active sponsorship": "v_s.active is not true" in SQL and "v_sponsor.verified is not true" in SQL,
    "sponsored invitation capacity counts reservation seats, not rows": "sum(coalesce(r.seat_count,1))" in SQL,
    "accepted invitations do not consume a seat before an actual reservation": "count(distinct i.user_id)::integer into v_pending" in SQL and "i.status in ('sent','viewed')" in SQL and "Accepting an invitation does not reserve a seat" in SQL,
    "sponsor pause cancels sent/viewed/accepted invitations": "status='cancelled'" in SQL and "sponsored_invitations_cancelled_on_pause" in SQL,
    "event close/unpublish automatically pauses sponsorships": "after update of lifecycle_status,published on public.patogh_events" in SQL,
    "sponsor/org deverification automatically pauses sponsorships": "trg_deactivate_unverified_sponsor_sponsorships_v24" in SQL and "trg_deactivate_unverified_org_sponsorships_v24" in SQL,
    "participant can load invitations without professional role": "if not exists(select 1 from public.user_roles" in SQL and "return;" in SQL[SQL.find("create or replace function public.list_sponsorship_eligible_events_v14"):SQL.find("create or replace function public.create_event_sponsorship_v14")],
    "per-attendee check-in table is private and RLS protected": all(x in SQL for x in ["event_attendee_checkins_v24", "enable row level security", "event_attendee_checkins_v24_deny_client"]),
    "per-attendee record requires exactly one identity": "event_attendee_checkins_v24_exactly_one_attendee" in SQL and "EXACTLY_ONE_ATTENDEE_REQUIRED" in SQL,
    "check-in is gated by active role/ownership or event staff": "EVENT_ACCESS_DENIED" in SQL and all(x in SQL for x in ["'manager','coordinator','checkin_only'", "'venue'", "'organizer'", "'coordinator'"]),
    "check-in verifies reservation state and settled payment": "RESERVATION_NOT_CHECKIN_ELIGIBLE" in SQL and "RESERVATION_PAYMENT_NOT_SETTLED" in SQL,
    "event-first locking avoids reservation cancellation deadlocks": "Event first, reservation second" in SQL,
    "conference check-in and cancellation use event-first lock order": all(x in SQL for x in ["checkin_conference_registration_v14", "cancel_my_conference_registration_v14", "select * into v_event from public.patogh_events where id=v_reg.event_id for update"]),
    "legacy check-in RPC delegates to per-attendee records": "attendee_count_updated" in SQL and "record_event_attendee_checkin_v24" in SQL,
    "role operations return independent self/dependent attendance": all(x in SQL for x in ["get_my_role_operations_v24", "'attendee_user_id'", "'dependent_id'", "has_v24_checkins"]),
    "role operations scope admin-wide data to admin role only": "(p_role='admin' and public.is_admin())" in SQL,
    "participant event history distinguishes partial attendance and self check-in": all(x in SQL for x in ["'checked_in_count'", "'attendee_count'", "'self_checked_in'"]),
    "client uses V24 role operations and check-in RPCs": all(x in SERVICE for x in ["get_my_role_operations_v24", "record_event_attendee_checkin_v24"]),
    "role panel passes attendee identity rather than reservation only": "_checkin(id, attendee)" in PANEL and "recordEventAttendeeCheckinV24" in PANEL,
    "sponsorship UI hides create/invite controls from unauthorized roles": "_canCreateSponsorship" in SPONSOR and "plan['can_invite'] == true" in SPONSOR,
    "sponsorship UI localizes cancelled invitations": "'cancelled' => 'لغوشده'" in SPONSOR,
    "archive displays partial attendance and listens for shared updates": all(x in ARCHIVE for x in ["checked_in_count", "_onSharedDataChanged", "event_operations"]),
    "feedback eligibility is tied to account-holder attendance": "self_checked_in" in FEEDBACK and "self_checked_in" in POST_FEEDBACK,
    "archive, feedback and post-feedback pages react to check-in Realtime": all(x in ARCHIVE for x in ["_onSharedDataChanged", "event_operations"]) and all(x in FEEDBACK for x in ["_onSharedDataChanged", "event_operations"]) and all(x in POST_FEEDBACK for x in ["_onSharedDataChanged", "event_operations"]),
    "sponsorship and enterprise pages react to cross-role changes": all(x in SPONSOR for x in ["_onSharedDataChanged", "event_sponsorships"]) and all(x in (ROOT / "lib/pages/enterprise_page.dart").read_text(encoding="utf-8") for x in ["_onSharedDataChanged", "organizations"]),
    "shared Realtime event operations refresh remains wired": "'event_operations': 'event_operations'" in APP_STATE and "'event_operations'," in APP_STATE and "lastRealtimeTables" in APP_STATE,
    "Staging runbook and SQL checks exist": all((ROOT / x).exists() for x in ["docs/V24_FIVE_ROLE_INTEGRATION_STAGING_RUNBOOK_FA.md", "docs/V24_FIVE_ROLE_INTEGRATION_STAGING_SQL_CHECKS.sql"]),
    "Staging, QA and public workflows run V24 preflight": all("preflight_v24_five_role_integration.py" in (ROOT / ".github/workflows" / f).read_text(encoding="utf-8") for f in ["build-staging-apk.yml", "build-staging-web.yml", "build-v14-unified-qa.yml", "build-public-android.yml", "build-public-ios.yml", "build-market-release.yml"]),
    "admin-only cannot edit conference content, agenda, tickets or registration": all(
        "public.is_admin()" not in SQL[SQL.find(f"create or replace function public.{fn}"):SQL.find("$$;", SQL.find(f"create or replace function public.{fn}")) + 3]
        for fn in ["configure_conference_event_v14", "add_conference_ticket_tier_v14", "add_conference_speaker_v14", "add_conference_session_v14", "set_conference_registration_open_v14", "add_conference_ticket_tier_priced_v15", "guard_conference_management_active_role_v14"]
    ),
    "conference table write trigger has no admin bypass": bool(function_block("guard_conference_management_active_role_v14")) and "ACTIVE_CONFERENCE_OWNER_REQUIRED" in function_block("guard_conference_management_active_role_v14") and "public.is_admin()" not in function_block("guard_conference_management_active_role_v14"),
    "owner-sensitive pricing, policy, staff and conference RPC overrides exist": all(function_block(fn) for fn in [
        "upsert_pricing_offer_v15", "upsert_pricing_discount_v15", "propose_coordinator_compensation_v15",
        "upsert_event_policy_v14", "set_event_staff_v14", "configure_conference_event_v14",
        "add_conference_ticket_tier_v14", "add_conference_speaker_v14", "add_conference_session_v14",
        "set_conference_registration_open_v14", "add_conference_ticket_tier_priced_v15",
        "guard_conference_management_active_role_v14",
    ]),
    "admin-only cannot create/update owner pricing or discounts": "public.is_admin()" not in function_block("upsert_pricing_offer_v15") and "public.is_admin()" not in function_block("upsert_pricing_discount_v15"),
    "admin-only cannot propose coordinator compensation or assign event staff": "public.is_admin()" not in function_block("propose_coordinator_compensation_v15") and "public.is_admin()" not in function_block("set_event_staff_v14"),
    "admin can moderate approval/cancellation but cannot publish or open booking for owner": (
        "p_role='admin' and v_admin then" in SQL[SQL.find("create or replace function public.transition_event_lifecycle_v14"):SQL.find("$$;", SQL.find("create or replace function public.transition_event_lifecycle_v14")) + 3]
        and "p_next_status='published'" in SQL and "p_role in ('venue','organizer')" in SQL
        and "p_role in ('venue','organizer','admin')" in SQL
    ),
    "admin lifecycle RPC is restricted to moderation, not owner operations": (
        "p_role='admin' and v_admin then" in SQL[SQL.find("create or replace function public.transition_event_lifecycle_v14"):SQL.find("$$;", SQL.find("create or replace function public.transition_event_lifecycle_v14")) + 3]
        and "p_next_status='approved' and p_role='admin' and v_admin" in SQL
        and "p_next_status='rejected' and p_role='admin' and v_admin" in SQL
        and "p_next_status in ('rejected','cancelled')" in SQL
        and "p_role in ('venue','organizer','admin')" in SQL
    ),
    "admin lifecycle UI only offers owner-safe approval/reject/cancel controls": "return status == 'submitted' ? 'approved' : null" in PANEL and "_askAdminTransitionReason(next)" in PANEL and "_transition(id, 'rejected')" in PANEL,
    "event policies remain controlled by the active event owner": bool(function_block("upsert_event_policy_v14")) and "public.is_admin()" not in function_block("upsert_event_policy_v14"),
    "conference UI does not show staff assignment to admin-only role": "widget.role == 'organizer' || widget.role == 'venue'" in PANEL,
    "public release is blocked until V24 Staging acceptance": "PATOGH_V24_FIVE_ROLE_INTEGRATION_STAGING_VERIFIED" in (ROOT / "tool/public_release_preflight.py").read_text(encoding="utf-8"),
    "all public build workflows receive the V24 Staging verification secret": all("PATOGH_V24_FIVE_ROLE_INTEGRATION_STAGING_VERIFIED" in (ROOT / ".github/workflows" / f).read_text(encoding="utf-8") for f in ["build-public-android.yml", "build-public-ios.yml", "build-market-release.yml"]),
    "V24 SQL contains no escaped literal newline": r"\n" not in SQL,
}



def balanced_dart(source):
    stack = []
    i = 0
    quote = None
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
                quote = None
            i += 1; continue
        if c == '/' and n == '/': line_comment = True; i += 2; continue
        if c == '/' and n == '*': block_comment = True; i += 2; continue
        if c in ('r','R') and n in ('"', "'"):
            quote = n; i += 2; continue
        if c in ('"', "'"):
            quote = c; i += 1; continue
        if c in '([{': stack.append(c)
        elif c in ')]}':
            if not stack: return False
            opening = stack.pop()
            if (opening,c) not in [('(',')'),('[',']'),('{','}')]: return False
        i += 1
    return not stack and quote is None and not block_comment

for dart_path in [
    'lib/services/platform_services.dart',
    'lib/widgets/role_operations_panel.dart',
    'lib/pages/sponsorship_page.dart',
    'lib/pages/archive_page.dart',
    'lib/pages/feedback_center_page.dart',
    'lib/pages/post_event_feedback_page.dart',
]:
    checks[f'Dart delimiters balanced: {dart_path}'] = balanced_dart((ROOT / dart_path).read_text(encoding='utf-8'))

for label, ok in checks.items():
    print(("PASS " if ok else "FAIL ") + label)
print(f"RESULT: {sum(checks.values())}/{len(checks)} PASS")
if not all(checks.values()):
    sys.exit(1)
