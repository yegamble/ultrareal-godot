# Frame rate at the High preset (verification-2 finding 4)

Branch `perf/high-preset`, 2026-12-01 (local evening; run timestamps in the
JSON are UTC 2026-12-01T23:xx to 2026-12-02T00:xx). Status words as elsewhere:
numbers come only from executed runs; anything not run says so.

## Result

**60 FPS at High on this machine: FAIL.** The walk through the default
suburb at High runs at **13-16 FPS** (frame avg 63-74 ms, p95 83-90 ms) after
the fixes, 13-15 FPS before. The frame is **GPU-bound**: the draw phase is
59-69 ms of it, the whole main-thread CPU work (physics, process, render
CPU) about 9-11 ms. The fixes removed the main-thread stalls (process phase
p99 62-79 ms -> 9-13 ms) but cannot move the average, which is GPU time.
Low reaches 60 FPS on average (80-99 FPS after, 53-103 FPS across all runs);
Medium does not (18-23 FPS).

## Machine and method

- **Machine:** MacBook Air M2 (`Mac14,2`: 8-core CPU 4P+4E, 10-core GPU,
  24 GB, **fanless**), macOS 26, Godot 4.5.2 Forward+ on Metal.
- **Window / resolution:** 1600x900 window (the project does not enable
  hiDPI: the root viewport is 1600x900 on the 2x display), vsync off,
  `max_fps` 0. 3D resolution = 1600x900 x render scale: High 0.85 with
  MetalFX temporal (1360x765), Medium 0.80 MetalFX, Low 0.67 FSR 1.
- **Machine state:** I was the only agent running builds or tests. The
  1-minute load average was 2.2-4.3 in every published run (a background
  menu-bar app used ~1 core throughout). The **GPU was not exclusive**: the
  owner's desktop (a browser in front) shared it, and the Godot window was
  often on another Space (see "occluded window" below). Repeat runs of the
  same cell still differ by up to 2x (Low 54 vs 103 FPS); treat single cells
  as +/-50 % and trust the interleaved before/after pairs and the in-process
  A/B ratios more than absolute values.
- **Scenario (new):** `neighbourhood_walk` now follows the walkway network
  from the core (`GetRoute`, `game/bench/walk_route.gd`): spawn -> the
  corners of a 240 m square around the settlement centre and around it, a
  2,263 m loop on suburb seed 7, at 5.5 m/s and eye height 1.65 m, looking
  6 m ahead. The camera position is a function of time only, so every run,
  preset and build sees the same path (no physics walker that gets stuck).
  Residents are rendered (15-16 active people, 1-2.5 near rigs and 5-7 crowd
  instances on average), props (82), vegetation, grass, interiors within the
  detail radius: what a player gets from the menu. 10 s warm-up, 30 s window.
- **Command:** `tools/bench.sh neighbourhood_walk high` (one Godot process
  per run; `--transport=both --repeat=N` as before). The before/after pairs
  below were run by a scratch driver with the same `scenario_run.gd` on both
  builds, interleaved (base, after, base, after, ...), 30 s idle before each
  run, waiting for load < 6.
- **Baseline build:** main `c477e5d` plus only the new instrument
  (`scenario_run.gd`, `walk_route.gd`, `frame_probe.gd`, `SimClient.get_route`,
  and the vegetation tier bookkeeping the profiler reads), so both builds are
  measured identically.

- **Window, focus and cursor (since fix/unattended-runs, 2026-12-02).** Bench
  and capture runs no longer force their window on top or to the foreground
  and never capture the mouse: the window is unfocusable, 800x450 in the
  bottom-right screen corner, and the scene renders at 1600x900 through the
  root's content scale ("viewport" mode; `resolution` in the JSON is the
  render size, `window_size` the window). `tools/bench.sh --window=full`
  shows the 1600x900 window. A run whose window was covered counts undrawn
  frames and is marked contended; it is rerun with `--redo-contended`, never
  forced back on screen. Godot 4.5.2 on macOS still activates itself once
  when its main window first appears (`show_window` calls
  `activateIgnoringOtherApps`); nothing re-activates it afterwards.

### Two measurement problems found and fixed

