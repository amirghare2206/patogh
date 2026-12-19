# PATOQ V14 — Coordinator / Leader audit R5

## Scope
Full source audit of the unified coordinator/leader role, including assigned event visibility, event lifecycle permissions, attendee lists, check-in, notification/audit behavior and realtime refresh.

## Repairs
- `get_my_role_operations_v14` now returns `my_staff_roles` and `direct_coordinator` for each event so the client can distinguish direct coordinator ownership from assigned staff permissions.
- Coordinator/leader dashboard now displays the actual assignment scope.
- `manager` and `coordinator` assignments can access the lifecycle controls permitted by the server; `checkin_only` can see the assigned event and perform eligible check-ins but cannot start or complete an event.
- Attendee list is shown only when the coordinator has check-in permission.
- Check-in controls are displayed only while the event is in `booking_open`, `full` or `in_progress`.
- Check-in RPC restored strict server checks for active reservation status, settled payment (`paid` or `not_required`), event lifecycle window, active role and event ownership/assignment.
- Check-in audit stores previous and new state; repeated requests do not create duplicate attendee notifications.
- Realtime pulses cover check-in and event staff assignment changes.
- Added a multi-account Staging test plan.

## Migration
`backend/supabase/migrations/20261215190000_v14_coordinator_leader_workflow_hardening.sql`

Apply after `20261215180000_v14_universal_multi_location_venues.sql` and the complete earlier migration chain. Backup first; Staging only until acceptance tests pass.

## Static validation
- Coordinator-specific checks: 17/17 passed.
- Universal venue architecture: 52/52 passed.
- Organizer: 45/45 passed.
- Host: 50/50 passed.
- Phase 9/10: 129/129 passed.
- Batch 1: 100/100 passed.
- Batch 2: 74/74 passed.
- Batch 3: 179/179 passed.
- Batch 4: 129/129 passed.
- Total across these successful suites: 775 static checks passed.

The participant preflight also ran and returned 38/39; its single failure is the existing check `Public event feed excludes exact address fields`, which is outside the coordinator patch and must be investigated before production release. The universal venue suite, which checks public location/address privacy for R4, passes 52/52.

## Not executed in this environment
Flutter/Dart build and analyzer, PostgreSQL migration execution, live Supabase RPC/RLS, Realtime multi-account tests and real push delivery. Therefore R5 is a Staging candidate, not a production-certified release.
