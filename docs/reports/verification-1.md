# Verification 1: fresh-eyes audit of main

Audited commit: **`69fceba`** (origin/main, 2026-12-01 07:26). Other engineers kept
working on their own branches during the audit; nothing after 69fceba is covered.
Machine: Apple M2, 24 GB, macOS, Godot 4.5.2, Go 1.26.2. The machine was shared with
other jobs; the load average is given with every timing. It went from about 2 at the
start to 40-60 while the windowed sessions ran (other engineers' Go tests and a
`sim_preview` run).

The auditor changed nothing in `core/` or `game/`. The driver scripts and the
determinism tool used below lived outside the repository, in a scratch directory,
and are described here so the runs can be repeated.

## 1. Verdict

The vertical slice is **real, not staged**. A Go core generates a deterministic
suburb with forest, roads, houses with interiors, props and vegetation. The game
streams it over both transports. Destruction runs through a real structural graph.
Save, quit, relaunch and load restore damage, debris, props and terrain exactly.
That held through the real main menu, not only in the tests.

The automated suite is green, and nearly every test named in ACCEPTANCE.md exists
and asserts what its row claims. The remaining defects fall into three groups:

- **Overstated evidence.** Some numbers in ACCEPTANCE.md are not asserted by any
  test, a few are stale, and "every core test on both transports" is not true.
- **UI that looks like features but does nothing.** World-creation fields, the
  per-quantity weather sliders and the map are in this group.
- **One real UI bug:** Save from the pause menu does not complete while the game
  is paused.

Against the owner's full specification, large parts are not started:

- rendered humans and population in the game;
- packaging;
- planet scale and tectonics;
- cities;
- seasons in the visuals;
- the photorealism bar.

## 2. What was executed

| Run | Result | Time / load |
|---|---|---|
| `tools/build_core.sh` (IPC binary + native GDExtension) | built (8.7 MB + 5.5 MB) | 3 s, load 2.0 |
| `ULTRAREAL_NO_SKIP=1 tools/test.sh`: gofmt, vet, `go test -race ./...` | every package `ok` (wiring 106 s, pop 68 s, cabi 46 s, cmd 47 s) | |
| ... then `tools/test_godot.sh` | **84 passed, 0 failed, 0 skipped** in 204 s; `EXIT=0`, 348 s in total | load 1.9 -> 4.6 |
| `test_sim_frametime` within that run (headless, Low, IPC) | avg 6.99 ms, p50 6.89, p95 8.96, p99 10.8, **max 73.5 ms**; 287 chunks / 10.7 MB | load 4.8-5.6 |
| `tools/run_milestone.sh --transport=native` (windowed, two processes) | **PASS**: 30 walls removed, 39 detached, 29 debris poses exact, terrain 11.242 = 11.242, prop off 0.0000 m | 53 s, load 4.2 -> 7.2 |
| `tools/run_milestone.sh --transport=ipc` | **PASS**: same states and poses, terrain 11.241 = 11.241 | 32 s, load 7.2 -> 6.5 |
| Verifier's driven play session through the real UI (section 3) | persistence round trip PASS; several defects | 6 min, load 6 -> 42 |
| Determinism: built `ultrareal-sim` in separate processes (section 4) | PASS | load 50-55 |
| The 75 Go tests named in ACCEPTANCE, one at a time, `-count=1 -v` | all PASS, none skipped (without `-race` / `-short`) | |
| `ULTRAREAL_SOAK=3m go test ./wiring -run Soak` | see section 2.1 | load 50-60 |

### 2.1 Soak

`TestSoakFlyAround` passed in 180.7 s at load 63 -> 68. The run reported 11,250
steps, 7,162 events and 11 saves, the same scripted workload as stated in
ACCEPTANCE. Goroutines stayed at 6 throughout. Heap after GC moved between 14.9
and 18.8 MiB, with no growth trend, and ended at 15.6 MiB. The bulk outbox peaked
at 6. The claim holds for the core only. No Godot-side soak exists.

## 3. Playing the game (windowed, driven)

**How it was driven.** A `SceneTree` script started at `res://ui/main.tscn` and
drove the game like a player:

