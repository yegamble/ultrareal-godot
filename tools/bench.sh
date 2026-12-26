#!/usr/bin/env bash
# Named benchmark scenarios on the REAL core (game scene + SimClient), rendered
# at 1600x900 in a small unfocusable window (800x450) parked in the bottom-right
# screen corner, vsync off. The run never takes focus, raises its window or
# touches the mouse (unattended mode, see AGENTS.md). One Godot process per run; each run writes a small JSON
# file to docs/benchmarks/runs/ and the Markdown summary docs/benchmarks/README.md
# is regenerated at the end.
#
# Usage: tools/bench.sh [scenario|all] [preset|all] [options]
#   scenarios: suburb_flythrough neighbourhood_walk forest destruction_stress weather_night unbounded_flythrough
#   presets:   low medium high ultra (also laptop by name)
# Options:
#   --repeat=N           runs per scenario x preset x transport (default 2; interleaved)
#   --transport=ipc|native|both  core transport (default ipc)
#   --warmup=S --measure=S  seconds of warm-up / measurement (default 10 / 35)
#   --quiet-load=L       a run is "contended" when the 1-minute load average at
#                        its window start or end exceeds L (default 12, 8-core M2)
#   --wait-quiet=S       before each run wait up to S seconds for the 1-minute load
#                        to drop below --quiet-load (default 0 = do not wait)
#   --retries=N          rerun a contended run up to N times (default 0); the last
#                        result is kept and stays marked contended if still loaded
#   --skip-done          skip runs whose JSON already exists and is ok
#   --redo-contended     like --skip-done, but rerun results marked contended
#   --pprof[=addr]       serve pprof from the IPC core and capture a CPU profile
#                        (min(30, measure) s) + heap profile of the window into
#                        --pprof-out (default $TMPDIR/ultrareal-pprof/<run>); the run
#                        JSON goes to that directory too, not to docs/benchmarks/runs
#   --runs-dir=DIR       where run JSON files go (default docs/benchmarks/runs)
#   --timeout=S          kill a run after S seconds (default 420)
#   --no-summary         do not regenerate the Markdown summary
#   --window=full|WxH    window size (default 800x450; the render size is always 1600x900)
# Needs tools/build_core.sh first (native transport: the library too).
# Exits non-zero if any run fails. macOS stops drawing a fully covered window:
# the run counts undrawn frames and is marked contended instead of fighting for
# the screen. Contended runs are not failures; the summary keeps them out of
# the representative table.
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
quiet_load=12
wait_quiet=0
retries=0
skip_done=0
redo_contended=0
pprof=""
pprof_out=""
runs_dir="$root/docs/benchmarks/runs"
run_timeout=420
summary=1
window=""
export ULTRAREAL_UNATTENDED=1   # never capture the mouse, take focus or raise the window
for a in "$@"; do
	case "$a" in
		--repeat=*) repeat="${a#--repeat=}" ;;
		--transport=*) transport="${a#--transport=}" ;;
		--warmup=*) warmup="${a#--warmup=}" ;;
		--measure=*) measure="${a#--measure=}" ;;
		--quiet-load=*) quiet_load="${a#--quiet-load=}" ;;
		--wait-quiet=*) wait_quiet="${a#--wait-quiet=}" ;;
		--retries=*) retries="${a#--retries=}" ;;
		--skip-done) skip_done=1 ;;
		--redo-contended) skip_done=1; redo_contended=1 ;;
		--pprof) pprof="127.0.0.1:6060" ;;
		--pprof=*) pprof="${a#--pprof=}" ;;
		--pprof-out=*) pprof_out="${a#--pprof-out=}" ;;
		--runs-dir=*) runs_dir="${a#--runs-dir=}" ;;
		--timeout=*) run_timeout="${a#--timeout=}" ;;
		--no-summary) summary=0 ;;
		--window=*) window="${a#--window=}" ;;
		*) echo "bench.sh: unknown option $a" >&2; exit 2 ;;
	esac
done
if [ "$scen" = all ]; then scenarios=("${all_scenarios[@]}"); else scenarios=("$scen"); fi
if [ "$pres" = all ]; then presets=("${all_presets[@]}"); else presets=("$pres"); fi
case "$transport" in
	ipc|native) transports=("$transport") ;;
	both) transports=(ipc native) ;;
	*) echo "bench.sh: transport must be ipc, native or both" >&2; exit 2 ;;
esac
if [ -n "$pprof" ] && [ "$transport" != ipc ]; then
	echo "bench.sh: --pprof needs the IPC transport (the core runs as a child process)" >&2
	exit 2
