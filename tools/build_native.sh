#!/usr/bin/env bash
# Builds the native bridge for the host platform:
#   1. core/cabi as a Go c-archive (the C ABI of docs/PROTOCOL.md),
#   2. bridge/ (pure-C GDExtension) linking that archive, via cmake,
#   3. the IPC server (core/cmd/ultrareal-sim, the same engine as the library).
# Outputs land in bridge/proof/bin/ (git-ignored); intermediates in build/native/.
#
# Usage: tools/build_native.sh [--debug]
# Env:   OUT_DIR (default bridge/proof/bin), CMAKE_GENERATOR, CC (C compiler for cgo and cmake)
#        ARCH=x86_64|arm64 cross-builds the other architecture on macOS (clang -arch)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
build_type=Release
[ "${1:-}" = "--debug" ] && build_type=Debug

case "$(uname -s)" in
  Darwin) platform=macos; ext=dylib; exe="" ;;
  Linux) platform=linux; ext=so; exe="" ;;
  MINGW*|MSYS*|CYGWIN*) platform=windows; ext=dll; exe=".exe" ;;
  *) echo "unsupported OS: $(uname -s)" >&2; exit 1 ;;
esac
case "$(uname -m)" in
  arm64|aarch64) arch=arm64 ;;
  x86_64|amd64) arch=x86_64 ;;
  *) echo "unsupported arch: $(uname -m)" >&2; exit 1 ;;
esac

goarch=$([ "$arch" = arm64 ] && echo arm64 || echo amd64)
cmake_extra=()
if [ -n "${ARCH:-}" ] && [ "$ARCH" != "$arch" ]; then
  [ "$platform" = macos ] || { echo "ARCH override is only supported on macOS" >&2; exit 1; }
  arch="$ARCH"
  goarch=$([ "$arch" = arm64 ] && echo arm64 || echo amd64)
  export CC="clang -arch $arch"
  cmake_extra=(-DCMAKE_OSX_ARCHITECTURES="$arch")
fi

out_dir="${OUT_DIR:-$root/bridge/proof/bin}"
work="$root/build/native/$platform.$arch"
mkdir -p "$out_dir" "$work"

echo "== go c-archive (core/cabi) -> $work/libur_core.a"
(cd "$root/core" && CGO_ENABLED=1 GOARCH=$goarch go build -buildmode=c-archive -trimpath -o "$work/libur_core.a" ./cabi)

echo "== bridge (cmake, $build_type)"
cmake -S "$root/bridge" -B "$work/cmake" -DCMAKE_BUILD_TYPE="$build_type" \
  -DUR_CORE_ARCHIVE="$work/libur_core.a" \
  -DUR_OUTPUT_NAME="ultrareal_native.$platform.$arch" \
  -DUR_OUTPUT_DIR="$out_dir" ${cmake_extra[@]+"${cmake_extra[@]}"} >/dev/null
cmake --build "$work/cmake" --config "$build_type" --parallel

echo "== IPC server (ultrareal-sim)"
(cd "$root/core" && CGO_ENABLED=0 GOARCH=$goarch go build -trimpath -o "$out_dir/ultrareal-sim$exe" ./cmd/ultrareal-sim)

lib="$out_dir/libultrareal_native.$platform.$arch.$ext"
test -f "$lib" || { echo "expected $lib" >&2; exit 1; }
ls -l "$lib" "$out_dir/ultrareal-sim$exe"
