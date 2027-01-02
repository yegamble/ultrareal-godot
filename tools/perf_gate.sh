#!/usr/bin/env bash
# Performance gate on the dev machine (Apple M2): runs the gated scenarios of
# tools/bench.sh and asserts the per-preset floors in tools/perf_gate.json
# (median over uncontended runs). Unattended like bench.sh: small window parked
# in the bottom-right corner, never takes the mouse or focus.
#
# Usage: tools/perf_gate.sh [preset ...] [options]
#   presets: low medium high (default: every preset in the floors file)
# Options:
#   --from=DIR       only evaluate existing run JSON in DIR (no Godot runs)
#   --repeat=N       runs per cell (default: "repeat" in the floors file, 3)
#   --out=FILE       also write the verdict JSON to FILE
#   --keep           keep the run JSON (default: removed after a PASS)
#   any other --option is passed to tools/bench.sh (e.g. --measure=20, --wait-quiet=300)
# Exit: 0 PASS, 1 FAIL (a floor missed on uncontended runs, or a run failed),
#       3 UNVERIFIED (too few uncontended runs: busy or covered machine), 2 usage.
# Runs go to build/perf_gate/runs (out of git), never to docs/benchmarks/runs.
# GitHub runners have no GPU: CI keeps the CPU-side guards (test_sim_frametime).
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
godot="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
floors="$root/tools/perf_gate.json"
presets=()
from=""
out=""
keep=0
repeat=""
bench_opts=()
for a in "$@"; do
	case "$a" in
		--from=*) from="${a#--from=}" ;;
		--out=*) out="${a#--out=}" ;;
		--repeat=*) repeat="${a#--repeat=}" ;;
		--keep) keep=1 ;;
		-h|--help) sed -n '2,19p' "$0"; exit 0 ;;
		--*) bench_opts+=("$a") ;;
		low|medium|high|ultra) presets+=("$a") ;;
		*) echo "perf_gate.sh: unknown argument $a" >&2; exit 2 ;;
	esac
done
test -x "$godot" || { echo "perf_gate.sh: Godot not found at $godot (set GODOT=)" >&2; exit 2; }
if [ ${#presets[@]} -eq 0 ]; then
	presets=($(grep -o '"preset": *"[a-z]*"' "$floors" | sed 's/.*"\([a-z]*\)"$/\1/' | awk '!seen[$0]++'))
fi
[ -n "$repeat" ] || repeat="$(grep -o '"repeat": *[0-9]*' "$floors" | grep -o '[0-9]*$')"
[ -n "$repeat" ] || repeat=3
preset_csv="$(IFS=,; echo "${presets[*]}")"

if [ -n "$from" ]; then
	[ -d "$from" ] || { echo "perf_gate.sh: --from directory $from not found" >&2; exit 2; }
	from="$(cd "$from" && pwd)"   # Godot resolves relative paths against game/
fi
runs="$from"
if [ -z "$runs" ]; then
	runs="$root/build/perf_gate/runs"
	rm -rf "$runs"
	mkdir -p "$runs"
	for p in "${presets[@]}"; do
		for s in $(grep -o "\"scenario\": *\"[a-z_]*\", *\"preset\": *\"$p\"" "$floors" | sed 's/"scenario": *"\([a-z_]*\)".*/\1/' | awk '!seen[$0]++'); do
			echo "== perf gate: $s $p x$repeat"
			"$root/tools/bench.sh" "$s" "$p" "--repeat=$repeat" "--runs-dir=$runs" --no-summary ${bench_opts[@]+"${bench_opts[@]}"}
		done
	done
fi

args=("$runs" "$floors" "presets=$preset_csv")
[ -n "$out" ] && args+=("out=$out")
mkdir -p "$root/build/perf_gate"
"$godot" --headless --log-file "$root/build/perf_gate/godot_file.log" --path "$root/game" -s res://bench/perf_gate.gd -- "${args[@]}" 2>&1 | grep -E "^PERF_GATE|ERROR"
rc=${PIPESTATUS[0]}
if [ -z "$from" ] && [ "$rc" -eq 0 ] && [ "$keep" = 0 ]; then
	rm -rf "$runs"
fi
exit "$rc"