1. **Undrawn iterations were counted as frames.** macOS does not draw a
   window that is occluded (another Space, a full-screen app in front);
   Godot then skips rendering but keeps iterating its main loop at 5-7 ms.
   The bench took every iteration as a frame. In my first runs 80-95 % of the
   "frames" were such iterations, which reported 108-120 FPS at High; the
   drawn frames were 47-66 ms. `scenario_run.gd` now counts a frame only
   when a `frame_post_draw` happened in that iteration **and** in the one
   before (a frame after an undrawn gap finds an idle GPU), records
   `iterations_undrawn`, and marks a run with more than 2 % undrawn
   iterations `window_occluded` / `contended` (not representative;
   `bench.sh --redo-contended` reruns it). Earlier published bench numbers
   (docs/reports/bench-scenarios.md) were taken without this check; whether
   any of them were inflated this way is **not verified** (their windows
   were forced on top, which keeps them drawable while the owner stays on
   the same Space).
2. **Godot's "process" monitor includes rendering.** With the default
   thread model the main thread renders, and `Performance.TIME_PROCESS`
   (the overlay's "process step", 54-63 ms in verification-2) contains the
   wait for the GPU. It is also a once-per-second value. The run now times
   the main-loop phases from engine signals: physics (first `physics_frame`
   -> `process_frame`), process (`process_frame` -> `frame_pre_draw`), draw
   (`frame_pre_draw` -> `frame_post_draw`, including the GPU wait), rest.
   GPU timestamps are not available on Metal in Godot 4.5
   (`viewport_get_measured_render_time_gpu` returns 0).

### Instruments added

- `FrameProbe` (`game/core_types/frame_probe.gd`): every per-frame callback
  of the game scene (26 scripts, `_process` / `_physics_process`) is timed
  when enabled (one static bool test when not); sub-steps of the people
  system are timed separately. The run JSON has avg/p50/p95/p99/max per
  system, render CPU time, phase times, rendered people counts.
- **In-process A/B profiler** (`scenario_run.gd ab=...`): at fixed
  viewpoints on the walk (40, 140, 260 m) the camera holds still and every
  configuration (a Settings change applied without the `changed` signal, or
  a toggle that hides RenderingServer instances / switches their shadows) is
  applied in turn for 2.5 s of steady drawn frames, three rounds interleaved
  (A B C ... A B C ...), so drifts in GPU clocks or other GPU clients hit
  every configuration alike. Reported per configuration: median frame time
  and the median ratio to the base segment of the same viewpoint and round.
  When the GPU is the bottleneck this ratio is the GPU share of the feature.
- `game/bench/walk_route.gd` (`WalkRoute`): the GetRoute loop, shared with
  the CI guard.

## Profile at High

### Main thread (CPU)

Walk at High before the fixes (base build, IPC, 2 runs; per-system timings
from the instrumented build, quiet run 2026-12-01):

| phase / system | avg | p99 | max |
|---|---|---|---|
| physics phase | 1.8 ms | 2.9 | 3.6 |
| process phase (all scripts) | 4.5 ms | 73-79 | 80-82 |
| render CPU (viewport + frame setup) | 4.9 ms | 8.0 | 9.2 |
| people_system (of which occupancy flush) | 0.5-1.1 ms | 1.0 (0) | 32-46 (32-46) |
| grass_field | 0.05-1.0 ms | 2.6-5.5 | 4.7-7.8 |
| vegetation_system | 0.04-0.5 ms | 1.3-4.9 | 4.3-5.7 |
| sim_client (drain) | 0.2-0.3 ms | 0.8-1.8 | 2.6-7.6 |

Everything the game does per frame on the main thread averages ~5-10 ms;
the average frame is GPU time. The outliers were two systems:

- **people occupancy -> lit windows: 32-46 ms stalls.** When residents change
  rooms, `BuildingSystem.set_occupancy` updates the lit-window custom data
  with `RenderingServer.multimesh_instance_set_custom_data`. Godot's RD
  backend keeps no CPU copy of a MultiMesh buffer until the first
  per-instance write, and then **reads the whole buffer back from the GPU**
  (`MeshStorage::_multimesh_make_local` -> `buffer_get_data`, a full GPU
  sync). At High that sync waits for a 60-70 ms GPU frame. The same path
  served hidden (destroyed) components and opening doors.
- **grass tiles: 2.5-8 ms bursts.** `GrassField` scattered each 16 m tile
  (~1,400 samples at High) on the main thread while walking.

### GPU (in-process A/B, High, three viewpoints x three rounds)

Base at these viewpoints: 98-119 ms per frame (runs ab2-ab6, 2026-12-01
23:58 to 2026-12-02 00:25 UTC). Ratio = frame time with the change / base.

| configuration | ratio | GPU share |
|---|---|---|
| all vegetation hidden | 0.45-0.49 | **~50 %** |
| vegetation LOD1 (60-200 m) hidden | 0.73-0.77 | ~25 % |
| vegetation LOD0 (< 60 m) hidden | 0.88 | ~12 % |
| vegetation impostors hidden | 0.94 | ~6 % |
| core grass species (vegetation section) hidden | 0.91 | ~9 % |
| vegetation stops casting shadows (LOD0 + LOD1) | 0.69-0.75 | ~25-30 % |
| ... LOD1 only / LOD0 only | 0.85-0.86 / 0.92 | ~15 % / ~8 % |
| sun shadows off | 0.53-0.59 | ~45 % (overlaps the vegetation shadows) |
| shadow filter 3 -> 1 / -> 2 | 0.84 / 0.89 | 16 % / 11 % (PCSS: the sun has an angular size) |
| shadow atlas 4096 -> 2048 | 0.85 | 15 % |
| 4 -> 2 shadow splits | 0.92-0.93 | ~7 % |
| render scale 0.85 -> 0.5 | 0.67-0.73 | fill-rate part ~30 % |
| MetalFX temporal -> FSR 1 | 0.90 | 10 % |
| SSR / SSIL / SSAO / volumetric fog off (each) | 0.90-0.92 | ~9 % each |
| all post (SSAO, SSIL, SSR, fog, glow, auto exposure) off | 0.79 | 21 % |
| vegetation hidden and all post off | 0.30 | |
| everything but sky and post hidden (no vegetation, buildings, terrain, grass, people, street furniture) | 0.34-0.35 | |
| bark with an opaque pipeline instead of alpha scissor | 0.99 (bark with alpha vs opaque) | none: not kept |

Buildings, interiors, people, terrain, street furniture, the sky and the
building shadows are each within the noise (ratios 0.98-1.10). The first A/B
run (ab1) changed settings through `Settings.apply()`, whose `changed`
signal rebuilds vegetation and grass during the segments; its settings rows
are not used (vegetation hidden there: 0.48, consistent).

**Reading:** the High frame is ~half vegetation (alpha-tested leaf cards in
the depth prepass, the colour pass and four shadow cascades; ~3,800
MultiMesh instances in the loaded area: 1,326 impostor, 1,093 LOD0, 1,093
LOD1, 311 grass) and ~half the rest of a fully featured frame at 1360x765
(shadows with PCSS filtering, SSR, SSIL, SSAO, volumetric fog, MetalFX).
No single setting is the problem: the cheapest frame that keeps the scene
(vegetation hidden, all post off) is still ~30 % of base, i.e. 20-30 ms on
this GPU.

## Changes and their measured effect

| change | where | effect (measured) |
|---|---|---|
| Building single-instance changes write the CPU copy of the group buffer; changed groups are uploaded whole (`multimesh_set_buffer`) once per frame, before drawing (`frame_pre_draw`, plus at the start of the next process step for frames that are not drawn) | `game/world/building_system.gd` | people occupancy step max 32-46 ms -> 1.2 ms; walk at High: process phase p99 73-79 ms -> 9-12 ms, max 80-82 -> 14 ms (IPC); native p99 62 -> 13 ms. Group uploads in the walk: at most 2 per frame. Test `test_world_lights:test_instance_changes_are_uploaded_in_batches` |
| Grass tiles scattered on `WorkerThreadPool` from the tile's `TerrainChunkData` (a 16 m tile lies in one 64 m chunk; chunk data is replaced, never mutated), at most 2 jobs, nearest first; main thread only creates the RIDs; `clear()` (origin rebase, settings) waits for and drops running jobs; output bit-identical (same RNG sequence) | `game/vegetation/grass_field.gd` | grass_field p99 2.6-5.5 ms -> 0.5-0.6 ms, max 4.7-7.8 -> 0.6 ms (High). Tests `test_grass` (3) |
| Bench: GetRoute walk, drawn-frame accounting, phase timing, FrameProbe, A/B profiler, summary | `game/bench/*`, `game/core_types/frame_probe.gd`, `SimClient.get_route` | instrument |
| CI guard: `test_sim_frametime:test_{ipc,native}_frametime_walk_people` | `game/tests/test_sim_frametime.gd` | see below |

No preset changed. No visual setting changed.

### Before / after (walk, windowed 1600x900, vsync off, interleaved pairs)

| preset | transport | build | runs | FPS | avg ms | p50 | p95 | p99 | max | process phase avg / p99 / max | draw phase avg | render CPU |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| High | IPC | before | 2 | 13.2 / 13.7 | 75.6 / 72.9 | 77.9 / 74.0 | 91.5 / 94.0 | 99.4 / 103.7 | 103 / 111 | 4.6 / 78.7 / 81.9 ; 4.5 / 73.3 / 80.3 | 69.1 / 66.5 | 4.9 |
| High | IPC | after | 2 | 15.8 / 13.6 | 63.3 / 73.5 | 64.6 / 71.2 | 88.3 / 90.1 | 93.0 / 94.0 | 96 / 99 | 2.5 / 9.2 / 14.2 ; 3.7 / 12.3 / 14.5 | 59.1 / 66.7 | 4.8-5.5 |
| High | native | before | 1 | 14.8 | 67.7 | 63.7 | 108.4 | 117.1 | 126 | 3.8 / 61.8 / 71.2 | 62.2 | 4.8 |
| High | native | after | 1 | 13.5 | 74.1 | 74.2 | 83.7 | 88.9 | 93 | 3.0 / 12.7 / 18.3 | 69.1 | 5.6 |
| Medium | IPC | before | 2 | 8.3 / 19.4 | 119.8 / 51.6 | 113.4 / 51.6 | 168.2 / 73.7 | 194.6 / 77.4 | 211 / 89 | 8.4 / 110 / 189 ; 2.7 / 11.3 / 75.3 | 108.2 / 47.5 | 3.1-4.7 |
| Medium | IPC | after | 2 | 18.2 / 22.9 | 55.1 / 43.6 | 52.9 / 41.3 | 74.5 / 66.0 | 88.3 / 71.7 | 93 / 73 | 2.2 / 8.2 / 11.0 ; 2.0 / 7.5 / 14.1 | 51.3 / 40.3 | 3.0 |
| Low | IPC | before | 2 | 102.9 / 54.2 | 9.7 / 18.4 | 9.5 / 17.3 | 13.3 / 32.3 | 15.0 / 36.0 | 30 / 43 | 1.0 / 3.7 / 9.9 ; 1.4 / 5.4 / 23.7 | 8.4 / 16.5 | 1.1-1.5 |
| Low | IPC | after | 2 | 98.5 / 79.8 | 10.2 / 12.5 | 9.5 / 11.0 | 15.8 / 23.3 | 20.4 / 29.2 | 31 / 32 | 1.0 / 3.4 / 7.5 ; 1.1 / 4.0 / 6.7 | 8.7 / 11.0 | 1.1-1.3 |
| Low | native | before | 1 | 72.8 | 13.7 | 10.4 | 32.3 | 42.3 | 45 | 1.1 / 4.6 / 14.9 | 12.2 | 1.3 |
| Low | native | after | 1 | 52.9 | 18.9 | 17.8 | 29.7 | 33.8 | 39 | 1.3 / 4.5 / 9.4 | 16.9 | 1.7 |

Load average 2.2-4.3 in every run; 0-1 undrawn iterations per run (all
windows drawn). Physics phase: High 1.6-3.0 ms, Medium 1.2-3.0, Low 0.3-0.6.
Entity counts (walk average): 15-16 active residents (near rigs 0.9 Low /
1.5 Medium / 2.4 High, crowd 5-7), 82 props, 249 terrain chunks, 57
buildings (9,015 instances, 8,088 collision shapes), ~34,000 vegetation
instances at High; draw calls ~910 Low / ~2,730 Medium / ~4,480 High,
primitives 0.84 M / 2.2 M / 3.7 M.

How to read it: the main-thread columns (process phase p99/max) are the
effect of the fixes and are consistent across runs. The frame averages are
GPU time and moved with the GPU's state between runs (Low before: 103 and 54
FPS in two runs 8 minutes apart; Medium before: 8 and 19 FPS), so the
average differences between before and after are noise, not effects. The
Medium "before" run 1 (8 FPS) also had process stalls up to 189 ms (the
occupancy readback, which waits for the slow GPU frame).

