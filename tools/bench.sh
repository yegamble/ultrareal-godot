#!/usr/bin/env bash
# Named benchmark scenarios on the REAL core (game scene + SimClient), windowed
# 1600x900, vsync off. One Godot process per run; each run writes a small JSON
# file to docs/benchmarks/runs/ and the Markdown summary docs/benchmarks/README.md
# is regenerated at the end.
#
# Usage: tools/bench.sh [scenario|all] [preset|all] [options]
#   scenarios: suburb_flythrough neighbourhood_walk forest destruction_stress weather_night unbounded_flythrough
#   presets:   low medium high ultra
# Options:
#   --repeat=N           runs per scenario x preset (default 2; repeats are interleaved)
#   --transport=ipc|native  core transport (default ipc)
#   --warmup=S --measure=S  seconds of warm-up / measurement (default 10 / 35)
#   --pprof[=addr]       serve pprof from the IPC core and capture a CPU profile
#                        (min(30, measure) s) + heap profile of the window into
#                        --pprof-out (default $TMPDIR/ultrareal-pprof/<run>); the run
#                        JSON goes to that directory too, not to docs/benchmarks/runs
#   --runs-dir=DIR       where run JSON files go (default docs/benchmarks/runs)
#   --timeout=S          kill a run after S seconds (default 420)
#   --no-summary         do not regenerate the Markdown summary
# Needs tools/build_core.sh first. Exits non-zero if any run fails.
# The window is kept always-on-top (macOS stops drawing occluded windows).
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
godot="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
all_scenarios=(suburb_flythrough neighbourhood_walk forest destruction_stress weather_night unbounded_flythrough)
all_presets=(low medium high ultra)

scen="${1:-all}"
pres="${2:-all}"
shift $(( $# >= 2 ? 2 : $# )) || true
repeat=2
transport=ipc
warmup=10
measure=35
pprof=""
pprof_out=""
runs_dir="$root/docs/benchmarks/runs"
run_timeout=420
summary=1
for a in "$@"; do
	case "$a" in
		--repeat=*) repeat="${a#--repeat=}" ;;
		--transport=*) transport="${a#--transport=}" ;;
		--warmup=*) warmup="${a#--warmup=}" ;;
		--measure=*) measure="${a#--measure=}" ;;
		--pprof) pprof="127.0.0.1:6060" ;;
		--pprof=*) pprof="${a#--pprof=}" ;;
		--pprof-out=*) pprof_out="${a#--pprof-out=}" ;;
		--runs-dir=*) runs_dir="${a#--runs-dir=}" ;;
		--timeout=*) run_timeout="${a#--timeout=}" ;;
		--no-summary) summary=0 ;;
		*) echo "bench.sh: unknown option $a" >&2; exit 2 ;;
	esac
done
if [ "$scen" = all ]; then scenarios=("${all_scenarios[@]}"); else scenarios=("$scen"); fi
if [ "$pres" = all ]; then presets=("${all_presets[@]}"); else presets=("$pres"); fi
if [ -n "$pprof" ] && [ "$transport" != ipc ]; then
	echo "bench.sh: --pprof needs the IPC transport (the core runs as a child process)" >&2
	exit 2
fi
case "$transport" in ipc|native) ;; *) echo "bench.sh: transport must be ipc or native" >&2; exit 2 ;; esac
test -x "$godot" || { echo "bench.sh: Godot not found at $godot (set GODOT=)" >&2; exit 2; }
ls "$root"/game/bin/*/ultrareal-sim* >/dev/null 2>&1 || { echo "bench.sh: run tools/build_core.sh first" >&2; exit 2; }

mkdir -p "$runs_dir"
logs="$root/build/bench/logs"
mkdir -p "$logs"
# Refresh the class cache (new scripts) once.
"$godot" --headless --path "$root/game" --import >/dev/null 2>&1 || true

letters=(a b c d e f g h i j)
fail=0
total=0
for ((rep = 0; rep < repeat; rep++)); do
	label="${letters[$rep]:-r$rep}"
	for s in "${scenarios[@]}"; do
		for p in "${presets[@]}"; do
			total=$((total + 1))
			name="${s}-${p}-${transport}-${label}"
			out="$runs_dir/$name.json"
			extra=()
			if [ -n "$pprof" ]; then
				pdir="${pprof_out:-${TMPDIR:-/tmp}/ultrareal-pprof}/$name"
				mkdir -p "$pdir"
				out="$pdir/$name.json"
				extra+=("pprof=$pprof" "pprof_out=$pdir")
			fi
			rm -f "$out"
			echo "== [$total] $name  (load $(sysctl -n vm.loadavg 2>/dev/null || cut -d' ' -f1-3 /proc/loadavg))"
			log="$logs/$name.log"
			"$godot" --path "$root/game" --windowed --resolution 1600x900 -s res://bench/scenario_run.gd -- \
				"scenario=$s" "preset=$p" "out=$out" "run=$label" "warmup=$warmup" "measure=$measure" \
				"--sim-transport=$transport" ${extra[@]+"${extra[@]}"} >"$log" 2>&1 &
			pid=$!
			waited=0
			while kill -0 "$pid" 2>/dev/null; do
				sleep 1
				waited=$((waited + 1))
				if [ "$waited" -ge "$run_timeout" ]; then
					echo "   timeout after ${run_timeout}s: killing" >&2
					# The IPC core child watches --parent-pid and exits with its parent.
					kill "$pid" 2>/dev/null; sleep 2; kill -9 "$pid" 2>/dev/null
					break
				fi
			done
			wait "$pid" 2>/dev/null
			rc=$?
			if [ "$rc" -ne 0 ] || [ ! -s "$out" ] || ! grep -q '"ok": *true' "$out" || grep -q "SCRIPT ERROR\|Parse Error" "$log"; then
				fail=1
				echo "   FAIL (exit $rc); log tail:" >&2
				grep -E "BENCH_FAIL|SCRIPT ERROR|ERROR" "$log" | head -n 5 >&2
				if [ ! -s "$out" ]; then
					printf '{"ok": false, "scenario": "%s", "preset": "%s", "run": "%s", "transport": "%s", "error": "exit %s (timeout %ss), no result written", "timestamp": "%s", "load_avg_start": "%s"}\n' \
						"$s" "$p" "$label" "$transport" "$rc" "$run_timeout" "$(date -u +%Y-%m-%dT%H:%M:%S)" "$(sysctl -n vm.loadavg 2>/dev/null)" >"$out"
				fi
			else
				grep -o '"avg_fps": *[0-9.]*' "$out" | head -n 1 | sed 's/^/   /'
				rm -f "$log"
			fi
		done
	done
done
if [ "$summary" = 1 ] && [ -z "$pprof" ]; then
	"$godot" --headless --path "$root/game" -s res://bench/bench_summary.gd -- "$runs_dir" "$root/docs/benchmarks/README.md" 2>&1 | grep -E "bench_summary|ERROR" || true
fi
[ $fail -eq 0 ] && echo "BENCH: $total runs OK" || echo "BENCH: some runs FAILED"
exit $fail
