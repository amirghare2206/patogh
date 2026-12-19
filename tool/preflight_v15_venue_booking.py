#!/usr/bin/env python3
"""Static preflight for organizer-to-independent-venue booking workflow."""
from pathlib import Path
import re
ROOT=Path(__file__).resolve().parents[1]
def read(p):
    f=ROOT/p
    return f.read_text(errors="ignore") if f.exists() else ""
checks=[]
def check(name, ok): checks.append((name,bool(ok)))
sql=read("backend/supabase/migrations/20261215210000_v14_organizer_venue_booking_requests.sql")
edge=read("backend/supabase/migrations/20261215220000_v14_venue_booking_edge_case_hardening.sql")
create=read("lib/pages/create_event_page.dart")
service=read("lib/services/platform_services.dart")
requests=read("lib/pages/venue_booking_requests_page.dart")
host=read("lib/pages/venue_dashboard_page.dart")
organizer=read("lib/pages/organizer_dashboard_page.dart")
plan=read("docs/V14_CROSS_ROLE_STAGING_TEST_PLAN_FA.md")
check("Migration exists, transaction wrapped and dollar quotes balanced",
      sql.startswith("--") and "begin;" in sql and sql.rstrip().endswith("commit;") and sql.count("$$")%2==0)
check("Date and time normalization supports Persian and Arabic digits",
      "translate(coalesce(p_value" in sql and "normalize_venue_booking_date_v15" in sql and "normalize_venue_booking_time_v15" in sql)
check("Private booking-request table has RLS and no direct client grants",
      "alter table public.venue_booking_requests_v15 enable row level security" in sql
      and "revoke all on public.venue_booking_requests_v15 from public,anon,authenticated" in sql)
check("Public discovery is organizer-role gated and filters active approved venues",
      "ACTIVE_ORGANIZER_ROLE_REQUIRED" in sql and "v.approved=true and v.is_active=true" in sql)
check("Public discovery omits exact address, contact phone and coordinates",
      all(x not in sql[sql.find("create or replace function public.list_public_bookable_venues_v15"):sql.find("create or replace function public.list_public_bookable_venue_spaces_v15")]
          for x in ["'address'","'contact_phone'","'latitude'","'longitude'"]))
check("Public venue and space discovery returns only fields required by organizer selection",
      "'approved',v.approved,'is_active',v.is_active" in sql
      and "'is_active',s.is_active" in sql
      and "v.city ilike" in sql)
check("Public spaces are restricted to active bookable spaces of the selected venue",
      "list_public_bookable_venue_spaces_v15" in sql and "s.is_active=true and s.booking_mode='request'" in sql)
check("Only active organizer can request an external venue they do not own",
      "ACTIVE_ORGANIZER_ROLE_REQUIRED" in sql and "v.owner_id<>v_uid" in sql and "ORGANIZER_EVENT_NOT_FOUND_OR_FORBIDDEN" in sql)
check("Request validates venue and space capacity, duration and date/time",
      "EVENT_CAPACITY_EXCEEDS_VENUE_CAPACITY" in sql and "EVENT_CAPACITY_EXCEEDS_SPACE_CAPACITY" in sql
      and "EVENT_CAPACITY_BELOW_SPACE_MINIMUM" in sql and "INVALID_BOOKING_DURATION" in sql)
check("Request rejects intervals crossing midnight",
      "BOOKING_DURATION_CROSSES_MIDNIGHT" in sql)
check("Host-created venue events persist selected duration through a guarded server RPC",
      "create_venue_event_with_duration_v15" in sql
      and "VENUE_EVENT_DURATION_LOCKED" in sql
      and "set_config('patogh.venue_event_duration_minutes'" in sql
      and "current_setting('patogh.venue_event_duration_minutes'" in sql
      and "createVenueEventWithDurationV15" in service
      and "durationMinutes: _venueRequestDurationMinutes" in create)
check("Event creation and venue request happen atomically",
      "create_organizer_event_with_venue_request_v15" in sql
      and "create_professional_event_v14(p_event,p_policy,'organizer',p_event_mode)" in sql
      and "create_venue_booking_request_v15(v_event_id" in sql)
check("Host response checks request ownership and active venue role",
      "v_req.venue_owner_id<>v_uid" in sql and "ACTIVE_VENUE_ROLE_REQUIRED" in sql)
check("Venue is attached only after host accepts",
      "set venue_id=v_venue.id,venue_space_id=v_req.venue_space_id" in sql
      and "status='accepted'" in sql)