- It pressed the menu's own buttons (emitting their `pressed` signal) and filled
  in the world-creation form: preset suburb, seed `4242`, persistence Persistent.
- It walked with `Input.action_press`.
- It used the tools with synthetic mouse and keyboard events: hotbar 3 + RMB to
  destroy, hotbar 2 + LMB to push, F for doors, F2 for the panel, F3 for
  diagnostics, Esc for the pause menu.
- It saved and used **Quit to desktop**, then relaunched as a new process and
  went through **Load world** -> the list -> Load.

The window was kept on top (`BenchUtil.keep_window_drawable`), and I looked at
every screenshot.

### What works (seen)

- **Create world.** The real form produces the Config JSON. The world was ready
  4.6 s after pressing Create, on the native transport.
- **Spawn and walking.** Spawn is on a sidewalk, and walking stays on streamed
  ground: 6.4 m + 6.4 m, `on_floor=true`.
  ![spawn](../screenshots/verify/02-spawn-street.jpg)
- **Doors and interiors.** Aiming at a front door and pressing F opens it. The
  player walks through into the hall of the house.
  ![interior](../screenshots/verify/03-house-interior-hall.jpg)
- **Destruction with the real tool.** RMB strikes on one house's ground-floor
  walls led to 28 removed, 18 detached and 21 damaged components, plus 18 debris
  bodies that settled.
- **Push tool.** A pushed prop moved 3.35 m.
- **Weather and time.**
  - Rain, night and clear all work.
  - Snow works once the 90 s sim-time blend has passed. At 60x time scale in
    January the ground, roads and shrubs are covered.
- **Forest.** The forest renders: 621 plants in the densest chunk.
  ![forest](../screenshots/verify/10-forest.jpg)
- **Save, quit and load through the menus.** After relaunch and load:
  - building states were byte-identical (removed 28, detached 18);
  - 18 debris poses had 0.0000 m error;
  - the pushed prop had 0.0000 m error.

### Defects found (ranked)

1. **Pause-menu Save hangs while paused.**
   - Pressing Save shows "Saving..." and nothing arrives while the menu is open:
     no SaveResult within 10 s. It arrives right after Resume.
   - Cause: `GameUI.set_paused` pauses the tree, which stops `SimClient._process`.
   - Quit commits anyway, so no data was lost in the test. A player who saves and
     waits sees a stuck status.
   - From reading the code, the pause menu's snapshot list and Restore are
     affected the same way.
   ![stuck](../screenshots/verify/07-pause-save-stuck-saving.jpg)
2. **Roofs stay up when every ground-floor wall is gone.**
   - The milestone scenario removed all 30 ground-floor wall pieces of a
     single-storey house. 39 components detached, but the roof still stands on a
     few window frames and posts (milestone screenshot, after reload).
   - The same happened with the destroy tool: the roof spans an open room on a
     handful of remaining pieces.
   - This may be what the support model allows (corner pieces carry the roof). It
     does not look believable, and no test checks the plausibility of what
     remains standing.
   ![roof](../screenshots/verify/01-milestone-roof-stands-after-reload.jpg)
   ![roof2](../screenshots/verify/04-destroy-tool-roof-on-few-pieces.jpg)
3. **The time & weather panel shows 11 sliders that do nothing in the game.**
   - Affected: cloud cover, rain, snow, fog, humidity, lightning, wind speed, wind
     direction, temperature, wetness and snow depth. They are never sent and snap
     back to the core's values.
   - "Cloudy" and "Overcast" send the same preset.
   - There is no way back to automatic weather after choosing a preset.
   ![panel](../screenshots/verify/05-env-panel-dead-sliders.jpg)
4. **No seasonal vegetation.** In January under snow, broadleaf trees are in full
   green leaf.
   ![snow](../screenshots/verify/06-snow-winter-green-broadleaf.jpg)
5. **The map (M) is empty.** It shows only the player arrow, with no terrain,
   roads or buildings, and the coordinates are local to the floating origin.
   ![map](../screenshots/verify/08-map-empty.jpg)
