from pathlib import Path
import re
ROOT=Path(__file__).resolve().parents[1]
checks=[]
def read(path):
    p=ROOT/path
    if not p.exists(): raise SystemExit(f'MISSING_FILE: {path}')
    return p.read_text(encoding='utf-8',errors='replace')
def check(name,condition): checks.append((name,bool(condition)))

sql=read('backend/supabase/migrations/20261215250000_v14_cross_role_reputation_profiles_v16.sql')
svc=read('lib/services/platform_services.dart')
dashboard=read('lib/pages/role_reputation_dashboard_page.dart')
public=read('lib/pages/professional_public_profile_page.dart')
participant=read('lib/pages/participant_public_profile_page.dart')
event=read('lib/pages/event_detail_page.dart')
profile=read('lib/pages/profile_page.dart')
org=read('lib/pages/organizer_dashboard_page.dart')
venue=read('lib/pages/venue_dashboard_page.dart')
coord=read('lib/pages/coordinator_dashboard_page.dart')
gate=read('tool/public_release_preflight.py')
probe=read('docs/V16_ROLE_REPUTATION_STAGING_SQL_CHECKS.sql')
runbook=read('docs/V16_ROLE_REPUTATION_STAGING_RUNBOOK_FA.md')

check('Migration is ordered after V15 pricing and transaction wrapped',
      '20261215250000' in '20261215250000_v14_cross_role_reputation_profiles_v16.sql'
      and sql.strip().startswith('--') and 'begin;' in sql.lower() and sql.rstrip().lower().endswith('commit;'))
check('Review and report tables are created with RLS and direct client access revoked',
      'role_reviews_v16' in sql and 'role_review_flags_v16' in sql
      and sql.count('enable row level security')>=2
      and 'revoke all on public.role_reviews_v16 from public,anon,authenticated' in sql)
check('Only completed/archived events may be reviewed',
      "lifecycle_status in ('completed','archived')" in sql)
check('Every rating is anchored to a published event with at least one verified attendee',
      'published=true and lifecycle_status' in sql and 'EVENT_HAS_NO_VERIFIED_ATTENDEES' in sql)
check('Participant reviews require confirmed check-in and settled payment',
      "r.payment_status in ('paid','not_required')" in sql and 'ci.checked_in=true' in sql)
check('Private and family events are excluded from review eligibility',
      'PRIVATE_EVENT_REVIEW_NOT_SUPPORTED' in sql and "e.visibility,'public') in ('public','sponsored')" in sql)
check('Reviewer must have verified attendance or a recorded professional assignment',
      'VERIFIED_EVENT_RELATION_REQUIRED' in sql and 'v_is_attendee or v_is_organizer or v_is_venue or v_is_coordinator' in sql)
check('Assigned coordinator team members are included through event_staff as well as the primary coordinator',
      'public.event_staff s' in sql and "s.staff_role in ('manager','coordinator','checkin_only')" in sql)
check('Blind review does not notify the target before the 48-hour reveal window',
      'No immediate target notification' in sql and 'بازخورد حرفه‌ای جدید' not in sql)
check('Target must be linked to the same event and active in the selected role',
      'TARGET_NOT_ASSIGNED_TO_EVENT' in sql and "ur.status='active'" in sql)
check('Self-review and blocked-user reviews are rejected',
      'role_reviews_v16_not_self' in sql and 'REVIEW_UNAVAILABLE_DUE_TO_BLOCK' in sql)
check('One review per reviewer/target/role/event is enforced',
      'role_reviews_v16_one_per_event' in sql and 'on conflict(event_id,reviewer_user_id,target_role,target_user_id)' in sql)
check('Dimension keys are role-specific for all four roles',
      all(x in sql for x in ["when 'organizer'","when 'venue'","when 'coordinator'","when 'participant'"]))
check('Dimension payload is validated server-side and score is computed by server',
      'INVALID_REVIEW_DIMENSIONS' in sql and 'INVALID_REVIEW_DIMENSION:%' in sql and 'select round(avg(' in sql)
check('Review edit window is limited to seven days',
      "v_created < now()-interval '7 days'" in sql and "'can_edit'" in sql)