fi
test -x "$godot" || { echo "bench.sh: Godot not found at $godot (set GODOT=)" >&2; exit 2; }
ls "$root"/game/bin/*/ultrareal-sim* >/dev/null 2>&1 || { echo "bench.sh: run tools/build_core.sh first" >&2; exit 2; }

load1() { sysctl -n vm.loadavg 2>/dev/null | tr -d '{}' | awk '{print $1}' || cut -d' ' -f1 /proc/loadavg; }
is_loaded() { awk -v l="$(load1)" -v q="$quiet_load" 'BEGIN { exit !(l > q) }'; }
wait_for_quiet() {
	local waited=0
	while [ "$waited" -lt "$wait_quiet" ] && is_loaded; do
		[ $((waited % 60)) -eq 0 ] && echo "   waiting for load < $quiet_load (now $(load1), ${waited}s)"
		sleep 10
		waited=$((waited + 10))
	done
}
result_ok() { [ -s "$1" ] && grep -q '"ok": *true' "$1"; }
result_contended() { grep -q '"contended": *true' "$1"; }

mkdir -p "$runs_dir"
logs="$root/build/bench/logs"
mkdir -p "$logs"
# Refresh the class cache (new scripts) once.
# Godot's file log goes here, never into the player's user data (AGENTS.md).
glog=(--log-file "$logs/godot_file.log")
"$godot" --headless "${glog[@]}" --path "$root/game" --import >/dev/null 2>&1 || true

letters=(a b c d e f g h i j)
fail=0
total=0
contended=0
for ((rep = 0; rep < repeat; rep++)); do
	label="${letters[$rep]:-r$rep}"
	for s in "${scenarios[@]}"; do
		for p in "${presets[@]}"; do
			for tr in "${transports[@]}"; do
				total=$((total + 1))
				name="${s}-${p}-${tr}-${label}"
				out="$runs_dir/$name.json"
				extra=()
				if [ -n "$pprof" ]; then
					pdir="${pprof_out:-${TMPDIR:-/tmp}/ultrareal-pprof}/$name"
					mkdir -p "$pdir"
					out="$pdir/$name.json"
					extra+=("pprof=$pprof" "pprof_out=$pdir")
				fi
				if [ "$skip_done" = 1 ] && result_ok "$out" && { [ "$redo_contended" = 0 ] || ! result_contended "$out"; }; then
					echo "== [$total] $name: done, skipped"
					continue
				fi
				for ((attempt = 0; attempt <= retries; attempt++)); do
					wait_for_quiet
					rm -f "$out"
					echo "== [$total] $name  (load $(sysctl -n vm.loadavg 2>/dev/null || cut -d' ' -f1-3 /proc/loadavg))"
					log="$logs/$name.log"
					win_res=800x450
					case "$window" in full) win_res=1600x900 ;; *x*) win_res="$window" ;; esac
					# stdin from /dev/null: Godot force-activates itself when attached to a terminal.
					"$godot" "${glog[@]}" --path "$root/game" --windowed --resolution "$win_res" -s res://bench/scenario_run.gd -- \
						"window=${window:-800x450}" "scenario=$s" "preset=$p" "out=$out" "run=$label" "warmup=$warmup" "measure=$measure" \
						"contended_load=$quiet_load" "--sim-transport=$tr" ${extra[@]+"${extra[@]}"} </dev/null >"$log" 2>&1 &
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
					if [ "$rc" -ne 0 ] || ! result_ok "$out" || grep -q "SCRIPT ERROR\|Parse Error" "$log"; then
						echo "   FAIL (exit $rc); log tail:" >&2
						grep -E "BENCH_FAIL|SCRIPT ERROR|ERROR" "$log" | head -n 5 >&2
						if [ ! -s "$out" ]; then
							printf '{"ok": false, "scenario": "%s", "preset": "%s", "run": "%s", "transport": "%s", "error": "exit %s (timeout %ss), no result written", "timestamp": "%s", "load_avg_start": "%s"}\n' \
								"$s" "$p" "$label" "$tr" "$rc" "$run_timeout" "$(date -u +%Y-%m-%dT%H:%M:%S)" "$(sysctl -n vm.loadavg 2>/dev/null)" >"$out"
						fi
						continue
					fi
					rm -f "$log"
					grep -o '"avg_fps": *[0-9.]*' "$out" | head -n 1 | sed 's/^/   /'
					if result_contended "$out"; then
						echo "   contended (load > $quiet_load)"
						continue
					fi
					break
				done
				if ! result_ok "$out"; then fail=1; fi
				if result_ok "$out" && result_contended "$out"; then contended=$((contended + 1)); fi
			done
		done
	done
done
if [ "$summary" = 1 ] && [ -z "$pprof" ]; then
	"$godot" --headless "${glog[@]}" --path "$root/game" -s res://bench/bench_summary.gd -- "$runs_dir" "$root/docs/benchmarks/README.md" 2>&1 | grep -E "bench_summary|ERROR" || true
fi
echo "BENCH: $total runs, $contended contended, $([ $fail -eq 0 ] && echo "no failures" || echo "some FAILED")"
exit $fail
