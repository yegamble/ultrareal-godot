#!/usr/bin/env bash
# Builds the ultrareal-sim IPC process.
#
#   tools/build.sh          host platform -> game/bin/<goos>-<goarch>/ultrareal-sim[.exe]
#   tools/build.sh --all    linux/darwin/windows x amd64/arm64 (CGO_ENABLED=0)
#
# Binaries are stripped (-s -w) and trimmed (-trimpath) to keep them small.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root/core"

targets=()
if [ "${1:-}" = "--all" ]; then
  targets=(linux/amd64 linux/arm64 darwin/amd64 darwin/arm64 windows/amd64 windows/arm64)
elif [ -n "${1:-}" ]; then
  echo "usage: tools/build.sh [--all]" >&2
  exit 2
else
  targets=("$(go env GOOS)/$(go env GOARCH)")
fi

for t in "${targets[@]}"; do
  goos="${t%/*}"
  goarch="${t#*/}"
  ext=""
  [ "$goos" = "windows" ] && ext=".exe"
  out="$root/game/bin/$goos-$goarch/ultrareal-sim$ext"
  mkdir -p "$(dirname "$out")"
  CGO_ENABLED=0 GOOS="$goos" GOARCH="$goarch" \
    go build -trimpath -ldflags "-s -w" -o "$out" ./cmd/ultrareal-sim
  echo "built $out ($(du -h "$out" | cut -f1))"
done
