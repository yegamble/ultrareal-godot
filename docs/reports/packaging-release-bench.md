# Packaging, release workflow, CI hygiene, benchmark scenarios

Date: 2026-12-01. Branch `build/packaging-release-bench` (benchmarks built on
`build/bench-scenarios`, merged into it). Godot 4.5.2-stable official templates, Go 1.26.

Status tags: **VERIFIED (local)** executed on the dev Mac (Apple M2, macOS 26);
**VERIFIED (CI)** executed on GitHub-hosted runners, run URL given;
**UNVERIFIED** not executed, reason given.

## 1. Packages

`tools/package.sh <platform>` builds one self-contained package:

| platform | archive | contents | native library |
|---|---|---|---|
| `macos` | `ultrareal-<v>-macos.zip` | `Ultrareal.app` (universal arm64 + x86_64): `Contents/MacOS/{Ultrareal, ultrareal-sim}`, `Contents/Frameworks/libultrareal_native.macos.universal.dylib`, `Contents/Resources/Ultrareal.pck`; ad-hoc signed | yes (both arches built on one Mac, `lipo`) |
| `linux-x86_64` | `.tar.gz` | `Ultrareal/{Ultrareal.x86_64, Ultrareal.pck, ultrareal-sim, libultrareal_native.linux.x86_64.so, PACKAGE.txt}` | yes (built on ubuntu-22.04, glibc 2.35) |
| `linux-arm64` | `.tar.gz` | same with `.arm64` | yes (ubuntu-22.04-arm) |
| `windows-x86_64` | `.zip` | `Ultrareal/{Ultrareal.exe, Ultrareal.console.exe, Ultrareal.pck, ultrareal-sim.exe, libultrareal_native.windows.x86_64.dll, PACKAGE.txt}` | yes (MSYS2 UCRT64 gcc, DLL linked `-static`) |
| `windows-arm64` | `.zip` | same with arm64 binaries | yes (windows-11-arm, MSYS2 CLANGARM64 clang) |

How it works:
- The script exports from a clean copy of `game/` (the developer's `game/bin` and
  `.godot` are untouched), builds `ultrareal-sim` with `CGO_ENABLED=0` for the
  target (static, cross-compiled from any host), builds the native library only
  when the host OS/arch matches the target (cgo needs a native toolchain; macOS
  builds both arches), writes a `.gdextension` that lists only that library, runs
  `--import` and `--export-release "<preset>"` (presets in `game/export_presets.cfg`),
  then places `ultrareal-sim` next to the executable (`Contents/MacOS` on macOS),
  signs on macOS (inside out: dylib, `ultrareal-sim`, then the bundle), archives
  and writes a `.sha256`.
- When the native library cannot be built, the package is IPC-only: no
  `.gdextension` is exported, so the game never tries to load a missing library,
  and `PACKAGE.txt` says so.
- The exported game finds the core without any setup: `SimIpcTransport.find_server()`
  already looked next to `OS.get_executable_path()`, so **no game code change was
  needed**; the GDExtension export plugin puts the library next to the executable
  (Frameworks on macOS) and Godot loads it from the exported `.gdextension`.
  Saves and settings go to `user://` (the per-user data directory).
- Project settings changed (export-related only): `rendering/textures/vram_compression/import_etc2_astc=true`
  (Godot refuses universal/arm64 exports without it) and
  `application/run/flush_stdout_on_print=true` (smoke-test output survives a crash).
- `bridge/CMakeLists.txt`: the Windows DLL is linked `-static` so it needs no
  `libgcc_s`/`libwinpthread` DLLs (verified: it imports only KERNEL32, ntdll and UCRT `api-ms-win-crt-*`).
- `tests/*` is excluded from exports; `bench/` is included (the milestone driver
  `res://bench/milestone_run.gd` is what the smoke tests run with `-s`).
- Templates: `tools/fetch_godot.sh` downloads the editor and only the templates a
  platform needs, verified against the release SHA512 sums, and deletes the
  1.3 GB archive after extracting. On the dev Mac only `macos.zip` (127 MB) is installed.

Sizes (macOS): app 208 MB on disk, 74 MB zip; `ultrareal-sim` universal, native dylib universal.

## 2. Verification of the packages

