#!/usr/bin/env python3
"""Static source guard for Patogh V14 Batch 4 (Stages 7 and 8).
This does not execute PostgreSQL, Flutter, Supabase Auth/RLS, or a live LLM call.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))

def read(rel):
    p = ROOT / rel
    return p.read_text(encoding="utf-8") if p.exists() else ""

stage7_path = ROOT / "backend/supabase/migrations/20261214200000_v14_discovery_assistant.sql"
stage8_path = ROOT / "backend/supabase/migrations/20261214210000_v14_chess_backgammon_engines.sql"
s7 = read("backend/supabase/migrations/20261214200000_v14_discovery_assistant.sql")
s8 = read("backend/supabase/migrations/20261214210000_v14_chess_backgammon_engines.sql")
edge = read("backend/supabase/functions/patogh-assistant/index.ts")
config_toml = read("backend/supabase/config.toml")
platform = read("lib/services/platform_services.dart")
app_config = read("lib/config/app_config.dart")
ai_page = read("lib/pages/ai_concierge_page.dart")
social_page = read("lib/pages/social_discovery_page.dart")
game_page = read("lib/pages/game_page.dart")
game_detail = read("lib/pages/game_detail_page.dart")
game_play = read("lib/pages/game_room_play_page.dart")
services_hub = read("lib/pages/services_hub_page.dart")
ecosystem_hub = read("lib/pages/ecosystem_hub_page.dart")

for path, sql, label in [(stage7_path,s7,"Stage 7 discovery/assistant"),(stage8_path,s8,"Stage 8 game engines")]:
    check(f"{label} migration exists", path.exists())
    check(f"{label} migration transaction", sql.lstrip().lower().startswith("--") and "begin;" in sql[:700].lower() and sql.rstrip().lower().endswith("commit;"))
    check(f"{label} dollar quotes balanced", sql.count("$$") % 2 == 0, f"count={sql.count('$$')}")
    check(f"{label} parentheses balanced", sql.count("(") == sql.count(")"), f"open={sql.count('(')} close={sql.count(')')}")

stage7_functions = [
    "consume_patogh_assistant_quota_v14",
    "discover_experiences_v14",
    "record_discovery_interaction_v14",
]
for fn in stage7_functions:
    m = re.search(rf"create or replace function public\.{fn}\b(.*?)(?=\ncreate or replace function|\nrevoke all on function|\ncommit;)", s7, re.S|re.I)
    body = m.group(1).lower() if m else ""
    check(f"Stage 7 RPC {fn} defined", bool(m))
    check(f"Stage 7 RPC {fn} SECURITY DEFINER", "security definer" in body)
    check(f"Stage 7 RPC {fn} pinned search_path", "set search_path" in body)
    check(f"Stage 7 RPC {fn} authenticated grant", f"grant execute on function public.{fn}" in s7)

check("server-side Batch 4 feature flag defaults off", "values('batch4',false)" in s7 and "patogh_feature_flags_v14" in s7)
check("discovery interactions table has RLS", "alter table public.discovery_interactions_v14 enable row level security" in s7)
check("assistant quota table has RLS", "alter table public.patogh_assistant_usage_v14 enable row level security" in s7)
check("direct client access to discovery interaction table revoked", "revoke all on public.discovery_interactions_v14 from public,anon,authenticated" in s7)
check("direct client access to assistant quota table revoked", "revoke all on public.patogh_assistant_usage_v14 from public,anon,authenticated" in s7)
check("daily AI quota capped at 20", "request_count between 0 and 20" in s7 and "request_count<20" in s7)
check("discovery event source is published and approved", "e.published=true" in s7 and "e.approval_status='approved'" in s7)
check("discovery event lifecycle filtered", "e.lifecycle_status in ('published','booking_open')" in s7)
check("discovery private/invite-only events excluded", "coalesce(e.access_type,'public')='public'" in s7 and "coalesce(e.visibility,'public')='public'" in s7)
check("discovery age and gender constraints applied", "e.min_age" in s7 and "e.max_age" in s7 and "e.gender_policy" in s7 and "e.women_only" in s7)
check("discovery respects persisted event policies", "left join public.event_policies_v14 ep" in s7 and "ep.gender_policy" in s7 and "ep.attendance_mode" in s7)
check("discovery city and interest scoring present", "v_city" in s7 and "v_interests" in s7 and "least(35" in s7)
check("discovery price and capacity filtering present", "p_max_price" in s7 and "e.capacity" in s7 and "e.reserved_count" in s7)
check("discovery blocks mutually blocked hosts", "public.user_blocks" in s7 and "b.blocker_id=e.host_id" in s7)
check("discovery includes only active venue profiles", "public.venue_profiles vp" in s7 and "ur.role='venue' and ur.status='active'" in s7)
check("discovery omits exact address and contact phone", "exact_address" not in s7 and "contact_phone" not in s7)
check("hide interaction persisted and excluded", "p_action not in ('view','hide')" in s7 and "di.action='hide'" in s7)
check("discovery returns explanation reasons", "'reasons',to_jsonb(reasons)" in s7)
check("discovery indexes created", "patogh_events_discovery_v14_idx" in s7 and "venue_profiles_discovery_city_v14_idx" in s7)

check("assistant edge function exists", bool(edge))
check("assistant edge function requires verified user", "userClient.auth.getUser()" in edge and "AUTH_REQUIRED" in edge)
check("assistant edge calls personalized discovery RPC", 'rpc("discover_experiences_v14"' in edge)
check("assistant external model requires explicit consent", "allow_ai_processing" in edge and "if (allowAi && Deno.env.get(\"OPENAI_API_KEY\")?.trim())" in edge)
check("assistant sends only request and public result summaries", "available_items: safeItems" in edge and "public_image_paths" not in edge[edge.find("async function generateAnswer"):edge.find("Deno.serve")])
safe_block = edge[edge.find("const safeItems"):edge.find("const response", edge.find("const safeItems"))]
check("assistant model payload excludes exact address, phone and coordinates", all(term not in safe_block for term in ["address", "contact_phone", "latitude", "longitude"]))
check("assistant does not use service-role key", "SUPABASE_SERVICE_ROLE_KEY" not in edge)
check("assistant output ids restricted to source results", "items.some((item) => item.id === id)" in edge)
check("assistant has deterministic fallback", "fallbackAnswer" in edge and "temporarily_unavailable" in edge)
check("assistant rate limit RPC called before model", "consume_patogh_assistant_quota_v14" in edge)
check("assistant model key is environment-only", "Deno.env.get(\"OPENAI_API_KEY\")" in edge)
check("assistant function requires JWT in config", "[functions.patogh-assistant]\nverify_jwt = true" in config_toml)
check("assistant function returns privacy notice", "داده پروفایل، تلفن و نشانی دقیق ارسال نمی‌شود" in edge)

stage8_functions = [
    "v14_chess_square", "v14_chess_piece_at", "v14_chess_is_attacked",
    "v14_chess_in_check", "v14_chess_try_move", "v14_chess_has_legal_move",
    "v14_chess_insufficient_material", "v14_backgammon_apply_move",
    "v14_backgammon_max_plays", "create_game_room_v14", "join_game_room_v14",
    "get_game_state_v14", "submit_game_action_v14",
]
for fn in stage8_functions:
    check(f"Stage 8 engine function {fn} defined", f"function public.{fn}" in s8)
    m = re.search(rf"create or replace function public\.{fn}\b(.*?)(?=\ncreate or replace function|\nrevoke all on function|\ncommit;)", s8, re.S|re.I)
    body = m.group(1).lower() if m else ""
    check(f"Stage 8 function {fn} pins search_path", "set search_path" in body)
for fn in ["get_game_state_v14", "submit_game_action_v14"]:
    m = re.search(rf"create or replace function public\.{fn}\b(.*?)(?=\ncreate or replace function|\nrevoke all on function|\ncommit;)", s8, re.S|re.I)
    check(f"Stage 8 RPC {fn} SECURITY DEFINER", bool(m and "security definer" in m.group(1).lower()))

for rule, token in [
    ("chess castling", "illegal_castling"),
    ("chess en-passant", "invalid_en_passant"),
    ("chess promotion", "invalid_promotion"),
    ("chess king safety", "king_would_be_in_check"),
    ("chess checkmate", "checkmate"),
    ("chess stalemate", "stalemate"),
    ("chess 50-move draw", "fifty_move_rule"),
    ("chess 75-move draw", "seventy_five_move_rule"),
    ("chess threefold repetition", "threefold_repetition"),
    ("chess fivefold repetition", "fivefold_repetition"),
    ("chess insufficient material", "insufficient_material"),
    ("backgammon bar entry", "bar_must_enter_first"),
    ("backgammon hitting", "v_hit:=true"),
    ("backgammon blocked points", "point_blocked"),
    ("backgammon bearing off", "not_all_checkers_in_home"),
    ("backgammon overshoot", "overshoot_not_allowed"),
    ("backgammon maximize dice", "BACKGAMMON_MUST_MAXIMIZE_DICE"),
    ("backgammon higher die", "BACKGAMMON_MUST_USE_HIGHER_DIE"),
    ("backgammon doubles", "jsonb_build_array(v_die,v_die,v_die,v_die)"),
    ("backgammon 15 checkers win", "off->>(v_seat-1))::integer,0)>=15"),
]:
    check(f"Engine rule: {rule}", token in s8)

check("chess initial board is seeded", "'a1','R'" in s8 and "'e8','k'" in s8)
chess_init = re.search(r"v_board:=jsonb_build_object\((.*?)\);", s8, re.S)
chess_keys = re.findall(r"'([a-h][1-8])'", chess_init.group(1)) if chess_init else []
check("chess initial board contains 32 unique pieces", len(chess_keys) == 32 and len(set(chess_keys)) == 32)
check("backgammon 24-point initial board is seeded", "jsonb_build_array(-2,0,0,0,0,5,0,3,0,0,0,-5,5,0,0,0,-3,0,-5,0,0,0,0,2)" in s8)
bg_init = re.search(r"jsonb_build_array\((-2,0,0,0,0,5,0,3,0,0,0,-5,5,0,0,0,-3,0,-5,0,0,0,0,2)\)", s8)
bg_values = [int(value) for value in bg_init.group(1).split(',')] if bg_init else []
check("backgammon initial board has 24 points and 15 checkers per side", len(bg_values) == 24 and sum(x for x in bg_values if x > 0) == 15 and sum(-x for x in bg_values if x < 0) == 15)
check("legacy unavailable chess/backgammon states reset", "game_state->>'status'='engine_unavailable'" in s8)
check("server-side game feature flag applies only to chess/backgammon", "v_room.game_type in ('chess','backgammon') and not exists" in s8)
check("game creation and joining obey server feature flag", "p_game_type in ('chess','backgammon') and not exists" in s8 and "v_room.game_type in ('chess','backgammon') and not exists" in s8)
check("game state activation read is serialized", "from public.game_room_states where room_id=v_room.id for update" in s8)
check("game room row locked for each action", "from public.game_rooms where room_code=trim(p_room_code) for update" in s8)
check("game state row locked for each action", "from public.game_room_states where room_id=v_room.id for update" in s8)
check("game actions require room membership", "ROOM_MEMBERSHIP_REQUIRED" in s8)
check("game move engine only exposes room RPCs", "grant execute on function public.get_game_state_v14(text) to authenticated" in s8 and "grant execute on function public.submit_game_action_v14(text,jsonb) to authenticated" in s8)
check("engine helper execution revoked", "revoke all on function public.v14_chess_try_move" in s8 and "revoke all on function public.v14_backgammon_apply_move" in s8)

for fn in ["discoverExperiencesV14","recordDiscoveryInteractionV14","askPatoghAssistantV14"]:
    check(f"Dart PlatformServices {fn}", fn in platform)
check("AI concierge has explicit AI consent", "_allowAiProcessing" in ai_page and "allowAiProcessing: _allowAiProcessing" in ai_page)
check("AI concierge shows real event and venue recommendations", "ProfessionalPublicProfilePage" in ai_page and "EventDetailPage" in ai_page)
check("AI concierge supports hide preference", "recordDiscoveryInteractionV14" in ai_page and "action: 'hide'" in ai_page)
check("social discovery reads server profile suggestions", "fetchSuggestedProfilesV14" in social_page)
check("social discovery reads server experience recommendations", "discoverExperiencesV14" in social_page)
check("social discovery warns against assuming contact consent", "به معنی رضایت آن‌ها برای گفت‌وگو" in social_page)
check("chess client board submits move intents", "Widget _chess" in game_play and "'type': 'move'" in game_play and "'promotion'" in game_play)
check("backgammon client board submits source and die", "Widget _backgammon" in game_play and "'from':_selectedBackgammonPoint,'die':die" in game_play)
check("game UI supports draw offer and resignation", "offer_draw" in game_play and "accept_draw" in game_play and "'type': 'resign'" in game_play)
check("chess/backgammon are gated until Batch 4 Staging", "batch4ServicesEnabled" in game_page and "_engineReady" in game_detail)
check("service hub gates Batch 4 pages", "requiresBatch4" in services_hub and "batch4ServicesEnabled" in services_hub)
check("ecosystem hub gates Batch 4 pages", "AppConfig.isStaging && AppConfig.batch4ServicesEnabled" in ecosystem_hub)
check("Batch 4 feature gate defaults false", "PATOGH_V14_BATCH4_SERVICES_ENABLED" in app_config and "defaultValue: false" in app_config)

passed = sum(ok for _,ok,_ in checks)
for name,ok,detail in checks:
    print(f"{'PASS' if ok else 'FAIL'} | {name}" + (f" | {detail}" if detail else ""))
print(f"\nRESULT: {passed}/{len(checks)} static checks passed")
if passed != len(checks):
    sys.exit(1)
