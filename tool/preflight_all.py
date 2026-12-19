#!/usr/bin/env python3
"""Run every repository static preflight before any Staging/Production build."""
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / 'tool'
checks = sorted(path for path in TOOL.glob('preflight_*.py') if path.name != 'preflight_all.py')
if not checks:
    print('No preflight scripts found.', file=sys.stderr)
    sys.exit(2)

failed = []
for script in checks:
    print(f'\n===== {script.name} =====', flush=True)
    result = subprocess.run([sys.executable, str(script)], cwd=ROOT)
    if result.returncode:
        failed.append((script.name, result.returncode))

# Security audit is deliberately included in the release gate.
security = TOOL / 'audit_v14_security.py'
if security.exists():
    print(f'\n===== {security.name} =====', flush=True)
    result = subprocess.run([sys.executable, str(security)], cwd=ROOT)
    if result.returncode:
        failed.append((security.name, result.returncode))

# Compile the Python QA/preflight scripts themselves.
compile_result = subprocess.run(
    [sys.executable, '-m', 'compileall', '-q', str(TOOL)], cwd=ROOT
)
if compile_result.returncode:
    failed.append(('python_compileall', compile_result.returncode))

print('\n===== ALL PREFLIGHT SUMMARY =====')
print(f'Scripts: {len(checks)} | Failures: {len(failed)}')
for name, code in failed:
    print(f'FAIL | {name} | exit={code}')
if failed:
    sys.exit(1)
print('PASS | all static preflights and security audit')
