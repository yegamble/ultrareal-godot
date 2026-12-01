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
| 8 | lit-window light on lawns; moonless-night readability | see section 8 |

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

Stress runs after the fix: STRESS_RESULTS.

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

APPLY_RESULTS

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

NIGHT_RESULTS

## How to run

- Everything: `tools/test.sh`. The runner isolates saves and fails on a
  user-data leak.
- Stress soak: `tools/stress.sh 10 60`.
- Destruction profile: `tools/bench.sh destruction_stress ultra --transport=native`.
  The run JSON now has `dispatch_max_ms_by_type` and `apply_section_max_ms`.
- Night captures: `Godot --path game -s res://devtools/wq_capture.gd -- <out> suburb:7 night,moon`.
  Each capture prints its luma (mean, p10, p90).
