#!/usr/bin/env bash
# Runs the milestone flow on the real core in two separate Godot processes:
# create world -> explore -> collapse a house / push a prop / dig -> save ->
# quit (Shutdown/Bye) -> relaunch -> load -> verify state, with screenshots.
#
# Usage: tools/run_milestone.sh [out_dir] [--headless] [--transport=ipc|native|auto]
#                               [--exe=PATH] [--clean-env] [--expect-transport=ipc|native]
#   --exe=PATH     drive an EXPORTED game executable (e.g. Ultrareal.app/Contents/MacOS/Ultrareal,
#                  Ultrareal.x86_64, Ultrareal.console.exe) instead of the editor binary + game/;
#                  the core must then come from the package itself.
#   --clean-env    run with an empty environment (env -i; only HOME, a minimal system PATH
#                  without Go, and DISPLAY/XDG_RUNTIME_DIR if set) to prove nothing outside
#                  the package is needed.
#   --expect-transport  fail unless the game reports this transport in use.
# Without --exe it needs tools/build_core.sh first. Exits non-zero on any failed check.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/build/milestone"
case "${1:-}" in --*|"") ;; *) out="$1"; shift ;; esac
godot="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
# Unattended: never capture the mouse, take focus or raise the window (AGENTS.md).
# The `-s` script main loop alone already implies it; the variable is belt and braces.
export ULTRAREAL_UNATTENDED=1
extra=()
exe=""
clean=0
transport=""
expect=""
for a in "$@"; do
	case "$a" in
		--headless) extra+=(--headless) ;;
		--transport=*) transport="${a#--transport=}" ;;
		--exe=*) exe="${a#--exe=}" ;;
		--clean-env) clean=1 ;;
		--expect-transport=*) expect="${a#--expect-transport=}" ;;
		*) echo "unknown option $a" >&2; exit 2 ;;
	esac
done
mkdir -p "$out"
out="$(cd "$out" && pwd)"
world="milestone_$(date +%s)"
fail=0
# The world is saved under a temporary save root shared by both phases and
# removed at the end: the player's saves (user://saves) are never touched.
save_root="$(mktemp -d "${TMPDIR:-/tmp}/ultrareal-milestone.XXXXXX")"
trap 'rm -rf "$save_root"' EXIT
save_root_env="$save_root"
# Windows (MSYS2 bash): the game needs a native path.
command -v cygpath >/dev/null 2>&1 && save_root_env="$(cygpath -w "$save_root")"
export ULTRAREAL_SAVE_ROOT="$save_root_env"
launcher=()
if [ "$clean" = 1 ]; then
	launcher=(env -i "HOME=$HOME" "PATH=/usr/bin:/bin:/usr/sbin:/sbin" "ULTRAREAL_SAVE_ROOT=$save_root_env" "ULTRAREAL_UNATTENDED=1")
	[ -n "${DISPLAY:-}" ] && launcher+=("DISPLAY=$DISPLAY")
	[ -n "${XDG_RUNTIME_DIR:-}" ] && launcher+=("XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR")
	# Windows needs its system variables to start any process.
	for v in SYSTEMROOT WINDIR APPDATA LOCALAPPDATA USERPROFILE TEMP TMP; do
		[ -n "${!v:-}" ] && launcher+=("$v=${!v}")
	done
fi
# Hard time limit per phase where coreutils `timeout` exists (CI); a hung game must not hang the job.
tmo=()
command -v timeout >/dev/null 2>&1 && tmo=(timeout "${MILESTONE_TIMEOUT:-600}")
user_args=()
[ -n "$transport" ] && user_args+=("--sim-transport=$transport")
for phase in play verify; do
	echo "== $phase ($world)${exe:+ exported: $exe}${transport:+ transport=$transport}"
	if [ -n "$exe" ]; then
		cmd=("$exe" --log-file "$save_root/godot.log" ${extra[@]+"${extra[@]}"} -s res://bench/milestone_run.gd -- "$phase" "$out" "$world" ${user_args[@]+"${user_args[@]}"})
	else
		cmd=("$godot" --log-file "$save_root/godot.log" ${extra[@]+"${extra[@]}"} --path "$root/game" -s res://bench/milestone_run.gd -- "$phase" "$out" "$world" ${user_args[@]+"${user_args[@]}"})
	fi
	${tmo[@]+"${tmo[@]}"} ${launcher[@]+"${launcher[@]}"} "${cmd[@]}" </dev/null >"$out/$phase.full.log" 2>&1
	rc=$?
	grep -E "MILESTONE|SCRIPT ERROR|Parse Error|SimClient" "$out/$phase.full.log" | tee "$out/$phase.log"
	if [ "$rc" -ne 0 ] || grep -q "FAIL\|SCRIPT ERROR\|Parse Error" "$out/$phase.log" || ! grep -q "MILESTONE $phase done: 0 failures" "$out/$phase.log"; then
		echo "$phase: exit code $rc"; tail -n 30 "$out/$phase.full.log"; fail=1
	fi
	if [ -n "$expect" ] && ! grep -q "game scene ready ($expect)" "$out/$phase.log"; then
		echo "$phase: expected transport $expect"; fail=1
	fi
done
# The world lived in $save_root/saves/<world> (deleted on exit).
echo "screenshots and logs: $out"
[ $fail -eq 0 ] && echo "MILESTONE FLOW: PASS" || echo "MILESTONE FLOW: FAIL"
exit $fail