The smoke test is `tools/run_milestone.sh <out> --exe=<exported executable> --clean-env
[--headless] --transport=native|ipc --expect-transport=...`: two separate
processes of the exported game run the milestone flow (create a persistent
suburb world → walk on streamed ground → knock out a house's ground-floor walls →
debris settles and is reported → push a prop → dig → save → quit through
Shutdown/Bye → relaunch → load → component states, debris poses, prop pose and
dug terrain identical). `--clean-env` runs under `env -i` with only `HOME` and
`PATH=/usr/bin:/bin:/usr/sbin:/sbin` (no Go, no Godot, no `ULTRAREAL_*`), plus
the Windows system variables a process needs. In CI the package is first
extracted from its archive into an empty directory, so only archive contents are used.

| platform | where | what ran | result |
|---|---|---|---|
| macOS arm64 | dev Mac (local) | exported app, headless, clean env, native and IPC | PASS (both) |
| macOS arm64 | dev Mac (local) | exported app, **windowed** (Metal), clean env, native (auto) and IPC; screenshot of the restored collapse inspected | PASS (both) |
| macOS x86_64 slice | dev Mac under Rosetta (`arch -x86_64`) | exported app, headless, clean env, native and IPC | PASS (both); arch of the spawned `ultrareal-sim` child under Rosetta not checked |
| macOS | dev Mac | IPC-only package (`--no-native`) with `--transport=native` requested | PASS: client logs "native core library not available; using IPC" and the flow passes on IPC |
| macOS | dev Mac | `otool -L` on every Mach-O in the bundle | only `/usr/lib` and `/System/Library` dependencies |
| macOS arm64 | CI `macos-15` | from the zip, headless, clean env, native and IPC | PASS — run [46652761432](https://github.com/yegamble/ultrareal-godot/actions/runs/46652761432) |
| Linux x86_64 | CI `ubuntu-22.04` | from the tar.gz, headless, clean env, native and IPC | PASS — same run |
| Linux arm64 | CI `ubuntu-22.04-arm` | from the tar.gz, headless, clean env, native and IPC | PASS — same run (**first runtime verification on Linux arm64**) |
| Windows x86_64 | CI `windows-2025` | from the zip, `Ultrareal.console.exe --headless`, clean env, native and IPC | PASS — same run (**first runtime verification on Windows**: DLL load, `OS.execute_with_pipe`, parent watching, saves under `%APPDATA%`) |
| Windows arm64 | CI `windows-11-arm` | from the zip, headless, clean env, native and IPC | PASS — same run (**first runtime verification on Windows arm64**) |

Not verified:
- Rendering on Windows and Linux: CI runs headless (no GPU); only the macOS package was run windowed.
- Interactive play of exported builds by a person; window/input behaviour of the export on Windows/Linux.
- Signed/notarized distribution (not done, see README "Releases").

Findings:
- **Godot aborts at startup if an exported `.gdextension` points at a library that
  is missing from the bundle** (macOS: `NSInvalidArgumentException` in `open_dynamic_library`).
  The automatic native→IPC fallback therefore covers "library not shipped / not
  loadable as a class" and "`ur_init` failed", not a user deleting the dylib from
  a bundle. `package.sh` only exports the `.gdextension` when the library is present.
- One of ~14 local exported runs (IPC-only package, headless, during load ~200 on
  the shared machine) exited with no stdout at all; 5 immediate reruns and every
  later run passed. Stdout was block-buffered in release exports, so the cause
  was lost; `flush_stdout_on_print` is now on so a repeat is diagnosable. UNVERIFIED cause.

## 3. Release workflow (`.github/workflows/release.yml`)

- Triggers: tag push `v*` → draft release for the tag (`--prerelease` for tags with
  a `-suffix`); `workflow_dispatch` with optional `tag` input; pull requests that
  touch the packaging files (build + smoke test, no release).
- One job per platform on a matching runner (table in §1), each: cached editor +
  templates (`fetch_godot.sh`, `actions/cache` per runner/platform), `package.sh`,
  dependency listing (`ldd` / `otool -L` / `objdump -p`), smoke test from the
  archive (native then IPC), upload of package and smoke logs.
- `draft release` job: downloads all packages, writes and checks `SHA256SUMS.txt`,
  `gh release create --draft` (only this job has `contents: write`).
- **Executed for real**: tag `v0.1.0-rc.1` on main (`086416d`) → run
  [46675188374](https://github.com/yegamble/ultrareal-godot/actions/runs/46675188374): all five
  package jobs passed their archive-only smoke tests (native and IPC), and the draft
  pre-release `v0.1.0-rc.1` holds the five archives (macOS 75 MB, Windows x86_64 41 MB,
  Windows arm64 34 MB, Linux x86_64 33 MB, Linux arm64 32 MB), their `.sha256` files,
  `SHA256SUMS.txt` and the macOS `PACKAGE.txt`. Not published.

## 4. CI changes (`.github/workflows/ci.yml`, `nightly.yml`)

- `changes` job: a PR that changes only Markdown, `docs/` or `LICENSE` skips the build
  jobs; `ci-ok` still reports (it accepts `skipped` only when `changes` said docs-only,
  otherwise every job must be `success`).
- Concurrency: superseded PR runs are cancelled; pushes to `main` always finish.
- `permissions: contents: read` at the top; write only in the release job (`contents`) and the nightly report job (`issues`).
- New: `staticcheck` (v0.8.2) in the core job, `govulncheck` (v1.10.0) job,
  `core-norace` job running the suite without `-race` (tests that skip under `-race`,
  e.g. `terrain.TestFullErosionDeterministic`, now run in CI). Go test output lists
  every skip with a count.
- The six cross-build jobs are one job (same coverage, one runner, one module cache).
- Godot editor download goes through `fetch_godot.sh` (SHA512-verified, cached).
- Timeouts on every job. Every action is pinned by full commit SHA with the version in a comment (checkout v7.0.1, setup-go v7.1.0, cache v6.1.0, upload-artifact v7.0.2, download-artifact v8.0.2, setup-msys2 v2.34.0); Dependabot now groups action updates into one weekly PR.
- Dependabot PRs #1 (setup-go 5->7), #2 (checkout 4->7), #8 (cache 4->6): each rebased on main, CI green, squash-merged.
- `nightly.yml` (03:17 UTC, and manual): 20 min soak (`ULTRAREAL_SOAK`), 3 min
  fuzzing per decoder (6 targets: proto, transport framing, store data file and
  decoders, settlement delta, vegetation destroyed set; crashers uploaded), the
  native-bridge exit loop at 400 iterations; on failure opens a `nightly-failure`
  issue or comments on the open one.
- `tools/test.sh` now does what CI does from a fresh clone: gofmt, vet, staticcheck,
  `go test -race` and without `-race`, builds the core into `game/bin`, runs the Godot
  tests with `ULTRAREAL_NO_SKIP=1`, and prints every skip with a count.

## 5. Benchmarks

Full method and results: `docs/reports/bench-scenarios.md`, `docs/benchmarks/README.md`,
`BENCHMARKS.md`. Headlines (Apple M2, 1600x900 windowed, vsync off, load 2.4-12,
medians of 2 runs per transport, about ±50 % run-to-run; code under test main `69fceba`):
- `suburb_flythrough` FPS IPC/native: Low 83/82, Medium 35/30, High 17/16, Ultra 9/9; Low 1 % low 42 FPS, p99 24 ms.
- `unbounded_flythrough` (120 m/s): 58 / 114 / 223 / 262 chunks/s Low to Ultra; chunk apply exceeds its budget at Ultra (105-115 %).
- `destruction_stress`: ~4,669 bodies in 20 s, debris cap holds; main-thread spikes up to 273 ms at Ultra.
- Core: heap 20-53 MB, RSS 29-83 MB; GC 0-6 pauses per 20 s window, at most 6.1 ms total. Profile (suburb, Low): the core uses 8.8 % of one core, 67 % in chunk generation (vegetation 42 %, terrain 24 %), about 31 % scheduler wake/park of the mostly idle 7-worker pool; GC about 0.
- 3 h of runs at load 30-240 (other engineers' jobs) were discarded and rerun when the machine was quiet.
- Not run: Experimental preset; non-macOS GPUs. `neighbourhood_walk` is not reproducible (the walker gets stuck).
- Bug found: the native transport crashed in 2 of ~10 forest runs (`Caller thread can't call this function in this node` from the worker-thread chunk decode, then SIGSEGV); not reproduced deterministically; owner game/sim_client.