6. **Visual quality is stylised, far from photorealistic.** The reports admit
   this, but it is the largest gap against the specification:
   - flat leaf cards;
   - box furniture and doors (the door leaf is a corrugated-metal box);
   - interiors are bare halls with moss texture on interior walls and grass-like
     specks on the floor;
   - precipitation falls through roofs (a snowflake indoors).
7. **No people.** The core simulates residents, but nothing renders them. The
   streets are empty.
8. **Frame rate under load.** At the default preset, with the machine at load
   40-60 from other jobs, the diagnostics overlay showed **6 FPS, p99 658 ms, max
   803 ms**. This is contended and not a benchmark. It does mean the only
   frame-time evidence is the Low-preset run on a quiet machine, and that run's
   numbers are not asserted.
   ![diag](../screenshots/verify/09-diagnostics-under-load.jpg)

## 4. Determinism (independent)

A small Go client, outside the repository, used the repo's `proto` and `world`
packages. It ran the **built `game/bin/darwin-arm64/ultrareal-sim`** in separate
processes:

- Config: `world.DefaultConfig("suburb", seed)`, persistence disabled.
- Viewer: a 260 m load radius and a 120 m detail radius, moved along a path.
- Output: a SHA-256 of every ChunkData payload, keyed by (cx, cz, lod, detail).

| Comparison | Common chunks | Identical |
|---|---|---|
| seed 4242: 1 worker vs 3 workers, same straight path | 202 (57 with BUILDINGS, all with VEGETATION, PROPS) | **202** |
| seed 4242: 1 worker straight vs 7 workers on a different, winding path | 190 (53 with buildings) | **190** |
| seed 4242 vs seed 4243 | 202 | 0 |

All four processes ran at the same time at load 50-55. The stated determinism
holds within one build. Cross-architecture bit-exactness is not guaranteed (FMA
fusion; this is documented in core-engine.md) and was not tested.

## 5. Claim audit (ACCEPTANCE.md)

All rows were corrected in place; each correction carries a **[V1]** note. In
summary:

- **Downgraded.**
  - "Save migration" goes from PASS to **FAIL (no shipped migration)**. The
    framework works, but the only v2 format lives in the test, and production
    `builtinMigrations()` is empty. Generation-version migration is not
    implemented.
- **Claims that were wrong or stronger than the tests:**
  - "End-to-end tests run every core test on IPC and native": 9 tests are IPC only.
  - Population resume "within 1 mm": the assertion is 0.6 m.
  - Door-to-door legs "4,608": not asserted; 4,646 in my run.
  - Crash rounds "6 before / 6 after": logged, not asserted, timing dependent (7/5).
  - Chunk edges "splat, aux bit-equal": one edge only.
  - Debris "falls and sleeps": a forced freeze also passes.
- **Measured but not asserted.** These stay PASS but are marked as measurements:
  - Stable frame times and the Residential benchmark: the test fails only on a
    frame over 250 ms.
  - Background streaming: only a chunk count greater than 50 is asserted.
- **Never runs in CI.**
  - `terrain.TestFullErosionDeterministic` skips under `-race`, and CI runs only
    `go test -race`.
  - `pop.TestWeekPlausibility` drops to 1 seed and 2 days under `-race`.
