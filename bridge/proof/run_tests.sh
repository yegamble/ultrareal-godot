#!/usr/bin/env bash
# Runs the headless integration proof for both transports with a real Godot
# binary and verifies that no IPC server process outlives Godot (normal exit
# and SIGKILL). Exits non-zero on any failure.
#
# Usage: bridge/proof/run_tests.sh [--bench]
# Env:   GODOT (default: /Applications/Godot.app/Contents/MacOS/Godot or `godot` on PATH)
# Needs: tools/build_native.sh to have been run.
set -uo pipefail
proof="$(cd "$(dirname "$0")" && pwd)"
if [ -z "${GODOT:-}" ]; then
  if [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then GODOT=/Applications/Godot.app/Contents/MacOS/Godot; else GODOT=godot; fi
fi
fail=0

# Headless runs only load extensions listed in .godot/extension_list.cfg, which
# the editor normally writes on import. Write it directly (no import needed).
mkdir -p "$proof/.godot"
echo "res://ultrareal_native.gdextension" > "$proof/.godot/extension_list.cfg"

run() { "$GODOT" --headless --path "$proof" --script res://tests/run_proof.gd -- "$@"; }

# A zombie has exited but its new parent (PID 1 after Godot is gone) has not
# reaped it yet; kill -0 still succeeds on it. Some container inits reap only
# every second or two, so a zombie counts as gone.
alive() {
  kill -0 "$1" 2>/dev/null || return 1
  case "$(ps -o stat= -p "$1" 2>/dev/null)" in Z*) return 1 ;; esac
  return 0
}

for transport in native ipc; do
  echo "######## proof: $transport"
  out="$(run --transport=$transport --mode=test 2>&1)"; rc=$?
  echo "$out" | grep -v '^\s*$'
  if [ $rc -ne 0 ] || ! grep -q "RESULT: PASS" <<<"$out"; then echo "FAIL: $transport proof (rc=$rc)"; fail=1; fi
  if echo "$out" | grep -q "SCRIPT ERROR\|Parse Error"; then echo "FAIL: script errors in $transport run"; fail=1; fi
  child="$(sed -n 's/^CHILD_PID \([0-9]*\)$/\1/p' <<<"$out")"
  if [ -n "$child" ]; then
    sleep 0.5
    if alive "$child"; then echo "FAIL: server $child still running after the test"; kill "$child"; fail=1; else echo "PASS: server $child exited"; fi
  fi
done

echo "######## orphan check: Godot exits normally without sending Shutdown"
log="$(mktemp)"
"$GODOT" --headless --path "$proof" --script res://tests/run_proof.gd -- --transport=ipc --mode=hold >"$log" 2>&1 &
gpid=$!
for _ in $(seq 1 100); do grep -q "HOLD child_pid=" "$log" && break; sleep 0.1; done
child="$(sed -n 's/.*HOLD child_pid=\([0-9]*\).*/\1/p' "$log")"
if [ -z "$child" ]; then echo "FAIL: hold mode did not start"; cat "$log"; fail=1; else
  echo "godot pid $gpid, server pid $child; sending SIGTERM to Godot"
  kill -TERM "$gpid"; wait "$gpid" 2>/dev/null
  sleep 1.5
  if alive "$child"; then echo "FAIL: server $child survived Godot exit"; kill "$child"; fail=1; else echo "PASS: server gone after Godot exit"; fi
fi

echo "######## orphan check: Godot killed with SIGKILL"
"$GODOT" --headless --path "$proof" --script res://tests/run_proof.gd -- --transport=ipc --mode=hold >"$log" 2>&1 &
gpid=$!
for _ in $(seq 1 100); do grep -q "HOLD child_pid=" "$log" && break; sleep 0.1; done
child="$(sed -n 's/.*HOLD child_pid=\([0-9]*\).*/\1/p' "$log")"
if [ -z "$child" ]; then echo "FAIL: hold mode did not start"; cat "$log"; fail=1; else
  echo "godot pid $gpid, server pid $child; sending SIGKILL to Godot"
  kill -KILL "$gpid"; wait "$gpid" 2>/dev/null
  gone=""
  for i in $(seq 1 30); do if ! alive "$child"; then gone=$i; break; fi; sleep 0.1; done
  if [ -n "$gone" ]; then echo "PASS: server gone ~$((gone * 100)) ms after SIGKILL"; else echo "FAIL: server $child survived SIGKILL of Godot"; kill "$child"; fail=1; fi
fi
rm -f "$log"

if [ "${1:-}" = "--bench" ]; then
  for transport in native ipc; do
    echo "######## bench: $transport"
    run --transport=$transport --mode=bench 2>&1 | grep -E "RESULT|ERROR|FAIL"
  done
fi

if [ $fail -ne 0 ]; then echo "PROOF: FAIL"; exit 1; fi
echo "PROOF: PASS"
