#!/usr/bin/env python3
"""Static security inventory for the Patogh V14 Supabase SQL source."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
SQL_ROOT = ROOT / "backend" / "supabase"
sql_files = sorted(SQL_ROOT.rglob("*.sql"))
all_sql = "\n".join(p.read_text(errors="ignore") for p in sql_files)
issues = []
notes = []

def emit(label, ok, detail=""):
    print(("PASS" if ok else "FAIL") + ": " + label + (f" — {detail}" if detail else ""))
    if not ok:
        issues.append(label)

# All SECURITY DEFINER functions must pin search_path.
function_pattern = re.compile(
    r"create\s+(?:or\s+replace\s+)?function\s+([a-zA-Z0-9_.]+)\s*\(.*?\)\s*"
    r".*?\$\$(.*?)\$\$\s*;",
    re.I | re.S,
)
seen = set()
missing_search_path = []
for path in sql_files:
    source = path.read_text(errors="ignore")
    for match in function_pattern.finditer(source):
        full = match.group(0)
        if re.search(r"\bsecurity\s+definer\b", full, re.I):
            signature = match.group(1)
            key = (path.name, signature, match.start())
            if key in seen:
                continue
            seen.add(key)
            if not re.search(r"\bset\s+search_path\s*=", full, re.I):
                missing_search_path.append(f"{path.name}:{signature}")

emit(
    "SECURITY DEFINER functions pin search_path",
    not missing_search_path,
    ", ".join(missing_search_path[:12]) if missing_search_path else f"{len(seen)} definitions scanned",
)

# Every RPC used by Dart must exist in the SQL source.
dart_source = "\n".join(p.read_text(errors="ignore") for p in (ROOT / "lib").rglob("*.dart"))
rpc_names = sorted(set(re.findall(r"\.rpc\(\s*['\"]([^'\"]+)", dart_source)))
# Build the SQL function-name inventory once; repeatedly scanning the full
# migration corpus for every Dart RPC made the release gate unnecessarily slow.
rpc_definitions = set(re.findall(
    r"create\s+(?:or\s+replace\s+)?function\s+public\.([a-zA-Z0-9_]+)\s*\(",
    all_sql,
    re.I,
))
missing_rpcs = [name for name in rpc_names if name not in rpc_definitions]
emit(
    "Dart RPC calls have SQL definitions",
    not missing_rpcs,
    ", ".join(missing_rpcs) if missing_rpcs else f"{len(rpc_names)} RPC names matched",
)

# Ensure the final hardening migration strips implicit PUBLIC/anon execute.
hardening = SQL_ROOT / "migrations" / "20261213110000_v14_phase7_10_hardening.sql"
hsql = hardening.read_text(errors="ignore") if hardening.exists() else ""
emit(
    "Global SECURITY DEFINER execute hardening exists",
    "revoke all on function %s from public, anon" in hsql
    and "grant execute on function %s to service_role" in hsql,
)

# Inventory RLS tables without explicit policies. RLS with no policy is deny-by-default;
# this is reported for human review, not automatically treated as a vulnerability.
rls_tables = set(re.findall(
    r"alter\s+table\s+public\.([a-zA-Z0-9_]+)\s+enable\s+row\s+level\s+security",
    all_sql,
    re.I,
))
policy_tables = set(re.findall(
    r"create\s+policy\s+[\"a-zA-Z0-9_ ]+\s+on\s+public\.([a-zA-Z0-9_]+)",
    all_sql,
    re.I,
))
no_policy = sorted(rls_tables - policy_tables)
print(f"INFO: {len(rls_tables)} RLS tables, {len(no_policy)} with no explicit policy (deny-by-default; review intent)")
for table in no_policy:
    print(f"REVIEW: RLS table without explicit policy: {table}")

# Critical RLS helpers used in policies must remain callable by authenticated.
emit(
    "RLS helper grants preserved",
    "can_access_chat_room_v12" in hsql
    and "v_function.proname = 'is_admin'" in hsql
    and "to anon, authenticated" in hsql,
)

print(f"\n{len(issues)} blocking static audit findings")
if issues:
    sys.exit(1)
