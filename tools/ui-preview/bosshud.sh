#!/usr/bin/env bash
# Runs the real Boss HUD modules on a mock engine through several fight
# states and draws the results into one picture (approximation, not a
# Roblox render). Fails if the HUD code errors.
#   tools/ui-preview/bosshud.sh [out.png]
# Requires: cargo (Luau test runner), node + playwright with Chromium.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:-$(pwd)/bosshud-preview.png}"
tmp="$(mktemp -d)"
cargo run --quiet --release --manifest-path tools/luau-test-runner/Cargo.toml -- . tools/ui-preview/bosshud.luau >"$tmp/raw.txt"
grep -q BOSSHUD_PREVIEW_OK "$tmp/raw.txt" || { cat "$tmp/raw.txt"; echo "Boss HUD run failed"; exit 1; }
python3 - "$tmp/raw.txt" "$tmp/scenes.json" <<'PY'
import sys
# The runner's own summary line can land in the middle of Luau's output.
text = open(sys.argv[1]).read().replace("\n0 passed, 0 failed\n", "")
items = [line[4:] for line in text.splitlines() if line.startswith("JSON")]
open(sys.argv[2], "w").write("[" + ",".join(items) + "]")
PY
node tools/ui-preview/bosshud_render.js "$tmp/scenes.json" "$out"
echo "wrote $out"
