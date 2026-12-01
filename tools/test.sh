#!/usr/bin/env bash
# Runs every check CI runs. Usage: tools/test.sh [--short]
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root/core"
test -z "$(gofmt -l .)" || { echo "gofmt needed:"; gofmt -l .; exit 1; }
go vet ./...
go test -race ${1:-} ./...
if [ -x "$root/tools/test_godot.sh" ]; then "$root/tools/test_godot.sh"; fi