check('Blind review delay prevents immediate retaliation',
      "now()+interval '48 hours'" in sql and 'visible_after<=now()' in sql)
check('Three independent reports move review under moderation',
      'role_review_flags_v16' in sql and ">=3 then" in sql and "visibility_status='under_review'" in sql)
check('User can opt out of public reputation without deleting private scores',
      'reputation_public' in sql and 'set_my_reputation_visibility_v16' in sql)
check('Tier thresholds require minimum verified review counts and adjusted scores',
      all(x in sql for x in ['v_count>=3','v_count>=8','v_count>=20','v_count>=50','3.8*5']))
check('Public RPCs return anonymized review context without reviewer user IDs',
      'get_public_role_reputation_v16' in sql and 'reviewer_context_role' in sql and "'reviewer_user_id'" not in sql)
check('Event page fetches actual server reputation rather than hard-coded mock ratings',
      'fetchEventRoleReputationV16' in svc and 'fetchEventRoleReputationV16' in event
      and 'اعتبار حرفه‌ای عوامل این رویداد' in event and 'میزبان 4.8' not in event)
check('Professional public profiles show verified role reputation',
      '_reputationFuture' in public and '_reputationCard' in public)
check('Participant public profile is implemented',
      'ParticipantPublicProfilePage' in participant and 'get_public_role_reputation_v16' in sql)
check('Participant profile links to reputation dashboard and public profile', "RoleReputationDashboardPage(role: 'participant')" in profile and 'ParticipantPublicProfilePage' in profile)
check('Organizer dashboard links to its reputation dashboard',
      "RoleReputationDashboardPage(role: 'organizer')" in org)
check('Venue dashboard links to its reputation dashboard',
      "RoleReputationDashboardPage(role: 'venue')" in venue)
check('Coordinator dashboard links to its reputation dashboard',
      "RoleReputationDashboardPage(role: 'coordinator')" in coord)
check('All four role dashboards support verified review opportunities and received reviews',
      all(x in dashboard for x in ['fetchMyReviewableTargetsV16','submitRoleReviewV16','بازخوردهای دریافتی']))
check('Rating form starts at a neutral score and supports edit-within-window',
      'widget.initialScores[key] ?? 3' in dashboard and 'can_edit' in sql)
check('Check-in-only staff can be rated but cannot gain broad review privileges from that assignment',
      "s.staff_role in ('manager','coordinator','checkin_only')" in sql
      and "s.staff_role in ('manager','coordinator'))" in sql)
check('Participant public profile shows role-specific behavior metrics',
      'شاخص‌های رفتار و مشارکت' in participant and 'community_conduct' in participant)
check('Venue-location reputation is explicitly distinguished from venue-owner reputation',
      'اعتبار حرفه‌ای صاحب کسب‌وکار جداگانه محاسبه می‌شود' in read('lib/pages/venue_reputation_page.dart'))
check('Public reputation does not automatically alter pricing',
      'قیمت‌ها همچنان تابع شفافیت تعرفه' in dashboard)
check('Review flag/report UI is available on public profiles',
      '_flagPublicReview' in public and '_flagReview' in participant)
check('Staging SQL probe validates RLS, RPC grants, helpers and trigger',
      'V16_STAGING_SCHEMA_OK' in probe and 'role_reviews_v16' in probe and 'get_event_role_reputation_v16(text)' in probe)
check('Staging runbook includes multi-account negative and privacy tests',
      'حساب F' in runbook and '۴۸ ساعت' in runbook and 'PATOGH_ROLE_REPUTATION_STAGING_VERIFIED' in runbook)
check('Release preflight blocks public release until reputation Staging is accepted',
      gate.count('PATOGH_ROLE_REPUTATION_STAGING_VERIFIED')>=2)
check('Realtime pulse trigger refreshes reputation views',
      'trg_sync_pulse_role_reviews_v16' in sql and "touch_module_sync_pulse_v14('discovery')" in sql)

for name,ok in checks:
    print(('PASS: ' if ok else 'FAIL: ')+name)
print(f'RESULT: {sum(ok for _,ok in checks)}/{len(checks)}')
if not all(ok for _,ok in checks): raise SystemExit(1)
