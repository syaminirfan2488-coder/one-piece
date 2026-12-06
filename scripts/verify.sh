#!/usr/bin/env bash
# Runs every check that works outside Roblox Studio. Exit code 0 = all passed.
#   scripts/verify.sh
# Requires: stylua, selene, rojo (rokit install), cargo (for unit tests).
set -uo pipefail
cd "$(dirname "$0")/.."

failed=0
step() { printf '\n== %s\n' "$1"; }
check() { if "$@"; then echo "   ok"; else echo "   FAILED"; failed=1; fi; }

step "Format + Luau syntax (stylua)"
check stylua --check src

step "Lint (selene)"
if selene src >/dev/null 2>&1 || selene src 2>&1 | grep -q "Results:"; then
	check selene src
else
	echo "   official Roblox std unavailable (offline?) - using tools/lint fallback"
	check selene --config tools/lint/selene.toml src
fi

step "Project builds (rojo)"
out="$(mktemp -d)/verify.rbxlx"
check rojo build default.project.json -o "$out"

step "Unit tests (Luau VM)"
check cargo run --quiet --release --manifest-path tools/luau-test-runner/Cargo.toml -- .

step "Server simulation (real scripts on a fake engine; not Studio)"
check tools/server-sim/run.sh --quiet

echo
if [ "$failed" -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED"; fi
exit "$failed"
