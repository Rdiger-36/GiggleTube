#!/bin/sh
# Approves the pairing code the app shows, or prints a fresh bearer token.
# Works only against the local development instance, which runs without login.
# Usage: dev/pair.sh CODE | dev/pair.sh token
set -eu
BASE=http://127.0.0.1:3901
approve() { curl -sf -X POST "$BASE/api/auth/device/authorize" -H 'Content-Type: application/json' -d "{\"user_code\":\"$1\"}"; }
if [ "${1:-}" = token ]; then
  reply=$(curl -sf -X POST "$BASE/api/auth/device/code" -H 'Content-Type: application/json' -d '{"device_name":"Terminal"}')
  field() { printf '%s' "$reply" | python3 -c "import json,sys;print(json.load(sys.stdin)['$1'])"; }
  approve "$(field user_code)" >/dev/null
  curl -sf -X POST "$BASE/api/auth/device/token" -H 'Content-Type: application/json' \
    -d "{\"device_code\":\"$(field device_code)\"}" | python3 -c "import json,sys;print(json.load(sys.stdin)['access_token'])"
else
  approve "${1:?pairing code missing}"
fi
