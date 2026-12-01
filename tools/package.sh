#!/usr/bin/env bash
# Builds a self-contained, runnable package of the game for one platform:
# the exported Godot game + the `ultrareal-sim` core binary for that platform
# (+ the native GDExtension library when it can be built on this host).
# Players need no Go, Godot or anything else.
#
# Usage: tools/package.sh <platform> [--no-native] [--version=X] [--out=DIR] [--keep]
#   platform: macos | linux-x86_64 | linux-arm64 | windows-x86_64 | windows-arm64
#   --no-native  IPC-only package (skip the native library even if buildable)
#   --version    version string in the archive name (default: git describe)
#   --out        output directory for the archive + .sha256 (default: dist/)
#   --keep       keep the unpacked package under build/package/<platform>/
# Env: GODOT  Godot 4.5.2 editor binary (default: macOS app path, then `godot`)
#      CC     C compiler for the native library (cgo + cmake)
#
# Layout of the result (dist/ultrareal-<version>-<platform>.<zip|tar.gz>):
#   macos:   Ultrareal.app/Contents/MacOS/{Ultrareal,ultrareal-sim}
#            Ultrareal.app/Contents/Frameworks/libultrareal_native.macos.universal.dylib
#            (universal arm64 + x86_64, ad-hoc signed; NOT Developer ID signed/notarized)
#   linux:   Ultrareal/{Ultrareal.<arch>, Ultrareal.pck, ultrareal-sim, libultrareal_native.linux.<arch>.so}
#   windows: Ultrareal/{Ultrareal.exe, Ultrareal.console.exe, Ultrareal.pck, ultrareal-sim.exe,
#            libultrareal_native.windows.<arch>.dll}   (unsigned)
# Native is built only when the host matches the target (cgo needs a native
# toolchain); otherwise the package is IPC-only and says so in PACKAGE.txt.
# The game always falls back from native to IPC automatically.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

platform="${1:-}"
shift || true
native=1
keep=0
version=""
out="$root/dist"
for a in "$@"; do
	case "$a" in
		--no-native) native=0 ;;
		--keep) keep=1 ;;
		--version=*) version="${a#--version=}" ;;
		--out=*) out="${a#--out=}" ;;
		*) echo "unknown option $a" >&2; exit 2 ;;
	esac
done

case "$platform" in
	macos) os=macos; goos=darwin; goarchs=(arm64 amd64); preset="macOS" ;;
	linux-x86_64) os=linux; goos=linux; goarchs=(amd64); preset="Linux x86_64" ;;
	linux-arm64) os=linux; goos=linux; goarchs=(arm64); preset="Linux arm64" ;;
	windows-x86_64) os=windows; goos=windows; goarchs=(amd64); preset="Windows x86_64" ;;
	windows-arm64) os=windows; goos=windows; goarchs=(arm64); preset="Windows arm64" ;;
	*) echo "usage: tools/package.sh macos|linux-x86_64|linux-arm64|windows-x86_64|windows-arm64 [--no-native] [--version=X] [--out=DIR] [--keep]" >&2; exit 2 ;;
esac
garch() { [ "$1" = arm64 ] && echo arm64 || echo x86_64; }

godot="${GODOT:-}"
if [ -z "$godot" ]; then
	if [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then godot=/Applications/Godot.app/Contents/MacOS/Godot
	elif command -v godot >/dev/null 2>&1; then godot="$(command -v godot)"
	else echo "package.sh: Godot 4.5.2 editor not found (set GODOT=...)" >&2; exit 2; fi
fi
[ -n "$version" ] || version="$(git -C "$root" describe --tags --always --dirty 2>/dev/null || echo dev)"

host_os="$(uname -s)"
case "$host_os" in Darwin) host=macos ;; Linux) host=linux ;; MINGW*|MSYS*|CYGWIN*) host=windows ;; *) host=other ;; esac
# Go's host arch, not uname: MSYS2 on Windows arm64 runs an emulated x86_64 shell.
case "$(cd "$root/core" && go env GOHOSTARCH)" in arm64) host_arch=arm64 ;; *) host_arch=x86_64 ;; esac

work="$root/build/package/$platform"
proj="$work/project"
stage="$work/stage"
rm -rf "$work"
mkdir -p "$proj" "$stage" "$out"
out="$(cd "$out" && pwd)"
echo "== package $platform ($version) with $("$godot" --version 2>/dev/null | head -1)"

# 1. A clean copy of the Godot project (the developer's game/bin and .godot stay untouched).
(cd "$root/game" && tar --exclude ./.godot --exclude ./bin -cf - .) | (cd "$proj" && tar -xf -)
mkdir -p "$proj/bin" "$work/core"

