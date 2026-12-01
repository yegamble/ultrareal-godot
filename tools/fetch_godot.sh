#!/usr/bin/env bash
# Downloads the official Godot editor for this host and (optionally) only the
# export templates a package needs, verified against the release SHA512-SUMS.
# Used by CI (results cached by actions/cache) and usable locally.
#
# Usage: tools/fetch_godot.sh <dir> [package-platform...]
#   <dir>              cache directory: editor in <dir>/editor, template files in <dir>/templates
#   package-platform   macos | linux-x86_64 | linux-arm64 | windows-x86_64 | windows-arm64
# Env: GODOT_VERSION (default 4.5.2-stable)
# Prints `GODOT=<path to the editor binary>` as its last line, and installs the
# template files into Godot's per-user export_templates/<version> directory.
# The ~1.3 GB template archive is downloaded only when a needed file is missing
# and deleted right after extracting the needed files.
set -euo pipefail
dir="${1:?usage: tools/fetch_godot.sh <dir> [platform...]}"
shift
ver="${GODOT_VERSION:-4.5.2-stable}"
base="https://github.com/godotengine/godot/releases/download/$ver"
mkdir -p "$dir/editor" "$dir/templates"
dir="$(cd "$dir" && pwd)"

sums="$dir/SHA512-SUMS.txt"
[ -s "$sums" ] || curl -fsSL --retry 3 -o "$sums" "$base/SHA512-SUMS.txt"
sha512() { if command -v sha512sum >/dev/null 2>&1; then sha512sum "$1"; else shasum -a 512 "$1"; fi | awk '{print $1}'; }
fetch() { # <asset> <dest>: download and verify one release asset
	local want
	want="$(awk -v n="$1" '$2 == n {print $1}' "$sums")"
	[ -n "$want" ] || { echo "fetch_godot.sh: $1 not in SHA512-SUMS" >&2; exit 1; }
	curl -fsSL --retry 3 -o "$2" "$base/$1"
	[ "$(sha512 "$2")" = "$want" ] || { echo "fetch_godot.sh: checksum mismatch for $1" >&2; rm -f "$2"; exit 1; }
}

case "$(uname -s)" in
	Darwin) asset="Godot_v${ver}_macos.universal.zip"; bin="$dir/editor/Godot.app/Contents/MacOS/Godot" ;;
	Linux) case "$(uname -m)" in aarch64|arm64) a=arm64 ;; *) a=x86_64 ;; esac
		asset="Godot_v${ver}_linux.$a.zip"; bin="$dir/editor/Godot_v${ver}_linux.$a" ;;
	MINGW*|MSYS*|CYGWIN*) case "$(uname -m)" in aarch64|arm64) a=windows_arm64 ;; *) a=win64 ;; esac
		# PROCESSOR_ARCHITECTURE is reliable under emulated shells.
		[ "${PROCESSOR_ARCHITECTURE:-}" = ARM64 ] && a=windows_arm64
		asset="Godot_v${ver}_$a.exe.zip"; bin="$dir/editor/Godot_v${ver}_${a}_console.exe" ;;
	*) echo "fetch_godot.sh: unsupported host $(uname -s)" >&2; exit 1 ;;
esac
if [ ! -e "$bin" ]; then
	echo "== editor $asset" >&2
	fetch "$asset" "$dir/editor.zip"
	(cd "$dir/editor" && unzip -q -o ../editor.zip)
	rm -f "$dir/editor.zip"
	chmod +x "$bin" 2>/dev/null || true
fi

# Template files per package platform (release only; console wrapper on Windows).
need=(version.txt)
for p in "$@"; do
	case "$p" in
		macos) need+=(macos.zip) ;;
		linux-x86_64) need+=(linux_release.x86_64) ;;
		linux-arm64) need+=(linux_release.arm64) ;;
		windows-x86_64) need+=(windows_release_x86_64.exe windows_release_x86_64_console.exe) ;;
		windows-arm64) need+=(windows_release_arm64.exe windows_release_arm64_console.exe) ;;
		*) echo "fetch_godot.sh: unknown platform $p" >&2; exit 2 ;;
	esac
done
missing=()
for f in "${need[@]}"; do [ -e "$dir/templates/$f" ] || missing+=("templates/$f"); done
if [ $# -gt 0 ] && [ ${#missing[@]} -gt 0 ]; then
	echo "== export templates (need ${missing[*]})" >&2
	fetch "Godot_v${ver}_export_templates.tpz" "$dir/templates.tpz"
	unzip -q -o -j "$dir/templates.tpz" "${missing[@]}" -d "$dir/templates"
	rm -f "$dir/templates.tpz"
fi
if [ $# -gt 0 ]; then
	tver="${ver/-/.}"   # 4.5.2-stable -> 4.5.2.stable
	case "$(uname -s)" in
		Darwin) tdir="$HOME/Library/Application Support/Godot/export_templates/$tver" ;;
		Linux) tdir="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$tver" ;;
		*) tdir="$(cygpath -u "$APPDATA")/Godot/export_templates/$tver" ;;
	esac
	mkdir -p "$tdir"
	for f in "${need[@]}"; do cp -f "$dir/templates/$f" "$tdir/$f"; done
	echo "== templates installed in $tdir: ${need[*]}" >&2
fi
"$bin" --version >&2 || true
echo "GODOT=$bin"
