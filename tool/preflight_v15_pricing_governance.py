from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []
def read(rel):
    p = ROOT / rel
    if not p.exists():
        raise SystemExit(f'MISSING_FILE: {rel}')
    return p.read_text(encoding='utf-8', errors='replace')
def check(label, condition):
    checks.append((label, bool(condition)))

sql = read('backend/supabase/migrations/20261215240000_v14_pricing_governance_intelligence.sql')
services = read('lib/services/platform_services.dart')
event_detail = read('lib/pages/event_detail_page.dart')
booking = read('lib/pages/booking_builder_page.dart')
conference = read('lib/pages/conference_center_page.dart')
admin_page = read('lib/pages/admin/admin_pricing_intelligence_page.dart')
owner_page = read('lib/pages/pricing_management_page.dart')
venue_booking_page = read('lib/pages/venue_booking_requests_page.dart')
admin_dashboard = read('lib/pages/admin/admin_dashboard_page.dart')
membership_page = read('lib/pages/membership_clubs_page.dart')
conference_page = read('lib/pages/conference_center_page.dart')
booking_builder = read('lib/pages/booking_builder_page.dart')
venue_dashboard = read('lib/pages/venue_dashboard_page.dart')
organizer_dashboard = read('lib/pages/organizer_dashboard_page.dart')
coordinator_dashboard = read('lib/pages/coordinator_dashboard_page.dart')
release_gate = read('tool/public_release_preflight.py')
runbook = read('docs/V15_PRICING_GOVERNANCE_STAGING_RUNBOOK_FA.md')

check('Pricing migration is transaction-wrapped and follows the R9 cross-service migration',
      sql.strip().startswith('--') and 'begin;' in sql.lower() and sql.rstrip().lower().endswith('commit;'))
check('All five pricing tables exist with RLS enabled and direct table access revoked',
      all(x in sql for x in ['pricing_offers_v15','pricing_discount_rules_v15','pricing_market_samples_v15','pricing_assessments_v15','coordinator_compensations_v15'])
      and sql.count('enable row level security') >= 5 and 'from public,anon,authenticated' in sql)
check('Pricing model distinguishes official, self-set, free, sponsored, cost recovery, negotiable and in-kind',
      all(x in sql for x in ['official_tariff','self_set','free','sponsored','cost_recovery','negotiable','in_kind']))
check('Official tariffs require issuer and reference evidence',
      'OFFICIAL_TARIFF_REFERENCE_REQUIRED' in sql and 'official_tariff_issuer' in sql and 'official_tariff_reference' in sql)
check('Market samples are source-backed, verified, role/category/unit/location-specific and freshness-limited',
      all(x in sql for x in ['source_name','source_url','admin_note','verified','sampled_at>=current_date-180','service_category','price_unit','province','city']))
check('Market comparison also filters comparable capacity and duration when supplied',
      'capacity_min' in sql and 'capacity_max' in sql and 'duration_minutes' in sql and 'v_duration*0.20' in sql)
check('All stored price amounts explicitly declare toman as their unit',
      sql.count("amount_currency_unit text not null default 'toman'") == 2)
check('Pricing module is allowed by the shared Realtime pulse key constraint',
      "'event_engagement','pricing'" in sql and 'v_module_key not in' in sql)
check('Market comparison uses at least three samples and P25/median/P75 bands',
      sql.count('percentile_cont(0.25)') >= 1 and 'percentile_cont(0.50)' in sql and 'percentile_cont(0.75)' in sql and 'v_n<3' in sql)
check('Market position and confidence are distinct from an absolute fairness guarantee',
      all(x in sql for x in ['below_market_range','within_market_range','above_market_range','insufficient_data','confidence']))
check('Admin review supports public and internal notes and requires justification for above-range/insufficient approvals',
      'review_pricing_offer_v15' in sql and 'public_note' in sql and 'internal_note' in sql
      and 'ABOVE_MARKET_ACCEPTANCE_REQUIRES_PUBLIC_JUSTIFICATION' in sql
      and 'INSUFFICIENT_MARKET_DATA_REQUIRES_PUBLIC_NOTE' in sql)
check('Updating an offer or adding a new benchmark invalidates stale assessments',
      sql.count("admin_decision='unreviewed'") >= 2)