# 2. The IPC core binary (pure Go, cross-compiled; universal on macOS).
exe=""; [ "$goos" = windows ] && exe=".exe"
for ga in "${goarchs[@]}"; do
	echo "== ultrareal-sim $goos/$ga"
	(cd "$root/core" && CGO_ENABLED=0 GOOS=$goos GOARCH=$ga go build -trimpath -ldflags "-s -w" -o "$work/core/ultrareal-sim-$ga$exe" ./cmd/ultrareal-sim)
done
if [ "$os" = macos ]; then
	lipo -create -output "$work/core/ultrareal-sim" "$work/core/ultrareal-sim-arm64" "$work/core/ultrareal-sim-amd64"
else
	mv "$work/core/ultrareal-sim-${goarchs[0]}$exe" "$work/core/ultrareal-sim$exe"
fi

# 3. The native GDExtension library, when this host can build it.
native_lib=""
native_note="IPC only: --no-native"
build_native_arch() { # <arch x86_64|arm64> <outdir>
	local arch="$1" dir="$2" goarch cmake_extra=()
	goarch=$([ "$arch" = arm64 ] && echo arm64 || echo amd64)
	local b="$work/native/$arch"
	mkdir -p "$b"
	local cc_env=()
	if [ "$os" = macos ]; then
		cc_env=(CC="clang -arch $arch -mmacosx-version-min=11.0")
		cmake_extra=(-DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0)
	fi
	(cd "$root/core" && env ${cc_env[@]+"${cc_env[@]}"} CGO_ENABLED=1 GOARCH=$goarch \
		go build -buildmode=c-archive -trimpath -o "$b/libur_core.a" ./cabi)
	local gen=()
	[ "$host" = windows ] && gen=(-G Ninja)   # MSYS2 UCRT64/CLANGARM64 toolchain (Go c-archives need MinGW, not MSVC)
	env ${cc_env[@]+"${cc_env[@]}"} cmake -S "$root/bridge" -B "$b/cmake" ${gen[@]+"${gen[@]}"} -DCMAKE_BUILD_TYPE=Release \
		-DUR_CORE_ARCHIVE="$b/libur_core.a" -DUR_OUTPUT_NAME="ultrareal_native.$os.$arch" \
		-DUR_OUTPUT_DIR="$dir" ${cmake_extra[@]+"${cmake_extra[@]}"} >/dev/null
	cmake --build "$b/cmake" --config Release --parallel >/dev/null
	if [ "$os" != macos ] && command -v strip >/dev/null 2>&1; then strip --strip-unneeded "$dir"/libultrareal_native."$os"."$arch".* 2>/dev/null || true; fi
}
if [ "$native" = 1 ]; then
	if ! command -v cmake >/dev/null 2>&1; then
		native_note="IPC only: cmake not found on the build host"
	elif [ "$os" = macos ] && [ "$host" = macos ]; then
		build_native_arch arm64 "$work/native"
		build_native_arch x86_64 "$work/native"
		native_lib="libultrareal_native.macos.universal.dylib"
		lipo -create -output "$proj/bin/$native_lib" \
			"$work/native/libultrareal_native.macos.arm64.dylib" "$work/native/libultrareal_native.macos.x86_64.dylib"
	elif [ "$os" = "$host" ] && [ "$(garch "${goarchs[0]}")" = "$host_arch" ]; then
		build_native_arch "$host_arch" "$proj/bin"
		ext=$([ "$os" = linux ] && echo so || echo dll)
		native_lib="libultrareal_native.$os.$host_arch.$ext"
	else
		native_note="IPC only: native library needs a $platform build host (this is $host/$host_arch)"
	fi
fi
if [ -n "$native_lib" ]; then
	test -f "$proj/bin/$native_lib" || { echo "expected $proj/bin/$native_lib" >&2; exit 1; }
	key=$([ "$os" = macos ] && echo "macos" || echo "$os.$(garch "${goarchs[0]}")")
	# Runtime-loaded extension (SimNativeTransport.RUNTIME_CONFIG): NOT a
	# .gdextension, so it is not in Godot's startup extension list. Godot
	# aborts at startup when a listed library is missing from the bundle;
	# loaded on demand, a missing library degrades to IPC with a message.
	# The library is copied next to the executable after the export (the
	# GDExtension export plugin only handles .gdextension files).
	cat >"$proj/bin/ultrareal_native.gdext" <<EOF
; Written by tools/package.sh for the $platform package; loaded at runtime by
; SimNativeTransport (GDExtensionManager.load_extension).
[configuration]

entry_symbol = "ultrareal_native_init"
compatibility_minimum = "4.4"
reloadable = false

[libraries]

