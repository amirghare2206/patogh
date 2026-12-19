# PATOQ V14 — Host role completion R3

## Added
- Server-managed host menu CRUD and active public event menu.
- Reservation-linked preorders with stock locking, decrement, cancellation restore and idempotent retry.
- Cash-at-venue payment confirmation with confirmer and timestamp audit.
- Verified venue-specific feedback and server-computed aggregate reputation.
- Database-backed venue type catalog with admin-only management.
- Buyer booking flow menu selection and preorder creation after reservation confirmation.
- Host dashboard menu/order/reputation/catalog routes.
- Realtime pulses for menu, orders, feedback and catalog changes.

## Payment boundary
Online payment for menu orders is not enabled. The existing payment-create Edge Function and payment intent schema do not yet accept a venue-order purpose. Menu orders therefore use cash-at-venue and require explicit host confirmation. Do not treat them as online-paid orders.

## Validation
- Static host preflight: 50/50 checks passed.
- New SQL migration dollar-quote and parenthesis balance checked.
- ZIP integrity checked after packaging.
- Flutter build, PostgreSQL execution and Supabase Staging integration tests were not run in this environment.
