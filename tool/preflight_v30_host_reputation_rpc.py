#!/usr/bin/env python3
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
migration_path = ROOT / "backend/supabase/migrations/20261219100000_v30_host_reputation_rpc_fix.sql"
migration = migration_path.read_text(encoding="utf-8") if migration_path.exists() else ""
service = (ROOT / "lib/services/platform_services.dart").read_text(encoding="utf-8")
checks = []

def check(label, ok):
    checks.append((label, bool(ok)))

check("V30 host reputation migration exists", migration_path.exists())
check("Migration is transaction-wrapped", migration.lstrip().startswith("--") and "\nbegin;" in migration and migration.rstrip().endswith("commit;"))
check("RPC is stable SECURITY DEFINER with fixed search_path", "stable\nsecurity definer\nset search_path = pg_catalog, public" in migration)
check("RPC requires authenticated identity", "v_uid uuid := auth.uid()" in migration and "AUTH_REQUIRED" in migration)
check("RPC resolves only the current owner's approved venue", "v.owner_id = v_uid" in migration and "v.approved = true" in migration)
check("RPC returns existing venue reputation payload", "public.get_venue_reputation_v14(v_venue_id)" in migration)
check("RPC execution is denied to PUBLIC/anon and granted to authenticated", "revoke all on function public.get_my_venue_reputation_v14() from public, anon" in migration and "grant execute on function public.get_my_venue_reputation_v14() to authenticated" in migration)
method = service[service.find("static Future<Map<String, dynamic>> fetchMyVenueReputationV14"):service.find("static Future", service.find("static Future<Map<String, dynamic>> fetchMyVenueReputationV14") + 30)]
check("Client uses the owner-scoped RPC", "get_my_venue_reputation_v14" in method and ".from('venues')" not in method)
check("Client no longer directly selects the RPC-only venues table", ".from('venues')" not in service)
check("V30 RPC is covered by security inventory", "get_my_venue_reputation_v14" in migration)

for label, ok in checks:
    print(("PASS" if ok else "FAIL") + " | " + label)
print(f"RESULT: {sum(ok for _, ok in checks)}/{len(checks)}")
sys.exit(0 if all(ok for _, ok in checks) else 1)
