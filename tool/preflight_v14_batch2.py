#!/usr/bin/env python3
"""Static source guard for Patogh V14 Batch 2; not a PostgreSQL/Flutter runtime test."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(name: str, ok: bool, detail: str = ""):
    checks.append((name, bool(ok), detail))

migration = ROOT / "backend/supabase/migrations/20261214170000_v14_surprise_payments_golrizon.sql"
sql = migration.read_text(encoding="utf-8") if migration.exists() else ""
edge = ROOT / "backend/supabase/functions"
platform = (ROOT / "lib/services/platform_services.dart").read_text(encoding="utf-8")
v10 = (ROOT / "lib/state/v10_state.dart").read_text(encoding="utf-8")
v9 = (ROOT / "lib/state/v9_state.dart").read_text(encoding="utf-8")
surprise_ui = (ROOT / "lib/pages/surprise_page.dart").read_text(encoding="utf-8")
golrizon_ui = (ROOT / "lib/pages/golrizon_page.dart").read_text(encoding="utf-8")
admin_ui = (ROOT / "lib/pages/admin/admin_golrizon_page.dart").read_text(encoding="utf-8")
private_ui = (ROOT / "lib/pages/private_events_page.dart").read_text(encoding="utf-8")
payment_return_ui = (ROOT / "lib/pages/payment_return_page.dart").read_text(encoding="utf-8")
app = (ROOT / "lib/app.dart").read_text(encoding="utf-8")
config = (ROOT / "backend/supabase/config.toml").read_text(encoding="utf-8")

check("migration exists", migration.exists())
check("migration has balanced dollar quotes", sql.count("$$") % 2 == 0, f"dollar_quotes={sql.count('$$')}")
check("migration has transaction wrapper", "begin;" in sql[:400].lower() and sql.rstrip().endswith("commit;"))
for fn in [
    "create_surprise_plan_v14", "list_my_surprises_v14", "list_my_surprise_invites_v14",
    "invite_surprise_companion_v14", "respond_surprise_invite_v14", "list_surprise_members_v14",
    "remove_surprise_companion_v14", "update_surprise_companion_role_v14",
    "add_surprise_item_v14", "list_surprise_items_v14", "reveal_surprise_v14",
    "create_payment_intent_v14", "attach_payment_provider_v14", "finalize_payment_intent_v14",
    "fail_payment_intent_v14", "expire_payment_intents_v14", "create_golrizon_campaign_v14",
    "review_golrizon_campaign_v14", "close_golrizon_campaign_v14", "list_golrizon_campaigns_v14",
    "create_golrizon_settlement_v14", "list_golrizon_settlements_v14", "transition_golrizon_settlement_v14",
    "list_private_events_v14",
]:
    check(f"SQL RPC {fn}", f"function public.{fn}" in sql)

check("surprise target hidden until reveal", "target_user_id=auth.uid() and status='revealed' and hidden_from_target=false" in sql)
check("surprise phone invitation normalization", "normalize_phone_v14(p_phone)" in sql and "invitee_phone" in sql)
check("surprise member role boundaries", all(x in sql for x in ["'cohost'", "'collaborator'", "'guest'"]))
check("surprise direct writes revoked", "revoke insert,update,delete on public.surprise_plans,public.surprise_members,public.surprise_items" in sql)
check("payment intents idempotent", "unique(user_id,idempotency_key)" in sql)
check("payment ledger append-only to clients", "revoke all on public.payment_intents_v14,public.payment_ledger_v14 from public,anon,authenticated" in sql)
check("payment RPC service-role-only", "grant execute on function public.create_payment_intent_v14" in sql and "to service_role" in sql)
check("payment client cannot write paid status", "revoke all on public.payment_intents_v14,public.payment_ledger_v14" in sql)
check("event amount server-derived", "v_amount:=v_event.price" in sql.replace(" ", ""), "event branch computes price from patogh_events")
check("private event publication amount server-derived", "v_pricing.base_publish_fee" in sql and "private_event_publications" in sql)
check("Golrizon pending amount reserved", "v_campaign.goal_amount-v_campaign.raised_amount-v_pending" in sql)
check("Golrizon settlement requires admin", "if auth.uid() is null or not public.is_admin() then raise exception 'ADMIN_REQUIRED'" in sql)
check("Golrizon event-seat funds not cash-settled", "EVENT_SEAT_FUNDS_ARE_EARMARKED" in sql)
check("settlement requires transfer receipt", "TRANSFER_REFERENCE_REQUIRED" in sql)

for name in ["payment-create", "payment-callback", "payment-status", "payment-verify", "expire-payment-intents"]:
    check(f"Edge function {name}", (edge / name / "index.ts").exists())
create_fn = (edge / "payment-create/index.ts").read_text(encoding="utf-8")
callback_fn = (edge / "payment-callback/index.ts").read_text(encoding="utf-8")
status_fn = (edge / "payment-status/index.ts").read_text(encoding="utf-8")
verify_fn = (edge / "payment-verify/index.ts").read_text(encoding="utf-8")
check("payment create validates JWT user", "auth.getUser()" in create_fn and "authorization" in create_fn.lower())
check("payment create uses service RPC", 'rpc("create_payment_intent_v14"' in create_fn)
check("payment redirect restricted to HTTPS and allowlist", 'url.protocol !== "https:"' in create_fn and "PAYMENT_PROVIDER_ALLOWED_HOSTS" in create_fn)
check("callback verifies with provider API", "verifyProvider" in callback_fn and "PAYMENT_PROVIDER_VERIFY_URL" in callback_fn)
check("callback finalizes only after verification", 'rpc("finalize_payment_intent_v14"' in callback_fn and "p_verified: verified" in callback_fn)
check("payment status is owner-bound", 'eq("user_id", userData.user.id)' in status_fn)
check("legacy client verification disabled", "CLIENT_VERIFICATION_REMOVED" in verify_fn and "status: 410" in verify_fn)
check("production payment requires explicit server approval", "PAYMENT_PRODUCTION_APPROVED" in create_fn)
check("expiry worker requires secret", "PATOGH_PAYMENT_EXPIRY_SECRET" in (edge / "expire-payment-intents/index.ts").read_text(encoding="utf-8"))
for section in ["[functions.payment-create]", "[functions.payment-callback]", "[functions.payment-status]", "[functions.expire-payment-intents]"]:
    check(f"config {section}", section in config)

for fn in ["fetchMySurprisesV14", "inviteSurpriseCompanionV14", "respondSurpriseInviteV14", "createGolrizonCampaignV14", "createGolrizonSettlementV14", "createPrivateEventPublicationPayment", "createGolrizonContributionPayment", "fetchPaymentStatusV14"]:
    check(f"Dart service {fn}", fn in platform)
check("V10State remote surprise/Golrizon", "loadRemoteData" in v10 and "startContribution" in v10 and "transitionSettlement" in v10)
check("V9State reads private publication status", "publicationStatus:" in v9 and "publicationAmount:" in v9)
check("surprise UI has invite response and member management", "پذیرش و همکاری" in surprise_ui and "مدیریت همراهان" in surprise_ui and "حذف همراه" in surprise_ui)
check("Golrizon UI uses secure payment status", "createGolrizonContributionPayment" in platform and "fetchPaymentStatusV14" in golrizon_ui)
check("admin UI supports settlement lifecycle", all(x in admin_ui for x in ["ثبت درخواست تسویه", "تأیید تسویه", "ثبت انتقال وجه انجام‌شده"]))
check("private event UI payment uses server intent", "createPrivateEventPublicationPayment" in private_ui and "fetchPaymentStatusV14" in private_ui)
check("web payment return route resolves server status", "fetchPaymentStatusV14" in payment_return_ui and "Uri.base.queryParameters['intent_id']" in app)

passed = sum(ok for _, ok, _ in checks)
for name, ok, detail in checks:
    print(f"{'PASS' if ok else 'FAIL'} | {name}" + (f" | {detail}" if detail else ""))
print(f"\nRESULT: {passed}/{len(checks)} static checks passed")
if passed != len(checks):
    sys.exit(1)
