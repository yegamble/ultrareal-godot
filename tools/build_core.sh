#!/usr/bin/env bash
# Builds the Go core for the game into game/bin/ (git-ignored):
#   game/bin/<goos>-<goarch>/ultrareal-sim[.exe]          IPC transport (always)
#   game/bin/libultrareal_native.<platform>.<arch>.<ext>   native transport (GDExtension + c-archive)
#   game/bin/ultrareal_native.gdextension                  written only when the library was built
#
# Usage: tools/build_core.sh [--no-native] [--clean]
#   --no-native  only the IPC binary (no cgo / cmake needed)
#   --clean      remove game/bin and the native intermediates, then exit
# Env: CORE_ROOT  source tree that contains core/ and bridge/ (default: this repo)
#      CC         C compiler for cgo and cmake
# The native library needs cgo, a C compiler and cmake; when they are missing
# the script builds the IPC binary only and says so (the game falls back to IPC).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
src="${CORE_ROOT:-$root}"
bin="$root/game/bin"
native=1
for a in "$@"; do
	case "$a" in
		--no-native) native=0 ;;
		--clean) rm -rf "$bin" "$root/build/native"; echo "cleaned $bin and build/native"; exit 0 ;;
		*) echo "usage: tools/build_core.sh [--no-native] [--clean]" >&2; exit 2 ;;
	esac
done

goos="$(cd "$src/core" && go env GOOS)"
goarch="$(cd "$src/core" && go env GOARCH)"
exe=""
[ "$goos" = windows ] && exe=".exe"
mkdir -p "$bin/$goos-$goarch"
echo "== ultrareal-sim ($goos/$goarch) from $src/core"
(cd "$src/core" && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o "$bin/$goos-$goarch/ultrareal-sim$exe" ./cmd/ultrareal-sim)
ls -l "$bin/$goos-$goarch/ultrareal-sim$exe"

[ "$native" = 1 ] || { rm -f "$bin/ultrareal_native.gdextension"; exit 0; }
if ! command -v cmake >/dev/null 2>&1; then
	echo "build_core.sh: cmake not found; native library skipped (IPC only)" >&2
	rm -f "$bin/ultrareal_native.gdextension"
	exit 0
fi

case "$goos" in darwin) platform=macos; ext=dylib ;; linux) platform=linux; ext=so ;; windows) platform=windows; ext=dll ;; *) echo "unsupported $goos" >&2; exit 1 ;; esac
arch=$([ "$goarch" = arm64 ] && echo arm64 || echo x86_64)
work="$root/build/native/$platform.$arch"
mkdir -p "$work"
echo "== go c-archive (core/cabi)"
(cd "$src/core" && CGO_ENABLED=1 go build -buildmode=c-archive -trimpath -o "$work/libur_core.a" ./cabi)
echo "== bridge (cmake, Release)"
rm -f "$work/cmake/CMakeCache.txt"   # the source tree may differ between runs (CORE_ROOT)
cmake -S "$src/bridge" -B "$work/cmake" -DCMAKE_BUILD_TYPE=Release \
	-DUR_CORE_ARCHIVE="$work/libur_core.a" \
	-DUR_OUTPUT_NAME="ultrareal_native.$platform.$arch" \
	-DUR_OUTPUT_DIR="$bin" >/dev/null
cmake --build "$work/cmake" --config Release --parallel >/dev/null
lib="$bin/libultrareal_native.$platform.$arch.$ext"
test -f "$lib" || { echo "expected $lib" >&2; exit 1; }
# Keep only the library: the archive and cmake tree are large and rebuildable.
rm -f "$work/libur_core.a" "$work/libur_core.h"
cat >"$bin/ultrareal_native.gdextension" <<'EOF'
; Written by tools/build_core.sh next to the library it describes (game/bin is git-ignored),
; so the extension is only registered when the native core has been built.
[configuration]

entry_symbol = "ultrareal_native_init"
compatibility_minimum = "4.4"
reloadable = false

[libraries]

macos.arm64 = "res://bin/libultrareal_native.macos.arm64.dylib"
macos.x86_64 = "res://bin/libultrareal_native.macos.x86_64.dylib"
linux.arm64 = "res://bin/libultrareal_native.linux.arm64.so"
linux.x86_64 = "res://bin/libultrareal_native.linux.x86_64.so"
windows.arm64 = "res://bin/libultrareal_native.windows.arm64.dll"
windows.x86_64 = "res://bin/libultrareal_native.windows.x86_64.dll"
EOF
# Headless runs load only extensions listed here (the editor writes it on import).
mkdir -p "$root/game/.godot"
echo "res://bin/ultrareal_native.gdextension" >"$root/game/.godot/extension_list.cfg"
ls -l "$lib"