$key = "res://bin/$native_lib"
EOF
	# Ship the config in the .pck (it is not a resource).
	sed -i.bak 's#^include_filter=""#include_filter="bin/*.gdext"#' "$proj/export_presets.cfg"
	rm -f "$proj/export_presets.cfg.bak"
	mv "$proj/bin/$native_lib" "$work/$native_lib"
	native_note="native + IPC: $native_lib (falls back to IPC automatically)"
fi
echo "== $native_note"

# 4. Import + export the project.
echo "== import"
"$godot" --headless --path "$proj" --import >"$work/import.log" 2>&1 || true
case "$os" in
	macos) target="$stage/Ultrareal.app" ;;
	linux) target="$stage/Ultrareal/Ultrareal.$(garch "${goarchs[0]}")" ;;
	windows) target="$stage/Ultrareal/Ultrareal.exe" ;;
esac
mkdir -p "$(dirname "$target")"
echo "== export \"$preset\" -> $target"
set +e
"$godot" --headless --path "$proj" --export-release "$preset" "$target" >"$work/export.log" 2>&1
rc=$?
set -e
if [ $rc -ne 0 ] || [ ! -e "$target" ]; then
	echo "export failed (rc=$rc):" >&2; tail -40 "$work/export.log" >&2; exit 1
fi
grep -E "ERROR|WARNING" "$work/export.log" | grep -v "^WARNING: .*template" | head -20 || true

# 5. Put the core next to the executable; sign on macOS.
case "$os" in
	macos)
		macdir="$target/Contents/MacOS"
		cp "$work/core/ultrareal-sim" "$macdir/ultrareal-sim"
		chmod +x "$macdir/ultrareal-sim"
		if [ -n "$native_lib" ]; then
			mkdir -p "$target/Contents/Frameworks"
			cp "$work/$native_lib" "$target/Contents/Frameworks/$native_lib"
		fi
		if [ "$host" = macos ]; then
			# Ad-hoc signature, inside out: lets the app launch on the machine that
			# built it. Distribution needs Developer ID signing + notarization (not done).
			for f in "$target"/Contents/Frameworks/*.dylib "$macdir/ultrareal-sim"; do
				[ -e "$f" ] && codesign --force --sign - --timestamp=none "$f"
			done
			codesign --force --sign - --timestamp=none "$target"
			codesign --verify --strict --verbose=1 "$target"
		fi
		;;
	*)
		cp "$work/core/ultrareal-sim$exe" "$(dirname "$target")/ultrareal-sim$exe"
		chmod +x "$(dirname "$target")/ultrareal-sim$exe" "$target"
		if [ -n "$native_lib" ]; then
			cp "$work/$native_lib" "$(dirname "$target")/$native_lib"
		fi
		;;
esac
pkgdir=$([ "$os" = macos ] && echo "$stage" || echo "$stage/Ultrareal")
cat >"$pkgdir/PACKAGE.txt" <<EOF
Ultrareal $version ($platform)
Godot: $("$godot" --version 2>/dev/null | head -1)
Core transport: $native_note
Saves and settings live in the user data directory:
  macOS   ~/Library/Application Support/Godot/app_userdata/Ultrareal/
  Linux   ~/.local/share/godot/app_userdata/Ultrareal/
  Windows %APPDATA%\\Godot\\app_userdata\\Ultrareal\\
Unsigned / ad-hoc signed development build: see README.md "Releases".
EOF

# 6. Archive + checksum.
name="ultrareal-$version-$platform"
case "$os" in
	macos)
		archive="$out/$name.zip"; rm -f "$archive"
		if command -v ditto >/dev/null 2>&1; then
			(cd "$stage" && ditto -c -k --sequesterRsrc --keepParent Ultrareal.app "$archive")
			cp "$stage/PACKAGE.txt" "$out/$name.PACKAGE.txt"
		else
			(cd "$stage" && zip -qry "$archive" Ultrareal.app PACKAGE.txt)
		fi
		;;
	linux)
		archive="$out/$name.tar.gz"
		tar -C "$stage" -czf "$archive" Ultrareal
		;;
	windows)
		archive="$out/$name.zip"; rm -f "$archive"
		if command -v zip >/dev/null 2>&1; then
			(cd "$stage" && zip -qr "$archive" Ultrareal)
		else
			(cd "$stage" && 7z a -tzip -bd "$(cygpath -w "$archive" 2>/dev/null || echo "$archive")" Ultrareal >/dev/null)
		fi
		;;
esac
(cd "$out" && { command -v sha256sum >/dev/null 2>&1 && sha256sum "$(basename "$archive")" || shasum -a 256 "$(basename "$archive")"; } >"$(basename "$archive").sha256")
ls -l "$archive"
cat "$archive.sha256"
echo "PACKAGE_DIR=$pkgdir"
echo "PACKAGE_ARCHIVE=$archive"
if [ "$keep" = 0 ]; then
	rm -rf "$work/project" "$work/native" "$work/core"
fi
