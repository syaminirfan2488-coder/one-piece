#!/usr/bin/env bash
# Draws the HUD layouts UILayout computes for several screen sizes into one
# picture. This checks the layout maths only - it is not a Roblox render.
#   tools/ui-preview/preview.sh [out.png]
# Requires: cargo (Luau test runner), node + playwright with Chromium.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:-$(pwd)/ui-preview.png}"
tmp="$(mktemp -d)"
cargo run --quiet --release --manifest-path tools/luau-test-runner/Cargo.toml -- . tools/ui-preview/dump.luau >"$tmp/raw.txt" || true
python3 - "$tmp/raw.txt" "$tmp/layouts.json" <<'PY'
import sys
text = open(sys.argv[1]).read().replace("\n0 passed, 0 failed\n", "")
items = [line[4:] for line in text.splitlines() if line.startswith("JSON")]
open(sys.argv[2], "w").write("[" + ",".join(items) + "]")
PY
node tools/ui-preview/render.js "$tmp/layouts.json" "$out"
echo "wrote $out"
