#!/usr/bin/env bash
# Runs the milestone flow on the real core in two separate Godot processes:
# create world -> explore -> collapse a house / push a prop / dig -> save ->
# quit (Shutdown/Bye) -> relaunch -> load -> verify state, with screenshots.
#
# Usage: tools/run_milestone.sh [out_dir] [--headless] [--transport=ipc|native]
# Needs tools/build_core.sh first. Exits non-zero on any failed check.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/build/milestone}"
shift || true
godot="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
extra=()
for a in "$@"; do
	case "$a" in
		--headless) extra+=(--headless) ;;
		--transport=*) export ULTRAREAL_TRANSPORT="${a#--transport=}" ;;
	esac
done
mkdir -p "$out"
world="milestone_$(date +%s)"
fail=0
for phase in play verify; do
	echo "== $phase ($world)"
	"$godot" ${extra[@]+"${extra[@]}"} --path "$root/game" -s res://bench/milestone_run.gd -- "$phase" "$out" "$world" 2>&1 \
		| grep -E "MILESTONE|SCRIPT ERROR|Parse Error" | tee "$out/$phase.log"
	rc=${PIPESTATUS[0]}
	if [ "$rc" -ne 0 ] || grep -q "FAIL\|SCRIPT ERROR" "$out/$phase.log"; then fail=1; fi
done
# The world lives in the game's user data dir (user://saves/<world>).
echo "screenshots and logs: $out"
[ $fail -eq 0 ] && echo "MILESTONE FLOW: PASS" || echo "MILESTONE FLOW: FAIL"
exit $fail
