# PATOQ V14 — Cross-Role Integration R6

## Scope
Cross-role audit for participant, organizer, venue host, and coordinator/leader before the admin-role audit.

## Fixed
- Added authenticated column-level access for public event `venue_id` and `venue_space_id` identifiers used by the event feed. Exact location fields remain excluded.
- Aligned host lifecycle UI/server permissions for `approved -> published`.
- Allowed assigned `manager`/`coordinator` staff to retrieve exact event location through the protected RPC; `checkin_only` remains excluded. Added a scoped UI action.
- Aligned public venue card and menu RPC visibility filters with the public event feed.

## Release gate
Staging workflows now run the four role preflights, cross-role preflight and universal venue preflight. Public release workflows require `PATOGH_CROSS_ROLE_STAGING_VERIFIED=true` after real multi-account Staging acceptance.

## Known product gap
Organizer accounts cannot currently request/book a third-party host's venue. Venue selection in event creation is limited to the venue owner's own locations. A separate venue request/acceptance workflow is needed to connect independent organizer and host accounts. R6 does not bypass host consent or add an underspecified booking workflow.

## Static validation
- Participant: 40/40
- Organizer: 45/45
- Venue: 51/51
- Coordinator/leader: 19/19
- Cross-role integration: 21/21
- Phase 9/10: 137/137
- Market readiness: 30/30
- Universal venues: 52/52

## Not executed
Flutter/Dart build and analyzer, PostgreSQL migration execution, live Supabase RPC/RLS, four-account Staging workflow, multi-device Realtime, real payment callback, and real Push delivery.

## Migration order
Apply `20261215200000_v14_cross_role_integration_hardening.sql` after `20261215190000_v14_coordinator_leader_workflow_hardening.sql`, following the complete earlier migration chain. Backup first. Staging only until acceptance evidence is recorded.