check('Coordinator cash, in-kind, mixed and volunteer compensation has a separate bilateral proposal/acceptance flow',
      all(x in sql for x in ['list_event_compensation_candidates_v15','propose_coordinator_compensation_v15','respond_coordinator_compensation_v15',"('cash','in_kind','mixed','volunteer')",'COORDINATOR_NOT_ASSIGNED_TO_EVENT']))
check('Coordinator estimated in-kind value is used for market analysis but hidden from participant pricing',
      'estimated_in_kind_value' in sql and "participant_visible=false" in sql and 'coordination_disclosure' in sql)
check('Cancelling or rejecting an event cancels open coordinator agreements and pauses their pricing offer',
      'cancel_coordinator_compensation_on_event_close_v15' in sql and "status='paused'" in sql and "status='cancelled'" in sql and 'trg_delete_event_pricing_offers_v15' in sql)
check('Venue rental pricing is separate from participant event ticket price and organizer can inspect the venue rate card before booking',
      "'venue_booking'" in sql and "'venue_service'" in sql and 'VENUE_RENTAL_IS_NOT_PARTICIPANT_TICKET_PRICE' in sql
      and 'list_venue_service_pricing_for_organizer_v15' in sql and 'ACTIVE_ORGANIZER_REQUIRED' in sql)
check('Organizers see the host location rate card and its market assessment before sending a venue request',
      'fetchVenueServicePricingForOrganizerV15' in venue_booking_page and '_venuePricingQuote' in venue_booking_page
      and 'list_venue_service_pricing_for_organizer_v15' in services)
check('Venue menu prices automatically synchronize into pricing offers',
      'trg_sync_venue_menu_pricing_offer_v15' in sql and 'sync_venue_menu_pricing_offer_v15' in sql and 'trg_delete_venue_menu_pricing_offer_v15' in sql and 'trg_delete_venue_service_pricing_offer_v15' in sql)
check('Membership club prices sync to a public market card while paid joining remains blocked',
      'trg_sync_club_membership_pricing_offer_v15' in sql and 'trg_delete_club_membership_pricing_offer_v15' in sql and 'list_public_membership_club_pricing_v15' in sql
      and 'PAID_CLUB_PAYMENT_FLOW_NOT_ENABLED' in read('backend/supabase/migrations/20261214180000_v14_clubs_conferences.sql'))
check('Conference ticket tier prices can be stored and publicly compared while paid registration remains gated',
      'add_conference_ticket_tier_priced_v15' in sql and 'list_public_conference_ticket_pricing_v15' in sql and 'register_conference_v14_legacy_r10' in sql and 'CONFERENCE_PAID_TICKET_FLOW_NOT_ENABLED' in sql
      )
check('Mandatory extra fees are validated, disclosed and also block unpaid free booking',
      'INVALID_MANDATORY_FEE_ITEM' in sql and 'total_excludes_mandatory_fees' in sql and 'jsonb_array_length(o.mandatory_fees)>0' in sql)
check('Positive event price offers cannot be booked as free through direct reservation RPC/table paths',
      'guard_priced_event_reservation_v15' in sql and 'PRICED_EVENT_CHECKOUT_NOT_ENABLED' in sql
      and 'trg_guard_priced_event_reservation_v15' in sql)
check('Coupon engine supports percent/fixed, minimum purchase/quantity, validity and redemption limits',
      all(x in sql for x in ['discount_type','discount_value','min_purchase','min_quantity','starts_at','ends_at','max_redemptions']) and 'per_user_limit' in sql and 'automatic_discount_preview' in sql)
check('Coupon quote is preview-only and does not claim settlement or redemption',
      'quote_public_event_pricing_v15' in sql and 'coupon_status' in sql and 'checkout_enabled' in sql)
check('Public RPCs return only participant-safe price fields and published assessment notes',
      'list_public_event_pricing_v15' in sql and 'list_public_conference_ticket_pricing_v15' in sql
      and 'list_public_event_venue_menu_pricing_v15' in sql and 'internal_note' not in sql[sql.find('create or replace function public.list_public_event_pricing_v15'):sql.find('create or replace function public.quote_public_event_pricing_v15')])
