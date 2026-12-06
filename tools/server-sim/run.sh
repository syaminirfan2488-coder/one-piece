#!/usr/bin/env bash
# Boots the real server scripts on a fake engine and plays the route
# Veteran -> Elite -> Iron Captain with a bot, then boots the real client
# scripts and feeds them input and server messages.
#
# Headless approximation only: it is NOT a Roblox Studio test.
#
# Usage: tools/server-sim/run.sh [--quiet]
# Strict mode: set ROBLOX_API_DUMP to a Roblox API-Dump.json (for example from
# github.com/MaximumADHD/Roblox-Client-Tracker) and every property, method,
# event and enum the scripts touch is checked against the real engine API.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
find "$ROOT/src" -name '*.luau' | sort > "$TMP/files.txt"
QUIET=false
if [[ "${1:-}" == "--quiet" ]]; then QUIET=true; fi
API_LINE=""
if [[ -n "${ROBLOX_API_DUMP:-}" && -f "$ROBLOX_API_DUMP" ]]; then
  python3 "$ROOT/tools/server-sim/api_from_dump.py" "$ROBLOX_API_DUMP" "$TMP/api.luau"
  API_LINE="__SIM_API = \"$TMP/api.luau\""
fi
for scenario in sim client; do
  cat > "$TMP/$scenario.spec.luau" <<EOF
$API_LINE
__SIM_ROOT = "$ROOT"
__SIM_FILES = "$TMP/files.txt"
__SIM_QUIET = $QUIET
__SIM_DEBUG = ${SIM_DEBUG:-false}
__compile(__readFile("$ROOT/tools/server-sim/$scenario.luau"), "$scenario.luau")()
EOF
done
RUNNER="$ROOT/tools/luau-test-runner/target/release/luau-test-runner"
if [[ ! -x "$RUNNER" ]]; then
  (cd "$ROOT/tools/luau-test-runner" && cargo build --release -q)
fi
"$RUNNER" "$ROOT" "$TMP/sim.spec.luau" "$TMP/client.spec.luau"
