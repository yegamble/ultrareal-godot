# Game client stability: crashes, flaky tests, isolation

Branch `fix/game-stability` (PR #31). Date 2026-12-01. Apple M2 (8 cores,
24 GB), macOS 26, Godot 4.5.2 official editor binary, Go 1.26. The machine
was shared with an auditor and a core engineer for the whole pass (1-minute
load 4-90, Go test suites at 250-400 % CPU for long stretches). Every run
count and timing below comes with that caveat.

Status words: **FIXED** means the root cause was found and removed, and a
regression test fails without the fix. **PARTLY FIXED** and **NOT FIXED**
mean what they say. **UNVERIFIED** means not executed, with the reason.

| # | problem | status |
|---|---|---|
| 1 | native-transport crash ("Caller thread can't call ... (/root)" then SIGSEGV) | PARTLY FIXED: the message is explained (it is printed by Godot's crash handler, not the cause), real worker-thread data races removed, guard + stress test added. The original crash did not reproduce in 49 runs before the fix, so the faulting access itself is not proven |
| 2 | debris freeze timer on wall-clock | FIXED |
| 3 | `test_sim_frametime` stall flake; destruction spikes; apply over budget | FIXED (test, destruction spike); apply over budget: see section 3 |
| 4 | `test_native_destruction_debris_persists_through_reload` "0->1" flake | FIXED, client side; the core is not at fault |
| 5 | tests and benchmarks write into the player's saves | FIXED |
| 6 | exported build aborts when the native library is missing | FIXED (runtime loading; CI-verified on 5 platforms) |
| 7 | lightning flash not tied to thunder | FIXED |
| 8 | lit-window light on lawns; moonless-night readability | IMPROVED (A/B captures); look not judged on a calibrated display |
| 9 | core wave 3 adoption: Obstacles, load-screen migration text, `tech_era` marks | DONE (section 9); GetRoute in the bench walker NOT DONE |

## 1. Native-transport crash

### What the log line means

The crash logs show `ERROR: Caller thread can't call this function in this
node (/root)` with a GDScript backtrace in chunk decoding on a worker,
followed by `Program crashed with signal 11`. Godot 4.5's macOS crash
handler (`platform/macos/crash_handler_macos.mm`, `handle_crash`) first sends
`NOTIFICATION_CRASH` to the main loop, which calls
`root->propagate_notification()`. That call has a thread guard. When the
crashing thread is a WorkerThreadPool thread, the guard prints exactly this
error, with the crashing thread's GDScript stack, and only then the handler
prints "Program crashed". So the message is a **symptom of a SIGSEGV on a
worker thread**, not of the decode touching `/root`. The SIGSEGV goes
through the Go runtime's handler because the c-archive installs its signal
handlers first and forwards non-Go faults (`runtime.sigfwdgo`). That is also
why the native transport shows it: with IPC the same fault would be reported
without Go in the stack.

The decode code itself (`sim_chunk_data.gd`, `sim_proto.gd`) touches no
node, no scene tree and no shared object. The reported lines (94 and 102 at
`69fceba`) are `match` pattern lines, which run no engine calls.

### Reproduction attempts (before the fix)

| runs | conditions | crashes |
|---|---|---|
| 12 | headless, `forest` High, native, 5 + 20 s | 0 |
| 10 | headless, `forest` Ultra, native | 0 |
| 8 | windowed (Metal), `forest` High, native, under lldb (debuggable copy of the editor binary) | 0 |
| 10 | windowed, `forest` Low, native, lldb | 0 |
| 9 | windowed, `forest` High, native, lldb (1 more run was invalid: it started while scripts were being edited) | 0 |

That is 49 runs and 0 crashes. The benchmark's rate (2 in about 10) would
predict about 10. I could not reproduce it, so the exact faulting access is
not proven. Godot was also sampled during the windowed runs (31 `sample`
captures, symbolized). No pool thread ran a task nested inside another one.

### Audit of every off-main-thread path

| job | before | after |
|---|---|---|
| chunk decode (`SimClient._decode_task`) | static function, but the Callable was bound to the SimClient node | `SimClient._decode_task` (script-bound), via `ThreadGuard.task` |
| building instance/collision build (`BuildingSystem._build_job`) | read the **live** `SimBuilding` objects (`comp_f`, `comp_bytes`, via `kind()`, `size()`, `health()`...) while the main thread writes `comp_f[k]` (hit damage) and `states[i]` (StructuralUpdate, destruction) | reads `SimBuilding.snapshot()` copies |
| shelter map (`ShelterMap._job`) | non-static method on a Node; wrote `_job_out` (a Node member) from the worker; read the live buildings' `states` | static, result in a holder array, reads snapshots |
| player body mesh (`PlayerBody._build`) | non-static method on a Node, assigned `_built` (a Node member) on the worker | static, result in a holder array |
| map tiles / overview (`SimMapFeed`) | snapshots already; the overview job was a lambda bound to the node | static functions |
| people meshes, terrain meshes, sound bank, sandbox jobs | plain data | unchanged, routed through `ThreadGuard.task` |

The live-object reads were real data races. A main-thread write to a
`PackedFloat32Array` member that a worker is reading at that moment can
reallocate the buffer (copy-on-write) and free the old one under the reader,
which is a use-after-free. These races fit an intermittent SIGSEGV on a pool
thread under load, but I could not prove that the reported crash was one of
them (see the reproduction table).

### Guard and regression tests

- `game/core_types/thread_guard.gd`: `ThreadGuard.task()` is the only way to
  start a worker job. It reports a job whose Callable targets a Node.
  `ThreadGuard.main()` asserts the main thread at the entry points next to
  the workers: `SimClient._dispatch`, `SimWorld._on_chunk` / `_apply`,
  `BuildingSystem.set_chunk` / `apply_structural` / `_commit`,
  `TerrainRenderer._commit`, `DebrisSystem.spawn_component`,
  `ShelterMap._upload`, `SimMapFeed._commit` and
  `PeopleSystem._collect_meshes`. It records violations and returns early
  instead of corrupting state.
- `test_stability:test_thread_guard_detects_off_main_calls`: a worker call is
  refused and recorded, and a Node-bound job is flagged.
- `test_stability:test_all_worker_jobs_go_through_thread_guard`: a source
  check. Any `WorkerThreadPool.add_task`, `add_group_task` or `Thread.new` in
  game code outside ThreadGuard fails it (it failed on the old code: 9
  files).
- `test_stability:test_native_stream_stress_thread_safety`: native transport,
  every ChunkData decoded on a worker (`worker_decode_bytes = 0`), a 70 m/s
  flight over the suburb, and ground-floor walls destroyed every 1.5 s (so
  structural updates, debris, shelter rebuilds and people run too). It
  installs an `OS.add_logger` Logger and fails on any thread-guard violation
  or engine thread error. Default 20 s; `ULTRAREAL_STRESS_S` sets the length.
- `tools/stress.sh [runs] [seconds]` repeats it as a soak and counts passes,
  failures and crashes.

Stress runs after the fix: `tools/stress.sh 10 30` (10 Godot processes,
30 s each, native, on a shared machine; load 9-42): **0 crashes, 0
thread-guard violations or engine thread errors, the stress test passed in
10 of 10 runs** (598-620 chunks, about 2,470 worker jobs and 96 destroyed
components per run). The script counted 2 runs as failed. In both, the
test itself passed, and the runner's user-data leak check then flagged
`test_saves/autosave_ipc_16747_...` and `test_saves/door_native_16747_...`.
Those names come from tests that are not part of the stress run. Process
16747 was another agent's test suite running from an older checkout
(before save isolation) at the same time. They are not leaks from this
branch. The leak check compares the whole user data dir, so another Godot
process writing there at the same time makes it fail. It was left strict.
With the 2-in-10 crash rate the benchmark saw before the fix, about 2 crashes would be expected in 10 runs,
but the original crash also did not reproduce in 49 runs before the fix,
so this does not prove the crash is gone (section 1).

## 2. Debris freeze timer (FIXED)

`DebrisSystem` froze any debris body that had been awake for 25 s of
**wall-clock** time, wherever it was. On a slow machine, a body that Jolt had
simulated for only a fraction of that time was frozen in mid-air and
reported to the core as settled there. Now (`game/world/debris_system.gd`,
`sim_body.gd`):

- All timers use **physics time**: each body accumulates `delta` in
  `_physics_process` (`age_s`, `awake_s`, `rest_s`, `asleep_s`). This covers
  the debris timeout and the fragment rest and age limits.
- The forced settle depends on **physics state**. It applies only to a body
  that has been *resting* (in contact, below 0.5 m/s and 1 rad/s) for
  `max_awake_ms` of simulated time without Jolt putting it to sleep
  (jitter). A body that is falling, sliding or tumbling is never frozen by
  the timer.

Tests (`test_debris`):

- `test_debris_timer_uses_physics_time_not_wall_clock`: the main thread
  stalls 100 ms per frame with 1 physics step per frame. On the old code the
  body was frozen at y = 58.4 m (forced 1); now it falls and sleeps on the
  floor.
- `test_debris_jitter_is_settled_after_physics_timeout`: a body that never
  sleeps is settled after 0.5 s of resting physics time.
- `test_debris_falling_body_not_frozen_by_timer`.

All three fail on the old code.

## 3. Frame-time test, destruction spikes, apply budget

### Destruction spike (FIXED)

Profile: `destruction_stress`, Ultra, native, headless, instrumented. One
StructuralUpdate detaching 180-270 components took **96-112 ms** in its
handler. There were three causes:

- Every new body re-counted all awake bodies (`active_count()` is O(bodies)).
- At the cap, every new body re-scanned all debris for the oldest awake one
  and froze it wherever it was: **684 forced settles**, mostly mid-air,
  reported to the core.
- A burst created every fragment and immediately recycled most of them.
  2485 bodies were created in 20 s.

Fixes:

- The awake count is incremental (recounted once per physics frame).
- At the cap, only a body that is already resting is settled. The candidates
  are collected once per frame, oldest first.
- Otherwise the detached component stays drawn and solid, waiting in
  `BuildingSystem`'s queue. It becomes a body later, oldest first, within a
  per-frame spawn budget (`spawn_budget_ms` = the preset's `mesh_budget_ms`)
  and when the cap has room. `DebrisSystem` itself also lets a body wait
  frozen at its pose rather than freezing another one in mid-air.
- Fragments are capped per frame (`max_active`) and are skipped once the
  frame's spawn budget is used. They are cosmetic.

Same scenario, single runs at load 4-14:

| metric | before | after |
|---|---|---|
| StructuralUpdate dispatch, max | 111.7 ms | 11.7 ms |
| SimClient drain, max | 112.8 ms | 12.9 ms |
| frame time, max | 129 ms | 30 ms |
| bodies created | 2485 | 1431 |
| mid-air settles | many (the forced ones) | 0 (asserted) |

Tests:

- `test_debris:test_debris_burst_over_cap_waits_then_falls`: 24 bodies at
  cap 4. On the old code 20 of 24 stayed in mid-air; now all reach the floor.
- `test_debris:test_fragment_burst_bounded_per_frame`.
- `test_sim_buildings` cap policy. Its expectation changed from "oldest awake
  bodies settled in place" (the mid-air bug) to "bodies over the cap wait,
  none settled in mid-air, all come to rest".

Windowed Ultra numbers were not re-measured. The benchmark's 273 ms was
windowed; UNVERIFIED there.

### `test_sim_frametime` (FIXED)

The old check failed whenever any wall-clock frame exceeded 250 ms. On a
shared machine that also happens when the OS simply does not run the
process. The new checks:

- The game's own streaming work per frame (drain + apply + terrain commit +
  building commit + people, each timed inside the game) must stay under
  250 ms.
- Drain and apply p99 must be under 4x their budgets. This is new and
  stricter than before.
- **Every** wall-clock frame over 250 ms still fails, unless `StallDetector`
  shows the whole process was not scheduled. It uses a heartbeat thread that
  wakes every 2 ms: the frame is excused only if the heartbeat was late by at
  least half the stall *and* the game's own sections were less than half of
  the frame. A stall while the heartbeat keeps ticking is the main thread
  being busy, and it fails whatever code caused it.

`test_stall_detector` proves both sides on real stalls: a 300 ms main-thread
block counts as a game stall, and a SIGSTOP/SIGCONT of the process for
400 ms is excused. The frame-time test passes on both transports (2 of 2
locally, at load 4-8).

### Chunk apply over budget at Ultra

The remaining over-budget applies at Ultra came from single chunks. The
VEGETATION apply grouped and filled every instance's MultiMesh buffer in
GDScript on the main thread (38-165 ms max per chunk in fast flight), and
WATER built its mesh arrays per cell (24-79 ms). Both now run as
`ThreadGuard` jobs on plain-data copies; the main thread only creates the
RenderingServer objects. Vegetation builds are requested and never waited
for: at most 3 run at once, nearest dirty chunks first, an outdated result
is dropped and the chunk is rebuilt, and a chunk keeps its previous
multimeshes until the new ones are committed (commit `perf(game): vegetation
and water chunk meshes are built on workers`).

`unbounded_flythrough`, Ultra, native, headless, 3 interleaved A/B pairs, all
taken **on a loaded machine (1-minute load 8-11)**, so they show the
direction and size of the change, not clean figures:

| metric | before | after |
|---|---|---|
| vegetation apply, max per chunk | 41-165 ms | 0.1-0.2 ms |
| apply p99 | 17-45 ms | 9-10 ms |
| chunks applied per second | 27-157 | 252-254 |

With water in the scene (2 runs): apply p99 1.9-2.7 ms, max 4.9-8.8 ms
against a 5 ms budget, so single frames can still go over. Tests:
`test_vegetation:test_chunk_build_runs_on_a_worker`, and the water test
checks the worker build. Windowed Ultra was not re-measured (UNVERIFIED).

## 4. Destruction-reload flake (FIXED, client side)

To get evidence I added temporary tracing: every StructuralUpdate for the
test's building, every ChunkData received and applied for its chunk with the
component-state diff, and the queue state at Bye. I ran the test (both
transports) 7 times. In **all 14 executions** a queued chunk was applied
*after* StructuralUpdates that had arrived after it, and turned 4-10
components back from removed (3) to detached (2). For example:

```
f3291 RECV chunk v31 (queued)
f3291 SU ["12=3"]
f3291 APPLY chunk v31 diff ["12:3->2", "21:3->2", "23:3->2", ...]
```

The client applies ChunkData sections from a budgeted queue, but
StructuralUpdate at once. A chunk received before an update but applied
after it overwrites the newer states. Components the client destroyed itself
(shattered glass, reported ComponentDestroyed) were reverted the same way
until the core's echo arrived. When the core's next re-issue of the chunk
was not delivered before Bye, the client's snapshot stayed stale while the
core correctly saved the newer state. That is the "40: 0->1 after reload":
the damage update was overwritten by an older queued chunk. **The core is not
at fault**: it sends the update first and then re-issues the chunk, in order.

Fix (`SimWorld._on_structural`, `BuildingSystem._reconcile_debris`):

- A queued chunk holding the building is applied before the update, so wire
  order is kept.
- This also covers a building whose first chunk is still only in the queue,
  where the update used to be dropped as "unknown building".
- A component this client destroyed stays destroyed when older chunk data
  says detached. The core always accepts and echoes 2 -> 3. A reset to
  intact still applies.

Tests: `test_world_order` (3 tests, all fail on the old code with "expected
1, got 0", "[0, 0]" and "expected 3, got 2"). After the fix the e2e test
passed **8 of 8 runs (16 executions, IPC + native)**. The flake was rare
before the fix too (the trace runs above all passed their assertions); the
revert itself happened in every run.

## 5. Saves isolation (FIXED)

- `WorldSaves` and `SaveStore` honour `$ULTRAREAL_SAVE_ROOT` (an absolute
  directory). Worlds go to `<root>/saves` and sandbox saves to
  `<root>/sandbox_saves`.
- `tests/run_tests.gd` points it at a fresh directory under the OS temp dir,
  resets the Settings autoload to the defaults (it used to load the player's
  `settings.cfg`) with `save_path` in that directory, and deletes the
  directory at the end.
- The runner lists the user data dir two levels deep before and after the
  run, and **fails the run** if anything new appeared. Engine logs, shader
  caches and `vulkan/` are excepted.
- Tests that wrote `user://test_world_saves`, `user://test_saves`,
  `user://test_saves_sandbox` and `user://test_*settings.cfg` now use the
  run's scratch dir.
- Benchmarks and devtools that instantiate the game scene use
  `BenchUtil.isolate_saves()`, and the temp root is removed in `_finalize`.
  These are `scenario_run`, `sim_preview`, `ui_preview`, `world_preview`,
  `people_bench`, `people_world_preview`, `player_body_preview`,
  `ui_gaps_preview` and `wq_capture`.
- `tools/run_milestone.sh` shares one `mktemp` root between its two phases
  (also passed under `--clean-env`, with a native path on Windows) and
  removes it. The CI release smoke tests passed on all 5 platforms with it.
- `test_save_isolation` (2 tests) checks the routing and that the leak check
  sees a new entry.

Left in the player's data (not deleted, as asked), in
`~/Library/Application Support/Godot/app_userdata/Ultrareal/`:

- `saves/`: `dbg_world_82325`, `loop_world_84474_1` to `_5`, 11
  `milestone_17961xxxxx` worlds, `suburb-7` (each with its `.world.json`)
- `test_saves/`: `autosave_18115_857920793`, `destroy_ipc_36101_870092863`,
  `destroy_native_45905_852411227`, `snap_49010_887249829`
- empty `test_saves_sandbox/` and `test_world_saves/`

## 6. Missing native library in an exported build (FIXED)

Godot aborts the process at startup when a library listed in the startup
extension list (`.godot/extension_list.cfg`, generated from every
`.gdextension` in the project) cannot be loaded from the bundle. Nothing in
the game runs before that. Godot does offer a way around it:
`GDExtensionManager.load_extension()` at runtime. Now:

- `tools/package.sh` ships the config as `res://bin/ultrareal_native.gdext`.
  It is not a `.gdextension`, so it is not in the startup list; it is
  included in the `.pck` through `include_filter`. The library is copied
  next to the executable (`Contents/Frameworks` on macOS, before signing).
- `SimNativeTransport.available()` loads it on demand. It first resolves the
  library for this platform from the config, checks that the file really
  exists (Godot's own search order: the path, the executable's directory,
  `../Frameworks`), and only then calls `load_extension`.
- When the library is missing or fails, the reason is kept in
  `SimNativeTransport.load_note` and shown in SimClient's fallback note:
  "native core library not available (native core library X is missing
  from the package); using IPC".
- The editor and dev tree still load `game/bin/ultrareal_native.gdextension`
  at startup, as before.

Evidence:

- CI Release run [46718629117](https://github.com/yegamble/ultrareal-godot/actions/runs/46718629117)
  on this branch packaged all 5 platforms. Every smoke test from the archive
  reported `game scene ready (native)` for the native run, then IPC: macOS,
  Linux x86_64 and arm64, Windows x86_64 and arm64.
- `test_sim_client:test_native_runtime_load_refuses_missing_library`.
- Local check: the CI macOS package, extracted, with
  `Contents/Frameworks/libultrareal_native.macos.universal.dylib` deleted,
  run headless with `--sim-transport=native` through both milestone phases
  (play: create, destroy, save, quit; then verify after relaunch). The game
  no longer aborts. Both phases logged `SimClient: native core library not
  available (native core library libultrareal_native.macos.universal.dylib
  is missing from the package); using IPC`, then `game scene ready (ipc)`
  and `done: 0 failures`. Before this change, the same deletion aborted at
  startup with `NSInvalidArgumentException` (packaging report §2).

## 7. Lightning flash and thunder (FIXED)

`EnvState.lightning` from the core is the distance in km of a strike since
the previous push. `EnvSystem` treated it as a storm intensity and flashed
from its own random timer. With a km value its interval formula went
negative, so it flashed almost every frame while the value was set. The
flash and the thunder were unrelated.

Now each push carrying a strike is one `EnvSystem.strike(km)`. It starts the
flash at once (brighter when near) and emits
`lightning_strike(km, strength)`. `AudioSystem.on_strike` schedules the
thunder from that same event, km / 0.343 s later. The local EnvDriver
(sandbox) keeps its intensity semantics, and its random strikes go through
the same `strike()`.

Tests:

- `test_env:test_lightning_flash_and_thunder_share_the_strike`: no flash
  without a strike over 2 s of storm pushes; one strike gives one flash at
  once and one thunder roll due 8.75 s later for 3 km; nearer strikes are
  brighter.
- `test_audio`: the e2e test now also checks that the strike flashed.

## 8. Lit-window light and moonless night

Two changes in the client (`building_system.gd`, `env_system.gd`):

- **Room lights behind lit windows** use cube shadows with a small bias
  (0.03, normal bias 0.4) instead of dual-paraboloid shadows with the
  default bias (0.2). With the old settings the thin walls (0.1-0.25 m) and
  the wall/slab joint let light through, so the lawn got a bright patch
  wider than the window. Now the patch on the lawn has the shape of the
  window.
- **Night ambient floor** (starlight and airglow). A moonless sky is nearly
  black, so a garden away from street lights was pure black (capture p10
  luma 0.0-0.1). At full night 3 % of the ambient now comes from a fixed
  blue-grey colour. In daytime nothing changes (sky contribution 1.0).

A/B captures, `wq_capture.gd ... suburb:7 night,moon`, windowed (Metal),
the same build with only these two changes reverted for "before". Luma is
mean / p10 out of 255. The renders are deterministic enough to compare, but
the machine was shared, so treat the numbers as indicative:

| shot | before | after |
|---|---|---|
| `moon_new_garden` (moonless, away from street lights) | 3.0 / 0.1 | 5.8 / 2.4 |
| `moon_full_garden` | 4.1 / 0.0 | 6.7 / 1.7 |
| `night_lawn_side` | 4.4 / 0.0 | 7.6 / 1.7 |
| `night_lawn_window` | 20.3 / 1.7 | 25.3 / 3.5 |
| `night_street` (street lights) | 21.4 / 0.7 | 23.9 / 2.4 |

Looking at the images: the full moon still lights the lawn clearly and
casts shadows, while the moonless garden shows tree trunks and house shapes
against the starry sky but the ground is still very dark. That is the
intended look, but no one has judged it on a calibrated display
(UNVERIFIED). In `night_lawn_window` the before image has light leaking past
the right edge of the window. The after image does not.

Tests: `test_env:test_env_system_applies_state` (no floor in daytime, floor
at night) and `test_world_lights:test_lit_windows_day_night_on_building_system`
(room lights use cube shadows with a small bias). Cost: cube shadows render 6
faces instead of 2 for up to 6 room lights (`room_light_pool`). It was not
measured on a quiet machine (UNVERIFIED).

## 9. Core wave 3 adoption in the client

### Obstacles (residents step around the player)

`game/world/sim_obstacle_feed.gd` (`SimObstacleFeed`, created by the game
scene) sends Obstacles 0x0E:

- **The player's body** (kind 0) at its feet, with the capsule's radius and
  height. It is left out in free flight (the body is in the air). In
  spectator mode it stays, because the body stays where it was.
- **Large props** (kind 1) within 24 m: a prop whose upright cylinder has at
  least a 0.3 m radius and 0.5 m height. The cylinder is the bounding box of
  the rotated prop, so a bin that was knocked over is low and wide. Nearest
  first, at most 32 entries including the player.
- **When**: a new set goes out when an entry appears or disappears, or one
  moved more than 0.25 m. Smaller moves are sent at most every 0.2 s. So the
  set is updated every 0.2 s while something moves, and once more after it
  stops. Positions are compared in world coordinates, so a floating-origin
  shift does not resend.

`PeopleSystem.on_body_contact`: the player walking into a resident no longer
stops them on the client side, because the core now makes them step around
or wait and the client stop plus catch-up fought that. A hard hit (sprinting
or a thrown prop) still makes them stumble.

The diagnostics overlay shows the core's `npc_obstacles`, `npc_avoiding`,
`npc_waiting`, `obstacles_invalid`, the number of messages sent and
`worker_idle_wakeups`.

Tests:

- `test_obstacles:test_send_rule` and `test_prop_entry_upright_and_tipped`
  (unit tests).
- `test_obstacles:test_{ipc,native}_obstacles_reach_the_core`, on the real
  core, suburb 7: the core's `npc_obstacles` equals the number of entries
  sent (the player and 1 prop) and `obstacles_invalid` is 0. With the player
  put 2.2 m ahead of a walking resident at 07:54, the core reports
  `npc_avoiding` 1. In free flight the set loses the player and the core
  follows. Passed 4 of 4 runs on each transport (3 local, 1 in CI on Linux); locally the first walker
  tried reacted each time.
- `test_game_scene:test_game_scene_flow_{ipc,native}`: in the real game
  scene the feed reports the player and the core uses the same set.
- `test_people:test_collision_and_reactions`: walking into a resident causes
  no client reaction; a sprinting player makes them stumble.

Not done: debris piles are not reported (only props); residents' reaction
was checked through the core's counters, not by measuring their path in the
game (the core tests `pop.TestResidentsWalkAroundThePlayer` do that).

### Load-screen text and `tech_era`

- The load screen no longer says that older saves with building changes are
  refused. The core upgrades a save from an older generator (gen 3 -> 4
  since wave 3), and when it cannot, it says why and the world is left
  unchanged (`LoadWorldScreen.older_generator_text`,
  `test_world_config:test_older_generator_load_text`).
- The create screen marks `postwar`, `industrial` ("generated as modern") and
  `near_future` ("generated as contemporary") as not implemented
  (`WorldConfig.ERA_GENERATED_AS`). `test_world_config:test_ipc_core_accepts_every_field`
  opens a world for every era on the real core and checks that the core
  reports an era as unsupported exactly when the UI marks it.

### Not done

- Saves written before this PR can hold debris poses frozen in mid-air by
  the old cap policy (verification-2 finding 1). New saves no longer get
  them (section 2), but old ones are not repaired on load. A repair (treat a
  DEBRIS pose equal to the built pose as unsettled) is a follow-up.
- Night street lighting under the lamps looks flat (verification-2, "seen but
  in PR #31's scope"). This pass changed only the ambient floor and the room
  lights. The street lamps are unchanged.
- The diagnostics overlay still runs off the screen (verification-2 finding
  7). The new residents line prints integers.

- GetRoute in the benchmark walker (`neighbourhood_walk`): not started. It is
  a benchmark change and does not affect stability. It stays in TASKS.
- The client still applies a queued chunk before a StructuralUpdate
  (section 4). Since wave 3 the core never lets an update overtake an older
  queued chunk, so this is now a second safeguard. It is kept because it also
  covers components the client destroyed itself.

## How to run

- Everything: `tools/test.sh`. The runner isolates saves and fails on a
  user-data leak.
- Stress soak: `tools/stress.sh 10 60`.
- Destruction profile: `tools/bench.sh destruction_stress ultra --transport=native`.
  The run JSON now has `dispatch_max_ms_by_type` and `apply_section_max_ms`.
- Obstacles: `tools/test_godot.sh test_obstacles`.
- Night captures: `Godot --path game -s res://devtools/wq_capture.gd -- <out> suburb:7 night,moon`.
  Each capture prints its luma (mean, p10, p90).