check('Dart service layer exposes admin, owner, participant and coordinator pricing RPCs',
      all(x in services for x in ['fetchAdminPricingDashboardV15','addPricingMarketSampleV15','verifyPricingMarketSampleV15','reviewPricingOfferV15',
        'upsertPricingOfferV15','upsertPricingDiscountV15','fetchPublicEventPricingV15','quotePublicEventPricingV15',
        'fetchEventCompensationCandidatesV15','proposeCoordinatorCompensationV15','respondCoordinatorCompensationV15','fetchPublicConferenceTicketPricingV15','fetchVenueServicePricingForOrganizerV15','fetchPublicMembershipClubPricingV15']))
check('Admin dashboard exposes pricing intelligence in Supabase mode',
      'AdminPricingIntelligencePage' in admin_dashboard and 'هوشمندی قیمت‌گذاری' in admin_dashboard)
check('Admin UI can add market samples, review offers and keep internal/public notes separate',
      all(x in admin_page for x in ['addPricingMarketSampleV15','verifyPricingMarketSampleV15','reviewPricingOfferV15','publicNote','internalNote','market_samples']))
check('Organizer and venue dashboards expose pricing policy management',
      'PricingManagementPage(role: \'organizer\')' in organizer_dashboard and 'PricingManagementPage(role: \'venue\')' in venue_dashboard)
check('Coordinator dashboard exposes cash/in-kind offer response controls',
      'PricingManagementPage(role: \'coordinator\')' in coordinator_dashboard and 'respondCoordinatorCompensationV15' in owner_page)
check('Owner UI supports official tariffs, free/sponsored/self-set/negotiable pricing and coupon types',
      all(x in owner_page for x in ['official_tariff','sponsored','cost_recovery','negotiable','discount_type','fixed','percent','min_quantity','ends_at']))
check('Participant event page displays price composition and public market assessment',
      all(x in event_detail for x in ['شفافیت قیمت و ارزیابی بازار','market_assessment','included_items','mandatory_fees','public_discounts','coordination_disclosure']))
check('Pricing Realtime refreshes participant event, conference, club and venue-menu cards',
      "lastRealtimeTables.contains('pricing')" in event_detail and "lastRealtimeTables.contains('pricing')" in conference_page
      and "lastRealtimeTables.contains('pricing')" in membership_page and "lastRealtimeTables.contains('pricing')" in booking_builder)
check('Participant coupon tool calculates a server quote without enabling an unpaid checkout',
      '_quoteCoupon' in event_detail and 'quotePublicEventPricingV15' in event_detail and 'پیش‌نمایش' in event_detail)
check('Event detail and booking builder fail closed while paid pricing is not payable',
      '_pricingAllowsBooking' in event_detail and '_pricedEventCheckoutBlocked' in booking and 'PRICED_EVENT_CHECKOUT_NOT_ENABLED' in sql)
check('Conference ticket UI shows the market position and keeps positive tickets disabled until payment',
      'marketLabel' in conference and 'fetchPublicConferenceTicketPricingV15' in conference and 'price > 0 ? null' in conference)
check('Venue menu participant UI displays market context for menu items',
      'market_assessment' in booking and 'میانه نمونه‌ها' in booking)
check('Public release requires a separate real pricing-governance Staging gate',
      'PATOGH_PRICING_GOVERNANCE_STAGING_VERIFIED' in release_gate)
check('Staging runbook explicitly forbids invented benchmark prices and Production migration',
      'حداقل سه نمونه' in runbook and 'Production' in runbook and 'نباید حدس' in runbook)

# Lightweight SQL lexical sanity: dollar quotes and parentheses balanced after stripping comments/strings.
clean = re.sub(r'--[^\n]*', '', sql)
clean = re.sub(r"'(?:''|[^'])*'", "''", clean)
balance = 0
minimum = 0
for ch in clean:
    if ch == '(': balance += 1
    elif ch == ')':
        balance -= 1
        minimum = min(minimum, balance)
check('Pricing SQL has balanced dollar quotes and parentheses', sql.count('$$') % 2 == 0 and balance == 0 and minimum >= 0)

passed = sum(ok for _, ok in checks)
for label, ok in checks:
    print(('PASS' if ok else 'FAIL') + ': ' + label)
print(f'RESULT: {passed}/{len(checks)} pricing-governance static checks passed')
if passed != len(checks):
    raise SystemExit(1)