### Regression guard (CI)

`test_sim_frametime:test_ipc_frametime_walk_people` and `..._native_...`
(headless, real core, both transports, 25 s): the GetRoute walk at the High
preset (load radius 384 m to bound CI time). Asserted:

- residents rendered (near + crowd > 0) and props loaded;
- the world's main-thread work per frame (sum of all FrameProbe callbacks)
  p99 < 40 ms; people_system p99 < 12 ms and max < 60 ms; grass_field p99 <
  6 ms; vegetation_system and building_system p99 < 25 ms;
- building group uploads <= 64 in any frame;
- no frame over 250 ms while the process was scheduled (StallDetector).

Locally (load 3.5-3.8): own work avg 0.9-1.1 ms, p99 2.2-2.8 ms, max 6.7 /
14.2 ms; people p99 0.85-0.95 ms; grass p99 0.06-0.09 ms; 2 uploads per frame
at most; 14 people visible at most, 82 props. Margins are ~10x for slow
shared CI runners. Headless rendering is a dummy, so this guards CPU work
and operation counts, not FPS or the GPU readback itself (the unit test
covers that path structurally: no per-instance RenderingServer setter is
left in `BuildingSystem`).

## What 60 FPS at High would take

- **On this machine, at this resolution: not reachable without changing what
  High looks like.** The GPU frame is 59-69 ms in the walk; 16.7 ms needs it
  ~4x cheaper. The cheapest High-like frame measured (vegetation hidden,
  all post-processing off) is ~30 % of base, 20-30 ms: still above budget.
