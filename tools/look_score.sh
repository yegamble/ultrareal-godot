#!/usr/bin/env bash
# Visual scoring harness (TASKS.md tier 1 #6): renders one tree species alone
# under the game's sky from three fixed views, scores the crown and checks the
# scores against docs/references/look/thresholds.json.
# Writes build/look/<species>/score.json, a JPG and a mask PNG per view.
#
# Usage: tools/look_score.sh <species> [record]
#   record   write the current scores as the species' thresholds
# Exit: 0 pass (or no thresholds yet), 1 threshold failed, 2 not drawn /
# contended (UNVERIFIED) or setup error.
#
# Unattended (AGENTS.md): a small windowed run parked in the corner, never
# focused, stdin from /dev/null; Godot's log and any saves go to a temp dir,
# never into the player's user data. GODOT=/path overrides the binary.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
species="${1:-oak}"
mode="${2:-}"

godot="${GODOT:-}"
if [ -z "$godot" ]; then
	if [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
		godot=/Applications/Godot.app/Contents/MacOS/Godot
	elif command -v godot >/dev/null 2>&1; then
		godot="$(command -v godot)"
	else
		echo "look_score.sh: Godot 4.5 not found (set GODOT=...)" >&2
		exit 2
	fi
fi

export ULTRAREAL_UNATTENDED=1
tmp="$(mktemp -d "${TMPDIR:-/tmp}/ultrareal-look.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export ULTRAREAL_SAVE_ROOT="$tmp/saves"
mkdir -p "$ULTRAREAL_SAVE_ROOT"
glog=(--log-file "$tmp/godot.log")
out="$root/build/look"
mkdir -p "$out"

# Refresh the class cache (new scripts) before the windowed run.
"$godot" --headless "${glog[@]}" --path "$root/game" --import >/dev/null 2>&1 || true

set +e
# stdin from /dev/null: Godot force-activates itself when attached to a terminal.
"$godot" "${glog[@]}" --path "$root/game" --windowed --resolution 800x450 \
	-s res://devtools/look_score.gd -- "$species" "$out" $mode </dev/null 2>&1 | grep -E '^look_score|ERROR|SCRIPT' | head -n 200
status=${PIPESTATUS[0]}
set -e
echo "look_score.sh: $species exit $status ($out/$species/score.json)"
exit "$status"
