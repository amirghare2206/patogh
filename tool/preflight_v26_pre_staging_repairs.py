#!/usr/bin/env python3
"""Static guardrails for V26 pre-Staging cross-role repairs."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(name, ok):
    checks.append((name, bool(ok)))

v26 = (ROOT / "backend/supabase/migrations/20261217233000_v26_pre_staging_cross_role_realtime.sql").read_text(encoding="utf-8")
v25 = (ROOT / "backend/supabase/migrations/20261217230000_v25_market_readiness_attendance_reputation.sql").read_text(encoding="utf-8")
v24 = (ROOT / "backend/supabase/migrations/20261217210000_v24_five_role_integration_hardening.sql").read_text(encoding="utf-8")
admin_moderation = (ROOT / "lib/pages/admin/admin_moderation_page.dart").read_text(encoding="utf-8")
event_detail = (ROOT / "lib/pages/event_detail_page.dart").read_text(encoding="utf-8")
feedback = (ROOT / "lib/pages/post_event_feedback_page.dart").read_text(encoding="utf-8")
feedback_center = (ROOT / "lib/pages/feedback_center_page.dart").read_text(encoding="utf-8")
enterprise = (ROOT / "lib/pages/enterprise_page.dart").read_text(encoding="utf-8")
sponsorship = (ROOT / "lib/pages/sponsorship_page.dart").read_text(encoding="utf-8")
app_state = (ROOT / "lib/state/app_state.dart").read_text(encoding="utf-8")

check("V26 migration is transaction-wrapped", v26.lstrip().startswith("--") and "begin;" in v26[:500] and v26.rstrip().endswith("commit;"))
check("Moderation reports emit social Realtime pulse", "'moderation_reports','social'" in v26 and "contains('social')" in admin_moderation)
check("Admin moderation page subscribes and disposes listener", "appState.addListener(_onSharedDataChanged)" in admin_moderation and "appState.removeListener(_onSharedDataChanged)" in admin_moderation)
check("Enterprise requests and proposals emit enterprise pulses", "'corporate_requests','enterprise'" in v26 and "'corporate_proposals','enterprise'" in v26)
check("Organization membership changes emit enterprise pulse", "'organizations','enterprise'" in v26 and "'organization_members','enterprise'" in v26)
check("Sponsor and invitation changes emit sponsorship pulses", all(x in v26 for x in ["'sponsors','sponsorship'","'event_sponsorships','sponsorship'","'sponsored_invitations','sponsorship'"]))
check("Enterprise UI refreshes from enterprise pulse", "lastRealtimeTables.contains('organizations')" in enterprise and "'enterprise': 'organizations'" in app_state)
check("Sponsorship UI refreshes from sponsorship pulse", "lastRealtimeTables" in sponsorship and "'sponsorship': 'event_sponsorships'" in app_state)
check("Legacy corporate proposal owner receives status notification", "notify_legacy_corporate_proposal_owner_v26" in v26 and "new.proposer_user_id is not null" in v26)
check("Connected builds never show local seeded popularity", "AppConfig.useSupabase ? null : appState.popularityForEvent(event.id)" in event_detail)
check("Feedback center requires explicit self attendance", "row['self_checked_in'] == true" in feedback_center and "containsKey('self_checked_in')" not in feedback_center)
check("Post-event feedback requires explicit self attendance", "row['self_checked_in'] == true" in feedback and "containsKey('self_checked_in')" not in feedback)
check("Admin pickup contact details remain redacted", "case when p_role='admin' then '[]'::jsonb else pickup_contacts end" in v24)
check("V25 still provides atomic feedback bundle", "submit_event_feedback_bundle_v25" in v25 and "committed',true" in v25)
check("V25 Realtime function supports all V26 module keys", all(k in v25 for k in ["'social'","'enterprise'","'sponsorship'","'role_reviews'"]))

# Basic lexical balance checks catch accidental truncation without pretending to parse PostgreSQL.
for label, source in [("V26", v26)]:
    check(f"{label} dollar quote count is balanced", source.count("$$") % 2 == 0)
    check(f"{label} parentheses are balanced", source.count("(") == source.count(")"))
    check(f"{label} has no escaped literal newline", r"\n" not in source)

failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("PASS" if ok else "FAIL") + " | " + name)
print(f"RESULT: {len(checks)-len(failed)}/{len(checks)} checks passed")
sys.exit(1 if failed else 0)