- **Test-harness gap.** On a fresh clone, `tools/test.sh` (the documented "run
  all checks") neither builds the core nor sets `ULTRAREAL_NO_SKIP`. The 26
  core-dependent Godot tests then SKIP, and the script still exits 0. CI is not
  affected: it builds the core first and sets the variable.
- **New FAIL rows** were added for:
  - dead world-creation fields;
  - dead weather sliders;
  - the empty map;
  - seasons;
  - humans in the game;
  - packaging;
  - planet scale;
  - tectonics and biomes.

### Placeholder and dead-control findings

There are no TODO, stub or "not implemented" markers behind claimed features in
`core/`. The panics are invariant guards. The problems are knobs that do nothing:

- **`physics_complexity`, `destruction_fidelity`, `planet_radius_m`:** validated,
  never read.
- **`env_complexity`:** has 2 effective states.
- **`arch_style`:** 10 names map to 4 material mixes.
- **`tech_era`:** 3 of 6 values have an effect.
- **`gravity`:** reaches the structural model and the player, but not Jolt props
  or debris (they use the project default).
- **World-creation help text:** says the world "opens in the presentation test
  scene" without the core. False: the game scene opens and shows an error.
- **Stale comments:** `env_panel.gd:7`, `world_interaction.gd:8`,
  `game_session.gd:4`.
- **Material properties:** Young's modulus, tensile strength and the strain
  limits are carried, but the structural solver does not use them. It uses
  compressive, flexural and shear strength and fracture toughness.

## 6. Gap list against the owner's requirements (ranked)

**Done and verified (executed by me):**

- deterministic seeded generation with derived sub-seeds and stable ids;
- versioned generation (GenVersion 2; mismatch rejected);
- configurable size knob from 128 m to unbounded flat;
- eroded terrain with rivers and lakes, at regional scale;
- one suburb neighbourhood with roads, sidewalks, houses with interiors, props and
  a surrounding forest;
- buildings as component assemblies with materials and a structural support graph;
- destruction -> Jolt debris -> persisted poses;
- the four persistence modes with sparse chunk deltas, atomic incremental saves,
  crash recovery, corruption detection, zstd, snapshots, clone and reset;
- chunk streaming with LOD and a floating origin;
- time of day, weather, snow and wetness;
- both transports (native GDExtension and child process over TCP) with automatic
  launch and termination;
- Go unit tests and Godot end-to-end tests in CI;
- the full save -> quit -> relaunch -> load loop, through the real UI.

**Partial:**

- **Performance presets.** Only Low is measured, and not as an assertion.
- **Frame-time stability.** Unproven above Low or under load.
- **Population.** Simulated in the core but not rendered.
- **Biomes.** Climate, altitude and moisture drive splat and species; there is no
  biome map.
- **Seasons.** Sun and temperature only.
- **Diagnostics overlay.** Real.
- **Benchmark scenes.** One of seven measured.
- **Sandbox UI.** Several dead controls (section 5); the map is empty.
- **Weather.** One global time series, with no spatial fronts.
- **Interiors.** Bare.
- **Persisted damage visuals.** The damaged state (state 1) renders intact.
- **Doors.** Not persisted.
- **Docs.** Mostly current, but ACCEPTANCE overstated several claims (now corrected).

**Missing:**

1. Rendered, animated humans and population in the game.
2. Packaging the core with an exported game: no export presets and no release job.
3. Cities and civilisation beyond one neighbourhood: no arterials, commercial
   zones or apartments; the settlement is capped at a 6 km world and a 900 m site.
4. Planet scale: no cube-sphere, and the "planet" preset is flat.
5. Tectonics.
6. Production save-format and generation-version migration.
7. Seasonal vegetation.
8. Vehicles and audio.
9. Benchmarks for the Forest, Dense urban, NPC, Extensive terrain and Planetary
   scenes.

**Infeasible or not verifiable here:**

- **Photorealistic rendering and humans.** No asset pipeline (no Blender) and
  ~11 GB of free disk. The laptop GPU already runs the High preset at 34-48 FPS
  in the reports' own measurements.
- **"Reference desktop" 60 FPS.** No desktop GPU.
- **Windows and Linux runtime.** No hosts. Linux is covered only headless in CI,
  and Windows has never run.
- **Cross-architecture bit-exact generation.** Not guaranteed by design (FMA).

## 7. Not verified by me

- Anything on Windows, Linux desktop or amd64 hardware. CI's Linux headless runs
  were not inspected beyond the green status on main.
- Gamepad input on hardware.
- Godot-side memory over long sessions (more than 6 min of play).
- Frame times on a quiet machine at Medium and above.
- The rc=139 native-exit regression loop (CI-only).
- Snapshot restore and Reset world through the pause menu UI. The pause bug above
  suggests the snapshot list does not fill while paused. That part comes from
  reading the code, not from a run.
- The editor workflow, meaning rebuilding the dylib while the editor runs.
