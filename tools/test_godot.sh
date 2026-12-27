#!/usr/bin/env bash
# Runs the Godot presentation-layer tests headless. Exits non-zero on failure.
# Usage: tools/test_godot.sh [name-filter]
#   GODOT=/path/to/godot overrides the binary (default: macOS app path, then `godot` on PATH).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
game="$root/game"

export ULTRAREAL_UNATTENDED=1   # tests never capture the mouse or take focus (AGENTS.md)
godot="${GODOT:-}"
if [ -z "$godot" ]; then
	if [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
		godot=/Applications/Godot.app/Contents/MacOS/Godot
	elif command -v godot >/dev/null 2>&1; then
		godot="$(command -v godot)"
	else
		echo "test_godot.sh: Godot 4.5 not found (set GODOT=...)" >&2
		exit 2
	fi
fi
"$godot" --version

# Automated runs never write into the player's user data
# (~/Library/Application Support/Godot/app_userdata/Ultrareal on macOS; AGENTS.md):
# Godot's file log goes to a temporary file (--log-file) and saves / caches to a
# temporary ULTRAREAL_SAVE_ROOT unless the caller set one.
tmp_root="$(mktemp -d "${TMPDIR:-/tmp}/ultrareal-test.XXXXXX")"
trap 'rm -rf "$tmp_root"; rm -f "${log:-}"' EXIT
# The save-isolation regression deliberately probes user:// itself. Keep
# that writable on Linux CI even when the account's home is read-only.
if [ "$(uname -s)" = Linux ]; then
	export XDG_DATA_HOME="$tmp_root/data"
	mkdir -p "$XDG_DATA_HOME"
fi
godot_log=(--log-file "$tmp_root/godot.log")
if [ -z "${ULTRAREAL_SAVE_ROOT:-}" ]; then
	export ULTRAREAL_SAVE_ROOT="$tmp_root/saves"
	mkdir -p "$ULTRAREAL_SAVE_ROOT"
fi

# First run (fresh checkout / CI): import resources and build the global class
# cache, otherwise class_name lookups fail. --import exits when done. It may
# print errors about resources it cannot load yet; the test run is the judge.
if [ ! -f "$game/.godot/global_script_class_cache.cfg" ] || [ "${GODOT_FORCE_IMPORT:-0}" = 1 ]; then
	echo "== importing project (first run)"
	"$godot" --headless "${godot_log[@]}" --path "$game" --import >/dev/null 2>&1 || true
fi
# Always refresh the class cache cheaply (new scripts since the last import).
"$godot" --headless "${godot_log[@]}" --path "$game" --import >/dev/null 2>&1 || true

echo "== running tests"
log="$(mktemp)"
set +e
# Output is capped (a runaway error loop must not fill the disk) and the run is time-limited.
# The limit was 900 s. On 2026-12-27 the CI runner took 691-888 s for 532-538 tests
# and one run was cut at 900 s with every finished test passing. 1320 s (22 min)
# leaves room for the suite to grow and still ends before the CI job's 30 minutes
# (about 2 min of setup before the suite and 2 min of regional walks after it).
tmo=()
if command -v timeout >/dev/null 2>&1; then tmo=(timeout "${GODOT_TEST_TIMEOUT:-1320}"); fi
"${tmo[@]}" "$godot" --headless "${godot_log[@]}" --path "$game" -s res://tests/run_tests.gd -- "${1:-}" 2>&1 | head -n 20000 | tee "$log"
status=${PIPESTATUS[0]}
set -e
# Script parse errors do not always change the exit code: treat them as failures.
if grep -q "SCRIPT ERROR\|Parse Error" "$log"; then
	echo "test_godot.sh: script errors detected" >&2
	exit 1
fi
if ! grep -q "passed, 0 failed" "$log"; then
	echo "test_godot.sh: tests failed or did not complete (exit $status)" >&2
	exit 1
fi
exit "$status"