check("Only active venue categories can receive requests; category deactivation cancels pending requests",
      "active_type.is_active=true" in sql
      and "cancel_pending_venue_requests_on_type_unavailable_v15" in sql)
check("A selected internal space requires the venue spaces capability",
      "VENUE_SPACES_NOT_SUPPORTED" in sql and "v_caps->>'spaces'" in sql)
check("Booked venue and space capacity cannot be reduced or disabled underneath active events",
      "guard_booked_venue_capacity_v15" in sql and "guard_booked_space_capacity_v15" in sql
      and "VENUE_CAPACITY_BELOW_ACTIVE_EVENT" in sql and "SPACE_HAS_ACTIVE_EVENTS" in sql)
check("Host acceptance checks overlapping reservations and existing venue events",
      "VENUE_SCHEDULE_CONFLICT" in sql and "booked_event.lifecycle_status not in" in sql
      and "guard_venue_event_schedule_conflict_v15" in sql)
check("Whole-venue booking conflicts with every space while distinct spaces may overlap",
      "v_req.venue_space_id is null or r.venue_space_id is null or r.venue_space_id=v_req.venue_space_id" in sql)
check("Accepted booking schedule and capacity stay synchronized when an organizer resubmits/changes a rejected event",
      "sync_accepted_venue_request_schedule_v15" in sql
      and "venue_booking_schedule_updated" in sql
      and "new.capacity is distinct from old.capacity" in sql)
check("Changing an already accepted venue or internal space requires a new host-approved request",
      "VENUE_CHANGE_REQUIRES_NEW_BOOKING_REQUEST" in sql
      and "VENUE_SPACE_CHANGE_REQUIRES_HOST_APPROVAL" in sql)
check("Pending request blocks event publication",
      "VENUE_BOOKING_REQUEST_PENDING" in sql and "guard_event_publication_pending_venue_request_v15" in sql)
check("Host can withdraw an accepted venue request only before public release and participant reservations",
      "withdraw_my_venue_booking_request_v15" in sql
      and "VENUE_WITHDRAWAL_LOCKED_AFTER_PUBLICATION_OR_RESERVATION" in sql
      and "withdrawVenueBookingRequestV15" in service
      and "_withdrawAccepted(row)" in requests)
check("Organizer cancellation restores venue fields and is blocked after public release or participant reservation",
      "previous_exact_address" in sql and "previous_area" in sql
      and "ACCEPTED_VENUE_CANNOT_BE_CANCELLED_AFTER_PUBLICATION_OR_RESERVATION" in sql)
check("Venue deactivation or disabling event booking auto-cancels pending requests and notifies organizers",
      "cancel_pending_venue_requests_on_venue_unavailable_v15" in sql
      and "trg_cancel_pending_venue_requests_on_venue_unavailable_v15" in sql)
check("Event cancellation auto-cancels pending requests and notifies venue owner",
      "cancel_pending_venue_requests_on_event_cancel_v15" in sql and "درخواست میزبانی لغو شد" in sql)
check("Organizer and host request lists are scoped to their own user ids",
      "where r.venue_owner_id=v_uid" in sql and "where r.organizer_user_id=v_uid" in sql)
check("Exact address is returned to organizer only after request acceptance",
      "'exact_address',case when r.status='accepted' then v.address else null end" in sql)
check("Realtime pulse invalidates operational dashboards",
      "trg_sync_pulse_venue_booking_requests_v15" in sql and "event_operations" in sql)
check("Organizer create form has external venue discovery and atomic request submission",
      "_externalVenueRequestFields" in create and "fetchPublicBookableVenuesV15" in create
      and "createOrganizerEventWithVenueRequestV15" in create)
check("Organizer can request a venue later for an existing event that has no prior venue request",
      "list_my_events_eligible_for_venue_request_v15" in sql
      and "fetchEventsEligibleForVenueRequestV15" in service
      and "_requestVenueForUnassignedEvent" in requests)
check("Organizer and host dashboards expose outgoing/incoming requests",
      "VenueBookingRequestsPage(incoming: false)" in organizer
      and "VenueBookingRequestsPage(incoming: true)" in host)
check("Request UI supports accept, reject, cancel and requesting another venue",
      "_respond(row, 'accept')" in requests and "_respond(row, 'reject')" in requests
      and "_cancel(row)" in requests and "_requestAnotherVenue(row)" in requests)
