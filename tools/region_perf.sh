#!/usr/bin/env bash
# R2 High timings on a quiet GPU host. One clean round pairs the dba41b5
# suburb with HEAD suburb and both HEAD regional walks. No captures.
# GODOT=/path/to/godot tools/region_perf.sh out=/absolute/new/directory
# Optional: --sim-transport=ipc|native, --repeat=N (default 3, <3 diagnostic).
# Set ULTRAREAL_GPU_DRIVER to the actual version if Godot cannot report it.
# The submitted runner is taken from HEAD. Build tools as for region_trial.sh,
# plus Python 3 for timed subprocesses and checking the raw timing files.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
base=dba41b5950d34dbde40a0be068edf730c7e71fbc
head="$(git -C "$repo" rev-parse HEAD)"
out=""
repeat=3
transports=(ipc native)
for arg in "$@"; do
    case "$arg" in
        out=/*) out="${arg#*=}" ;;
        --sim-transport=ipc|--sim-transport=native) transports=("${arg#*=}") ;;
        --repeat=*) repeat="${arg#*=}" ;;
        *) echo "Unknown argument: $arg" >&2; exit 2 ;;
    esac
done
if [[ -z "$out" || ! "$repeat" =~ ^[1-9][0-9]*$ || -e "$out" ]]; then
    echo "Specify out=/absolute/new/directory and a positive repeat count" >&2
    exit 2
fi
godot="$(command -v "${GODOT:-godot}")"
command -v python3 >/dev/null
work="$(mktemp -d "${TMPDIR:-/tmp}/ultrareal-perf.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$out"
printf 'base=%s\nhead=%s\n' "$base" "$head" | tee "$out/revisions.txt"
export ULTRAREAL_UNATTENDED=1
unset ULTRAREAL_SIM  # always launch the IPC core built for this revision
build=()
if [[ "${transports[*]}" == ipc ]]; then build=(--no-native); fi
for variant in suburb base region; do
    rev="$head"
    flags=""
    if [[ "$variant" == base ]]; then rev="$base"; fi
    if [[ "$variant" == region ]]; then flags="-tags=regiontrial"; fi
    tree="$work/$variant"
    mkdir -p "$tree"/{home,saves}
    git -C "$repo" archive "$rev" game core bridge tools/build_core.sh | tar -C "$tree" -xf -
    if [[ "$variant" == base ]]; then
        # R1 predates the harness. Only these two bench scripts are overlaid.
        cp "$work/suburb/game/bench"/region_{perf,session}.gd{,.uid} "$tree/game/bench/"
    fi
    # Archives have no Git metadata. The run records their exact SHAs above.
    CORE_ROOT="$tree" GOFLAGS="-buildvcs=false $flags" "$tree/tools/build_core.sh" ${build[@]+"${build[@]}"}
    if [[ "${transports[*]}" == *native* ]]; then test -s "$tree/game/bin/ultrareal_native.gdextension"; fi
    HOME="$tree/home" XDG_CONFIG_HOME="$tree/home/config" XDG_DATA_HOME="$tree/home/data" ULTRAREAL_SAVE_ROOT="$tree/saves" \
        "$godot" --headless --path "$tree/game" --import --log-file "$tree/import.log" </dev/null >"$out/$variant-import.log" 2>&1
done
python3 - "$godot" "$work" "$out" "$base" "$head" "$repeat" "${transports[@]}" <<'PY'
import csv, json, math, os, statistics, subprocess, sys
from pathlib import Path

godot, work, output, base, head, repeat, *transports = sys.argv[1:]
work, output = Path(work), Path(output)
cases = ("base", "suburb", "link0", "link1")


def measure(tr, case, index):
    name = f"{tr}-{index}-{case}"
    print(name, flush=True)
    stem = output / name
    home = work / "runs" / name
    (home / "saves").mkdir(parents=True)
    env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / "config"),
               XDG_DATA_HOME=str(home / "data"), ULTRAREAL_SAVE_ROOT=str(home / "saves"))
    variant = "region" if case.startswith("link") else case
    args = [godot, "--path", work / variant / "game", "--log-file", home / "godot.log",
            "--windowed", "--resolution", "800x450", "--audio-driver", "Dummy",
            "--rendering-method", "forward_plus", "-s", "res://bench/region_perf.gd", "--",
            f"case={case}", f"out={stem}.json", f"revision={base if case == 'base' else head}",
            f"run={index}", f"--sim-transport={tr}"]
    log = stem.with_suffix(".log")
    with log.open("w") as f:
        subprocess.run(args, env=env, timeout=600, stdin=subprocess.DEVNULL,
                       stdout=f, stderr=subprocess.STDOUT, check=True)
    if any(line.startswith(("SCRIPT ERROR", "ERROR:", "BENCH_FAIL")) for line in log.read_text().splitlines()):
        sys.exit(f"Engine error in {log}")
    d = json.loads(stem.with_suffix(".json").read_text())
    with stem.with_suffix(".csv").open() as f:
        samples = sorted(float(row["frame_ms"]) for row in csv.DictReader(f))
    if not (d["ok"] and d["transport"] == tr and d["case_name"] == case and d["seed"] == "7"
            and d["core_version"] and d["core_version"].endswith(" regiontrial") == case.startswith("link")
            and d["preset"] == "High" and d["resolution"] == [1600, 900] and not d["vsync"]
            and d["warmup_s"] == 10 and d["warmup_draws"] >= 2 and d["drawn_ms"] >= 35000
            and d["settled"]["ready"] and d["godot"]["draw_calls_avg"] > 0
            and len(samples) == d["frames_drawn"] >= 2 and d["frame"]["p95_ms"] > 0
            and not d["frames_without_ground_under_viewer"] and not d["collision_missing_frames"]):
        sys.exit(f"Invalid or incomplete timing run: {name}")
    for when in ("start", "end"):
        stats = d["core"][when]
        if stats["frames_invalid"] or not all(k in stats for k in ("outbox_control", "outbox_bulk", "npc_active")):
            sys.exit(f"Invalid core telemetry: {name}")
    # CSV samples are rounded to 0.01 ms. Gate on the unrounded nearest ranks.
    for percentile in (50, 95, 99):
        sample = samples[math.ceil(len(samples) * percentile / 100) - 1]
        if abs(sample - d["frame"][f"p{percentile}_ms"]) > .0051:
            sys.exit(f"CSV mismatch: {name} p{percentile}")
    return d


def compare(rounds):
    clean = []
    keys = ("engine", "cpu", "gpu", "driver", "api", "renderer", "resolution", "window_size",
            "upscaler", "render_scale", "view_distance_m", "terrain_radius_m", "speed_mps", "fov")
    reference = rounds[0]["base"]
    for group in rounds:
        for case, d in group.items():
            path = rounds[0]["base" if case == "suburb" else case]["path_sha256"]
            if path != d["path_sha256"] or any(d[k] != reference[k] for k in keys):
                sys.exit(f"Unmatched camera path or render settings: {case}")
        if not any(d["contended"] for d in group.values()):
            clean.append(group)
    result = {"clean_rounds": [g["base"]["run"] for g in clean], "status": "BLOCKED"}
    if any(name in reference["gpu"].lower() for name in ("llvmpipe", "softpipe", "swiftshader")):
        return dict(result, reason="Software renderer")
    if not reference["driver"] or not all(s.strip() for s in reference["driver"]) or not reference["gpu"] or not reference["cpu"]:
        return dict(result, reason="Missing hardware or driver metadata (see ULTRAREAL_GPU_DRIVER)")
    if len(clean) >= 3:
        med = {c: statistics.median(g[c]["frame"]["p95_ms"] for g in clean) for c in cases}
        ratio = {c: med[c] / med["base"] for c in cases[1:]}
        ok = ratio["suburb"] <= 1.10 and max(ratio["link0"], ratio["link1"]) <= 1.25
        result.update(median_p95_ms=med, ratio=ratio, status="PASS" if ok else "FAIL")
    return result


runs = {tr: [] for tr in transports}
for i in range(1, int(repeat) + 1):
    for tr in transports:
        runs[tr].append({case: measure(tr, case, i) for case in cases})
summary = {tr: compare(groups) for tr, groups in runs.items()}
text = json.dumps(summary, indent=2)
(output / "summary.json").write_text(text + "\n")
print(text)
sys.exit(0 if all(s["status"] == "PASS" for s in summary.values()) else 1)
PY
