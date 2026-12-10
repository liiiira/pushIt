#!/usr/bin/env bash
# Turns the Android app's google-services.json (Firebase console, Project
# settings, Your apps) into the dart-defines the app starts Firebase with:
#   tool/firebase_defines.sh ~/pushit-secrets/google-services.json > secrets/firebase.json
#   flutter run --dart-define=DATA_SOURCE=remote --dart-define-from-file=secrets/firebase.json
# secrets/ is ignored by git; the values identify the project, they grant nothing.
set -euo pipefail
file="${1:?usage: tool/firebase_defines.sh path/to/google-services.json}"
python3 - "$file" <<'PY'
import json, sys

with open(sys.argv[1]) as handle:
    config = json.load(handle)
project = config["project_info"]
clients = [
    c for c in config["client"]
    if c["client_info"]["android_client_info"]["package_name"] == "app.pushit.pushit"
]
if not clients:
    sys.exit("No Android app app.pushit.pushit in this google-services.json.")
client = clients[0]
print(json.dumps({
    "FIREBASE_API_KEY": client["api_key"][0]["current_key"],
    "FIREBASE_APP_ID": client["client_info"]["mobilesdk_app_id"],
    "FIREBASE_SENDER_ID": project["project_number"],
    "FIREBASE_PROJECT_ID": project["project_id"],
}, indent=2))
PY