- **Which preset does:** Low (80-103 FPS average in 3 of 4 IPC runs, p95
  13-23 ms; one run at 54 FPS; native 53-73 FPS). Low meets "60 FPS average"
  on this machine in most runs; p95 < 16.7 ms only in the best runs. Medium
  (18-23 FPS) does not.
- **Reference configuration for High at 60 FPS (estimate, UNVERIFIED):** the
  CPU side already fits on an M2 (main-thread work ~9-11 ms per frame at
  High: physics 1.6-3, process 2-4, render CPU 5). The GPU needs about 4-4.5x
  an M2 10-core GPU at 1360x765 internal (1600x900 output), i.e. a desktop
  GPU in the RTX 3070 / RX 6800 class or an M-series Max chip, with
  sustained clocks (a fanless MacBook Air is not a sustained-load reference).
  Not measured: no such machine is available.
- **What would make High cheaper without a visible change (not done,
  estimates from the A/B shares):** fewer, larger vegetation MultiMeshes
  (today one per chunk x species x 32 m cell x LOD: ~3,800 instances; their
  draws repeat in the prepass and four cascades), a cheaper shadow caster
  for LOD1 trees (shadows of LOD1 trees are ~15 % of the frame; e.g. a depth-
  only card or the impostor as a shadows-only caster), and a vegetation
  shadow distance shorter than the sun's 300 m. Size: medium (vegetation
  system + species meshes), each with a visual check.
