#!/usr/bin/env bash
# Streaming stress soak on the native transport: runs
# test_stability:test_native_stream_stress_thread_safety N times (one Godot
# process each, headless) and counts passes, failures and crashes.
#
# Usage: tools/stress.sh [runs=10] [seconds-per-run=60]
#   GODOT=/path/to/godot overrides the binary.
# Exit code non-zero if any run failed or crashed. Logs of failed runs are
# kept in build/stress/ (passing runs' logs are deleted).
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
runs="${1:-10}"
secs="${2:-60}"
export ULTRAREAL_UNATTENDED=1   # tests never capture the mouse or take focus (AGENTS.md)
godot="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
[ -x "$godot" ] || godot="$(command -v godot)"
logs="$root/build/stress"
mkdir -p "$logs"
"$godot" --headless --log-file "$logs/godot_file.log" --path "$root/game" --import >/dev/null 2>&1 || true
pass=0; fail=0; crash=0
for i in $(seq 1 "$runs"); do
	log="$logs/stress-$i.log"
	ULTRAREAL_STRESS_S="$secs" ULTRAREAL_NO_SKIP=1 "$godot" --headless --log-file "$logs/godot_file.log" --path "$root/game" \
		-s res://tests/run_tests.gd -- test_native_stream_stress_thread_safety >"$log" 2>&1
	rc=$?
	if grep -q "Program crashed\|signal 11\|Caller thread" "$log"; then
		crash=$((crash + 1)); echo "run $i: CRASH (rc $rc), log kept: $log"
	elif [ "$rc" -eq 0 ] && grep -q "1 passed, 0 failed" "$log"; then
		pass=$((pass + 1)); echo "run $i: pass $(grep -m1 'stress ' "$log" | sed 's/^ *//')"; rm -f "$log"
	else
		fail=$((fail + 1)); echo "run $i: FAIL (rc $rc), log kept: $log"; grep -E "^FAIL|^        - " "$log" | head -5
	fi
done
echo "stress: $runs runs x ${secs}s: $pass passed, $fail failed, $crash crashed"
[ $((fail + crash)) -eq 0 ]
