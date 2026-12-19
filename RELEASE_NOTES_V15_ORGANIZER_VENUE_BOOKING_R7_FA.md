# PATOQ V14 — R7 Organizer ↔ Independent Venue Booking

## Delivered
- Organizer can discover approved and active third-party host locations by venue name, brand, category or city.
- Public discovery does not return exact address, phone, coordinates or owner identity.
- Organizer can optionally select a venue and an internal space during event creation.
- Event creation and venue request submission are atomic in one database transaction.
- Host receives an incoming request inbox and can accept or reject.
- Only host acceptance attaches `venue_id` and `venue_space_id` to the organizer's event.
- Organizer outbox shows request status, host response and exact address only after acceptance.
- Organizer can cancel a pending request or an accepted request before public release/participant reservations; host can also withdraw acceptance within the same safe pre-publication boundary. Organizer can request a different venue after rejection/cancellation.
- Pending venue requests block event publication.
- Event cancellation/rejection and venue unavailability automatically cancel pending requests and notify the other party.
- Capacity, space minimum/maximum, duration, midnight boundary, overlapping bookings and whole-venue conflicts are checked server-side.
- Host-created events can store their selected duration through a guarded RPC; the database trigger applies the chosen duration before the initial schedule-conflict check.
- Direct host-created events are also protected by a database schedule-conflict trigger.
- Existing active event capacity cannot be undercut by later venue/space capacity edits or deactivation.
- Realtime operational pulse is emitted when booking requests change.
- Staging and release workflows run the dedicated venue-booking static preflight.

## Financial and legal boundary
This workflow records venue request/acceptance and event-location assignment only. Venue rental charges, deposits, contracts, commissions, invoices and settlements are not implemented. It must not be presented as a payment or legal contract workflow.

## Validation
- Organizer-to-venue booking focused static preflight: see `tool/preflight_v15_venue_booking.py`.
- Cross-role integration static preflight updated.
- Security audit checks pinned `search_path`, SQL definitions for Dart RPCs, and RLS/revokes.
- Workflow YAML files parse.
- Flutter/Dart formatting, analyzer, unit tests, PostgreSQL migration execution and live Supabase multi-account tests were not run in this environment.
- R7 is a Staging candidate, not Production-certified.

## Static results from the R7 source package
- Participant preflight: 40/40
- Organizer preflight: 45/45
- Venue/host preflight: 51/51
- Coordinator/leader preflight: 19/19
- Cross-role preflight: 34/34
- Universal venue architecture preflight: 52/52
- Organizer ↔ independent venue booking preflight: 37/37
- Phase 9/10 preflight: 137/137
- Market-readiness preflight: 30/30
- Security audit: 301 SECURITY DEFINER functions have pinned search_path; 177 Dart RPC names matched SQL definitions; 0 blocking static findings.

These are static source checks, not a Flutter build, PostgreSQL execution or live Staging acceptance.
