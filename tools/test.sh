#!/usr/bin/env bash
# Runs every check CI runs, from a fresh clone. Usage: tools/test.sh [--short] [--no-godot]
#   gofmt, go vet, staticcheck, go test -race, go test (non-race: tests that skip
#   under -race), then builds the core into game/bin (tools/build_core.sh) and runs
#   the Godot tests with ULTRAREAL_NO_SKIP=1 (a missing core is a failure, not a skip).
# Every intentional skip is listed and counted at the end.
# Env: ULTRAREAL_NO_SKIP=0 allows Godot tests to skip (they are still counted),
#      STATICCHECK=0 skips staticcheck (needs network the first time), GODOT=...
#      GO_TEST_TIMEOUT (default 30m: a shared, loaded machine needs more than go's 10m)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
short=""
godot=1
for a in "$@"; do
	case "$a" in
		--short) short="-short" ;;
		--no-godot) godot=0 ;;
		*) echo "usage: tools/test.sh [--short] [--no-godot]" >&2; exit 2 ;;
	esac
done
log="$(mktemp -d)"
trap 'rm -rf "$log"' EXIT
cd "$root/core"
echo "== gofmt"
test -z "$(command gofmt -l .)" || { echo "gofmt needed:"; command gofmt -l .; exit 1; }
echo "== go vet"
go vet ./...
if [ "${STATICCHECK:-1}" = 1 ]; then
	echo "== staticcheck"
	go run honnef.co/go/tools/cmd/staticcheck@v0.8.2 ./...
fi
gotest() { # <label> <args...>: verbose run to a file; prints package results, failures and skips
	local label="$1"; shift
	echo "== go test $label"
	set +e
	go test "$@" -timeout "${GO_TEST_TIMEOUT:-30m}" -v ./... >"$log/$label.txt" 2>&1
	local rc=$?
	set -e
	grep -E '^(ok|FAIL|panic:)|^[[:space:]]*--- FAIL' "$log/$label.txt" || true
	grep -E '^[[:space:]]*--- SKIP' "$log/$label.txt" | sed 's/^[[:space:]]*//' >"$log/$label.skips" || true
	if [ $rc -ne 0 ]; then
		echo "go test $label failed (exit $rc); failing output:"
		grep -B2 -A25 -E '^[[:space:]]*--- FAIL' "$log/$label.txt" | head -200
		exit $rc
	fi
}
gotest race -race $short
gotest norace $short   # tests that skip under -race (e.g. full erosion) run here
cd "$root"
gskip=0
if [ "$godot" = 1 ]; then
	echo "== build the core into game/bin"
	"$root/tools/build_core.sh"
	export ULTRAREAL_NO_SKIP="${ULTRAREAL_NO_SKIP:-1}"
	"$root/tools/test_godot.sh" | tee "$log/godot.txt"
	gskip=$(grep -c '^SKIP  ' "$log/godot.txt" || true)
fi
echo
echo "== skipped tests (intentional; each has a reason)"
for l in race norace; do
	n=$(wc -l <"$log/$l.skips" | tr -d ' ')
	echo "go test ($l): $n skipped"
	sed 's/^/    /' "$log/$l.skips"
done
echo "godot: $gskip skipped${ULTRAREAL_NO_SKIP:+ (ULTRAREAL_NO_SKIP=$ULTRAREAL_NO_SKIP)}"
[ "$godot" = 1 ] && grep '^SKIP  ' "$log/godot.txt" | sed 's/^/    /' || true
echo "SUMMARY: all checks passed"