- **What would make High cheaper with a visible change (a decision for the
  owner, not made here):** shadow filter 3 -> 2 (-11 %), shadow atlas 4096
  -> 2048 (-15 %), render scale 0.85 -> 0.7, vegetation LOD1 range 200 ->
  140 m, LOD1 trees without shadows (-15 %). Together roughly -40 to -50 %:
  25-35 FPS, still not 60. Verification-2 also suggested defaulting new
  players to a lighter preset; the default stays High in this branch.

## Not verified

- Desktop GPUs, Windows, Linux: not run.
- Ultra and Experimental at the walk: not run this session.
- Absolute numbers on an idle GPU: the owner's desktop shared the GPU the
  whole session (not measurable with the available tools: no Xcode /
  Instruments, Metal timestamps unavailable in Godot 4.5); run-to-run spread
  up to 2x.
- Whether earlier published bench numbers were inflated by undrawn
  iterations.
- Thermal throttling of the fanless M2: suspected from base A/B frames of
  66 ms early and 98-119 ms later at the same viewpoints, but the later runs
  also no longer used the settings-rebuild path, so the cause is not
  separated.
- The known flake `test_sim_e2e:test_native_destruction_debris_persists_through_reload`
  failed once in this PR's first CI run with the other known signature
  ("same component states after reload ... diff 112:0->1": one component
  intact before the reload and damaged after it; the IPC variant passed), and
  passed locally (`tools/test.sh`, 200/0/0). The changes here touch only
  render buffers (building instance uploads) and grass; component states
  and events are not involved. Cause not investigated; debris was not
  profiled (the walk spawns none).
