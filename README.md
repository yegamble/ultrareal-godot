# Ultrareal

A procedural open-world simulation. A **Go simulation core** generates and owns
the world (terrain, settlements, buildings, structural state, environment,
population, persistence); **Godot 4.5** renders it and runs local Jolt physics.
The two exchange batched binary frames, either in-process (native GDExtension)
or with the core as a child process (`ultrareal-sim`, TCP loopback). No server,
network or external database is needed.

## Status

Early development. What works today, verified by named tests or CI runs, is in
[`ACCEPTANCE.md`](ACCEPTANCE.md); the dated log is [`PROGRESS.md`](PROGRESS.md),
measured numbers are in [`BENCHMARKS.md`](BENCHMARKS.md). In short:

- Working end to end: deterministic terrain/settlement/vegetation streaming from a
  seed, buildings with interiors, destruction into Jolt debris, pushing props,
  digging, environment (time, weather), save / quit / relaunch / load with
  everything restored, on both transports.
- The core simulates residents. Godot shows nearby people in the world and on the map.
- For a [country map](docs/reports/geography.md), choose the `small_city`,
  `metropolis` or `region` preset. Press **M** and choose **Countries** after the survey finishes.
  The map marks planned sites. Only the existing settlement is built in the world.
- The separate [Tern Coast map trial](docs/reports/region-atlas.md) shows built
  roads and three occupied sites together with the country plan. Run
  `tools/region_trial.sh --map-only seed=7` to check both transports in memory.
- Packaged builds run on macOS (verified locally and in CI), Windows and Linux
  (verified in CI by the release workflow's smoke test; see ACCEPTANCE.md for
  exactly which platform ran what).
- Only Low reaches 60 FPS on the reference laptop (Apple M2); see BENCHMARKS.md.

## Explore Highland Crossing

Choose **Create world → Highland Crossing**, leave the width at **8192 m**
and enter **7** for the seed. Press **M** to see the route. You start in
the suburb, about 600 m west of the world centre.

| From the suburb | Along the main road |
| --- | --- |
| West | Pass through the brick town and continue into woodland. |
| East | Cross the city, follow the foothills through the mountain pass, then head into the dunes beyond the road. |

The road, pavements and buildings share a single streaming world. Edge
lines break into dashes as you approach a settlement. Look for marked
crossings near the side streets. The regional map and distant ridges load
in the background while you explore.

You can adjust vegetation and housing density without changing the route.
Changing the width switches to custom generation. The default world
remains Suburb.

## Layout

`core/` Go module (`ultrareal/core`) · `game/` Godot project · `bridge/` native
GDExtension glue (C) · `tools/` scripts · `docs/` protocol, reports, benchmark data.

## Requirements (development)

- Go 1.26.12+ (cgo enabled for the native library)
- Godot 4.5.2 stable (default path `/Applications/Godot.app/Contents/MacOS/Godot`; set `GODOT=/path/to/godot` otherwise)
- For the native library: a C compiler and cmake ≥ 3.20 (macOS: Xcode CLT; Linux: gcc;
  Windows: MSYS2 UCRT64 `gcc cmake ninja` — MSVC cannot link Go c-archives)

## Build and run

    tools/build_core.sh                      # core -> game/bin (ultrareal-sim + native library if buildable)
    $GODOT --path game                       # run the game (main menu -> Create world)
    $GODOT --path game -- --sim-transport=ipc   # force a transport (native | ipc | auto)

`tools/build_core.sh --no-native` builds only the IPC binary (no C toolchain
needed); the game then uses IPC automatically. `tools/build.sh --all`
cross-compiles `ultrareal-sim` for all six OS/arch targets.

## Test

    tools/test.sh            # everything CI runs: gofmt, vet, staticcheck, go test -race and
                             # without -race, builds the core, Godot tests on both transports
    tools/test.sh --short    # shorter Go tests
    tools/test_godot.sh [filter]   # Godot tests only (needs tools/build_core.sh first)
    tools/run_milestone.sh   # the milestone flow (create -> modify -> save -> quit -> relaunch -> load -> verify)

`tools/test.sh` fails, rather than skips, when the core is missing
(`ULTRAREAL_NO_SKIP=1`), and lists every intentional skip with a count.

## Benchmarks

    tools/bench.sh [scenario|all] [low|medium|high|ultra|all]   # real-core scenarios -> docs/benchmarks/

See [`BENCHMARKS.md`](BENCHMARKS.md) for scenarios, conditions and results.

## Package

    tools/package.sh macos            # -> dist/ultrareal-<version>-macos.zip (universal .app)
    tools/package.sh linux-x86_64     # -> dist/ultrareal-<version>-linux-x86_64.tar.gz
    tools/package.sh windows-x86_64   # -> dist/ultrareal-<version>-windows-x86_64.zip
    # also linux-arm64, windows-arm64; --no-native for an IPC-only package

A package contains the exported game, the `ultrareal-sim` core binary for that
platform (next to the executable; `Contents/MacOS` on macOS) and the native
library when the build host matches the target (cgo needs a native toolchain).
Players need nothing else: no Go, no Godot, no environment variables. The game
uses the native library when it is present and falls back to the IPC core
automatically. Saves and settings go to the user data directory
(`~/Library/Application Support/Godot/app_userdata/Ultrareal` on macOS,
`~/.local/share/godot/app_userdata/Ultrareal` on Linux,
`%APPDATA%\Godot\app_userdata\Ultrareal` on Windows).

Export templates: `tools/fetch_godot.sh <cache-dir> <platform>` downloads the
editor and only the templates a platform needs (verified against the release
SHA512 sums) and installs them; the 1.3 GB template archive is deleted after
extraction. Smoke-test a package with
`tools/run_milestone.sh out --exe=<exported executable> --headless --clean-env --transport=native|ipc`.

## Releases

`.github/workflows/release.yml` runs on tags `v*` and manually (workflow_dispatch
with a tag input). It builds every package on its own runner (Linux x86_64 and
arm64, macOS universal, Windows x86_64 and arm64), smoke-tests each package from
its archive alone in an empty environment on both transports, and attaches the
archives plus `SHA256SUMS.txt` to a **draft** release for a human to publish.
Pull requests that touch packaging run the same build and smoke tests without a release.

Not done (needed before public distribution):
- **macOS**: packages are ad-hoc signed only. Distribution needs a Developer ID
  Application certificate, hardened-runtime signing of the app, the dylib and
  `ultrareal-sim`, notarization (`notarytool`) and stapling. Downloaded unsigned
  apps are blocked by Gatekeeper (right-click → Open, or `xattr -dr com.apple.quarantine`).
- **Windows**: executables and the DLL are unsigned (SmartScreen warnings);
  needs an Authenticode certificate. The IPC transport opens a loopback port,
  which some firewalls may prompt about; the native transport does not.
- **Linux**: plain tarball; no AppImage/Flatpak. The native library needs glibc ≥ 2.35
  (built on Ubuntu 22.04); the IPC core is static.

## Documents

`ARCHITECTURE.md` · `docs/PROTOCOL.md` · `ROADMAP.md` · `TASKS.md` · `DECISIONS.md` ·
`PROGRESS.md` · `BENCHMARKS.md` · `ACCEPTANCE.md` · `AGENTS.md` · `docs/reports/`
