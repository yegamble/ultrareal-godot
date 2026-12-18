#!/usr/bin/env bash
# Run the memory-only regional trial outside the installed game.
# GODOT=/path/to/godot tools/region_trial.sh [--routes-only|--map-only|--stills] [seed=7]
# Pass --sim-transport=ipc or --sim-transport=native to select one.
# For windowed evidence pass capture=/absolute/output/directory. With
# --map-only this writes countries.jpg, zoom.jpg and local.jpg per transport.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
godot="${GODOT:-godot}"
work="$(mktemp -d "${TMPDIR:-/tmp}/ultrareal-region.XXXXXX")"
trap 'rm -rf "$work"' EXIT
transports=(ipc native)
args=()
mode=""
capture=""
for arg in "$@"; do
    case "$arg" in
        --sim-transport=ipc|--sim-transport=native) transports=("${arg#*=}") ;;
        capture=/*) capture="${arg#*=}" ;;
        --routes-only|--map-only|--stills)
            if [ -n "$mode" ]; then echo "choose one trial mode" >&2; exit 2; fi
            mode="$arg"; args+=("$arg") ;;
        seed=*) args+=("$arg") ;;
        *) echo "unknown argument: $arg" >&2; exit 2 ;;
    esac
done
if { [ -z "$capture" ] && [ "$mode" = --stills ]; } || { [ -n "$capture" ] && [ "$mode" = --routes-only ]; }; then
    echo "--stills requires capture=... and --routes-only runs headless" >&2
    exit 2
fi
# Do not overlay tagged binaries on an ordinary project or share imported
# extensions, shader settings or a save directory with the player.
mkdir -p "$work"/{game,tools,saves,home}
tar -C "$repo/game" --exclude='./bin' --exclude='./.godot' -cf - . | tar -C "$work/game" -xf -
cp "$repo/tools/build_core.sh" "$work/tools/"
GOFLAGS="${GOFLAGS:-} -tags=regiontrial" CORE_ROOT="$repo" "$work/tools/build_core.sh"
export HOME="$work/home" XDG_CONFIG_HOME="$work/home/config" XDG_DATA_HOME="$work/home/data"
export ULTRAREAL_UNATTENDED=1 ULTRAREAL_SAVE_ROOT="$work/saves"
"$godot" --headless --path "$work/game" --log-file "$work/import.log" --import </dev/null >"$work/scan.log" 2>&1 || { tail -40 "$work/scan.log"; exit 1; }
for transport in "${transports[@]}"; do
    run=(--headless --fixed-fps 8 -s res://bench/region_trial.gd)
    extra=()
    if [ -n "$capture" ]; then
        script=res://bench/region_capture.gd
        if [ "$mode" = --map-only ]; then script=res://bench/region_trial.gd; fi
        run=(--fixed-fps 6 --windowed --resolution 800x450 --audio-driver Dummy --rendering-method forward_plus -s "$script")
        out="$capture/$transport"
        mkdir -p "$out"
        git -C "$repo" rev-parse HEAD > "$out/revision.txt"
        extra+=("capture=$out")
    fi
    "$godot" --path "$work/game" --log-file "$work/$transport.log" "${run[@]}" -- \
        "--sim-transport=$transport" ${args[@]+"${args[@]}"} ${extra[@]+"${extra[@]}"} </dev/null 2>&1 | tee "$work/stdout"
    if grep -Eq 'SCRIPT ERROR|Parse Error|^ERROR:|^WARNING: ObjectDB instances leaked' "$work/stdout"; then exit 1; fi
    grep -Eq '^REGION (capture )?PASS( |$)' "$work/stdout" || { echo "trial did not complete" >&2; exit 1; }
done