check("Platform service methods match every request RPC",
      all(x in service for x in ["list_public_bookable_venues_v15","list_public_bookable_venue_spaces_v15",
        "create_organizer_event_with_venue_request_v15","create_venue_event_with_duration_v15","list_my_incoming_venue_booking_requests_v15",
        "list_my_outgoing_venue_booking_requests_v15","list_my_events_eligible_for_venue_request_v15","respond_venue_booking_request_v15",
        "cancel_my_venue_booking_request_v15","withdraw_my_venue_booking_request_v15"]))
check("All Staging and release workflows run the dedicated venue-booking preflight",
      all("preflight_v15_venue_booking.py" in read(".github/workflows/"+f)
          for f in ["build-staging-web.yml","build-v14-unified-qa.yml","build-public-android.yml",
                    "build-public-ios.yml","build-market-release.yml","build-staging-apk.yml"]))


check("R8 edge-case migration is ordered after the R7 venue booking workflow",
      edge.startswith("--") and "begin;" in edge and edge.rstrip().endswith("commit;")
      and edge.count("$$")%2==0)
check("Pending venue requests lock event date, time, duration and capacity until host decision",
      "guard_pending_venue_request_schedule_v15" in edge
      and "VENUE_BOOKING_PENDING_SCHEDULE_LOCKED" in edge
      and "r.status='pending'" in edge)
check("Venue capacity reductions cannot invalidate pending requests",
      "VENUE_CAPACITY_BELOW_PENDING_REQUEST" in edge
      and "r.attendee_capacity>new.capacity" in edge)
check("Space capacity reductions/deactivation cannot invalidate pending requests",
      "SPACE_HAS_PENDING_BOOKING_REQUESTS" in edge
      and "r.attendee_capacity>new.capacity_max" in edge
      and "new.is_active=false" in edge)

check("A venue space cannot be deleted while active events or pending/accepted requests reference it",
      "trg_guard_venue_space_delete_v15" in edge
      and "SPACE_HAS_ACTIVE_BOOKINGS_OR_REQUESTS" in edge)
check("A venue space cannot be moved to another venue while active bookings reference it",
      "trg_guard_venue_space_move_v15" in edge
      and "SPACE_MOVE_BLOCKED_BY_ACTIVE_BOOKINGS" in edge)

check("Cancelling or rejecting an event releases both pending and accepted venue requests",
      "status in ('pending','accepted')" in edge
      and "venue_booking_cancelled_with_event" in edge)
check("Both organizer and venue owner receive cancellation notices for accepted venue bookings",
      edge.count("insert into public.notifications(user_id,title,body,data)") >= 2
      and "r.venue_owner_id" in edge and "r.organizer_user_id" in edge)
check("R8 staging SQL probe checks the pending-request schedule guard",
      "trg_guard_pending_venue_request_schedule_v15" in read("docs/V15_VENUE_BOOKING_STAGING_SQL_CHECKS.sql"))

release_gate = read("tool/public_release_preflight.py")
check("Public release is blocked until organizer-venue booking has its own real Staging acceptance gate",
      "PATOGH_VENUE_BOOKING_STAGING_VERIFIED" in release_gate
      and release_gate.count("PATOGH_VENUE_BOOKING_STAGING_VERIFIED") >= 2)
check("All public release workflows pass the dedicated venue-booking Staging gate",
      all("PATOGH_VENUE_BOOKING_STAGING_VERIFIED" in read(".github/workflows/"+f)
          for f in ["build-public-android.yml","build-public-ios.yml","build-market-release.yml"]))
check("A database-side R7 Staging SQL probe is included",
      "docs/V15_VENUE_BOOKING_STAGING_SQL_CHECKS.sql" in [str(p.relative_to(ROOT)) for p in ROOT.rglob("*.sql")])

check("Staging test plan includes all new organizer-host scenarios",
      all(x in plan for x in ["سناریوهای جدید همکاری برگزارکننده و میزبان مستقل","تعارض زمانی","پذیرش و رد میزبان"]))
# Lexical SQL structure check (comments and single-quoted strings stripped).
clean=re.sub(r"--[^\n]*","",sql)
clean=re.sub(r"'(?:''|[^'])*'","''",clean)
bal=0; minbal=0
for ch in clean:
    if ch=="(": bal+=1
    elif ch==")": bal-=1; minbal=min(minbal,bal)
check("SQL parentheses are balanced",bal==0 and minbal>=0)
for label,ok in checks: print(("PASS" if ok else "FAIL")+": "+label)
failed=[n for n,ok in checks if not ok]
print(f"\nRESULT: {len(checks)-len(failed)}/{len(checks)} focused venue-booking static checks passed")
if failed: raise SystemExit(1)
