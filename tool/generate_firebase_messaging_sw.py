#!/usr/bin/env python3
"""Generate the Firebase Messaging web config from environment variables."""

import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIELDS = {
    "apiKey": ("FIREBASE_API_KEY", "FIREBASE_WEB_API_KEY"),
    "authDomain": ("FIREBASE_AUTH_DOMAIN", "FIREBASE_WEB_AUTH_DOMAIN"),
    "projectId": ("FIREBASE_PROJECT_ID", "FIREBASE_WEB_PROJECT_ID"),
    "storageBucket": ("FIREBASE_STORAGE_BUCKET", "FIREBASE_WEB_STORAGE_BUCKET"),
    "messagingSenderId": ("FIREBASE_MESSAGING_SENDER_ID", "FIREBASE_WEB_MESSAGING_SENDER_ID"),
    "appId": ("FIREBASE_APP_ID", "FIREBASE_WEB_APP_ID"),
}

config = {}
missing = []
for key, candidates in FIELDS.items():
    value = next((os.environ.get(name, "").strip() for name in candidates
                  if os.environ.get(name, "").strip()), "")
    if not value:
        missing.append(candidates[0])
    else:
        config[key] = value

if missing:
    raise SystemExit("Missing Firebase web config variables: " + ", ".join(missing))
target = ROOT / "web" / "firebase-config.js"
target.write_text(
    "self.PATOGH_FIREBASE_CONFIG = " + json.dumps(config, ensure_ascii=False) + ";\n",
    encoding="utf-8",
)
print(f"Generated {target.relative_to(ROOT)}")
