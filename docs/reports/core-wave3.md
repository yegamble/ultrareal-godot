# Core wave 3: closing the gaps before scaling up

Branch `feat/core-wave3`. Date 2026-12-01. Apple M2 (8 cores: 4P+4E), 24 GB,
macOS 26, Go 1.26.2. The machine was shared with an auditor taking frame-time
measurements and a client engineer; every number below gives the 1-minute
load average of its run. CPU times come from `getrusage` (all threads), which
contention inflates less than wall time but still shifts by up to 1.5-2x
between runs (cores slow down when the machine is busy), so before/after
pairs were measured alternating, and where they disagreed both are given.
Status words as elsewhere: numbers only from executed runs.

## Protocol additions (all additive; golden vectors in `core/proto/testdata`)

For the Godot engineer, in the order to adopt them:

1. **Obstacles 0x0E** (client -> core): `u32 n`, n x (`u8 kind, f64 x,y,z,
   f32 radius_m, f32 height_m`); kind 0 player, 1 other large body; base
   centre (feet) in world coordinates; each message replaces the set (`n = 0`
   clears), at most 32 used. Send the player's body whenever it moved
   > ~0.25 m or every 0.2 s while it moves (not tied to SetViewer, whose
   position may be a camera). Goldens `obstacles`, `obstacles_clear`;
   `SimProto.encode_obstacles()` exists.
2. **GetRoute 0x0F / Route 0x92**: `f64 from_x, from_z, to_x, to_z, u8
   mode` (0 walk) -> `u8 ok, str error, f32 length_m, u32 n, n x (f64 x,y,z,
   u8 kind)` with kind 0 start, 1 sidewalk, 2 crossing, 3 path, 4 off network.
   For the benchmark walker (`neighbourhood_walk`) and later navigation.
   Goldens `get_route`, `route`, `route_error`; `SimProto.encode_get_route()`
   and the decoder exist.
3. **gen_version 4**: house top ceilings (kind 4) and gable roofs (kind 15,
   roof material) come in consecutive ~3.2 m sections, each a component with
   its own state; StructuralUpdate can now detach part of a roof. Hip roofs
   (kind 22) are unchanged. `WorldConfig.GEN_VERSION` is 4 in the client (it
   is checked against the core by `test_world_config`). A gen 3 save loads
   with `migrated` in WorldInfo (states remapped onto the sections; the
   load-screen text "saves with building changes are refused" is wrong for
   gen 3 saves now).
4. **Ordering**: a StructuralUpdate is never delivered before an older
   ChunkData of its building's chunk that was still queued (it used to
   overtake it on the control lane). No client change needed; a client that
   worked around stale frames after updates can drop the workaround.
5. **WorldInfo `unsupported`** now lists `tech_era` values without their own
   content (`postwar`, `industrial` -> generated like `modern`;
   `near_future` -> like `contemporary`; free text), with the reason. The
   create screen could mark them like `planet_radius_m`.
6. **Stats**: `worker_idle_wakeups`, `npc_obstacles`, `npc_avoiding`,
   `npc_waiting`, `obstacles_invalid`.

Client changes made in this branch (codec only, plus the generator version
constant): `game/sim_client/sim_proto.gd` (Obstacles / GetRoute encoders,
Route decoder, type names), `game/tests/test_sim_proto.gd` (byte-exact
encoders and Route decode against the new goldens),
`game/core_types/world_config.gd` (`GEN_VERSION` 4). The game does not send
Obstacles or GetRoute yet.

## 1. Idle worker-pool cost (done)

Cause: `Streamer.SetViewer` (every client frame) ended with
`cond.Broadcast()`, so the 7 parked workers (and the OS threads behind them)
woke, found the queue empty and parked again, 60-110 times a second. Fix:
`wakeLocked` wakes one parked worker when jobs are queued and no wakeup is in
flight; a worker that takes a job wakes the next while jobs remain (chained
fan-out); a worker finishing a job takes the next without parking. The
refresh no longer allocates its per-call set (epoch marks). Stats gain
`worker_idle_wakeups`.

| measurement | before | after |
|---|---|---|
| `stream.TestIdleWorkersStayAsleep`: idle wakeups for 200 viewer updates that need no chunk | 1393 | **0** (asserted) |
| `stream.BenchmarkIdleViewerUpdates` (7 workers, fly-through SetViewer every 2 ms, 1500 updates): idle wakeups per update | 6.84-6.85 | **0.14** (all tied to real edge-chunk jobs) |
| same, process CPU per update minus the measured floor (the 2 ms pause alone), run A (load 4-6) | 46.0 / 41.9 us | 20.0 / 27.9 us |
| same, run B (load 6-10; the floor itself varied 17-38 us) | 47.9 / 28.3 us | 31.6 / 39.4 us |
| `wiring.BenchmarkFlythroughCoreCPU/speed=0.5` (real engine, all components, 60 Hz SetViewer + Tick, no generation needed): process CPU per frame | 125 / 102 / 80.5 (profiled) us (load 4-6); 138 / 133 us (load 6-10) | 95 / 75 / 62.8 us; 114 / 94 us |
| same, `speed=40` (the suburb_flythrough path: edge chunks keep generating) | 807-985 us | 848-1015 us (generation dominates; no measurable difference) |
| `stream.BenchmarkStreamerThroughput` (trivial generator) | 315-365 k chunks/s | 317-343 k chunks/s |

CPU profile of the hover case (30 s, 1800 frames): `runtime.wakep` 16.9 % ->
10.1 % of samples, `pthread_cond_signal` 14.5 % -> 7.6 % (the profile also
contains world creation). What remains per update is the viewer refresh
itself (~20 us for a 384 m radius) and one wakeup of the engine and writer
goroutines per frame. Not re-measured: the 30 s pprof of the Godot
suburb_flythrough scenario (needs the game and a quiet machine).

## 2. Vegetation placement (done)

Profile of a cold chunk (forest LOD 0, 1.35 ms): habitat lattice 28 %
(terrain sampling 14 %, stand and patch noise 14 %), tree candidates 28 %,
ground 14 %, shrubs 11 %, spacing suppression 10 %; `math.Exp` alone 11 %.
In streaming the same chunk is generated 3-4 times (LOD 1 -> LOD 0 -> LOD 1,
detail changes, partial updates, `Count` for every VegetationDestroyed).

Changes, all bit-identical:
- **Placement cache** (`veg/cache.go`, the standing TODO): LRU of 256 chunk
  placements (~20 KB each for a forest chunk; recycled entries, 0
  allocations). A placement made at limit L serves every LOD with a limit
  <= L because each LOD list is a prefix; with the cache a chunk is placed
  once at the LOD 0 limit (shrubs are placed fully at any limit > 0, so this
  costs little extra). Placement never depends on edits or destroyed plants,
  so a cached placement is exactly a fresh one; heights come from the frame's
  TERRAIN at emit time.
- Existence is decided before the species weights (patch noise, `exp`) for
  trees and shrubs (the tests involved have no side effects and the weights
  are positive wherever suitability is, so the candidate is placed under
  exactly the old conditions); fern patch noise only where ferns can grow;
  species patch noise computed on demand per lattice node; candidates
  outside the chunk skip their yaw/scale draws; temperature once per
  candidate; lattice heights only for callers without TERRAIN.

Evidence: `veg.TestOutputGolden` (fingerprints recorded before the batched
sampler, now with and without the cache), `TestBatchedSamplingMatchesPointSampling`
(cache off), `TestPlacementCacheMatchesFreshPlacement` (random LOD / heights /
destroyed / Count sequences through a 3-entry cache, also from 4 goroutines),
`TestPlacementCacheBounded`, `TestAppendChunkAllocationFreeUncached`,
`TestAppendChunkAllocationFree`; the wiring determinism and save/reload
byte-identity tests.

Per chunk (CPU, `-benchtime` as given):

| benchmark | before (main) | after |
|---|---|---|
| `wiring.BenchmarkVegetationStreaming`: one lap of the suburb_flythrough path (1,083 generations, settlement factor, TERRAIN passed as the engine does), vegetation CPU per generated chunk; interleaved minima of 6 runs, load 6-7 | 1977 us | **526 us (-73 %)**, cache hit ratio 0.76 |
| same, single runs at load 9-12 | 1259-1314 us | 316-386 us |
| `veg.BenchmarkChunkForest` (cold placement, cache off), interleaved minima, load 6-7 | 2.00 ms | 1.89 ms (-5 %) |
| `veg.BenchmarkChunkCustom` (cold), same | 1.95 ms | 1.82 ms (-7 %) |
| same two, one quieter pair (load 9-10) | 1.41 / 1.32 ms | 1.24 / 1.14 ms |
| `veg.BenchmarkChunkForestCached` / `LOD1Cached` (served from the cache) | (no cache) | 2.3-4.1 / 1.2-1.9 us |

The cold placement itself is only modestly faster; the gain is that a chunk
is placed once instead of 3-4 times. Bigger cold-path wins would need a
cross-chunk lattice cache (half of each lattice belongs to the neighbours)
or skipping margin candidates lazily (TASKS).

## 3. Residents and the player (done in the core; client must send Obstacles)

`sim.ViewerState.Obstacles` carries the validated set into `pop.Advance`.
For each walking active resident (`pop.obstacleResponse`): the nearest
obstacle ahead (from its rendered position along its plan direction, up to
3.5 m, base within 1.2 m of its feet height) whose clearance circle
(radius + 0.3 m body + 0.15 m) touches its current or default keep-right
line is passed on the side needing the smaller change (ties right), on the
sidewalk if the offset fits (0.55 m), else up to 1.3 m off its line; where it
cannot (wider bodies, doorways, the ends of a walk) it walks to 0.5 m short
of the clearance circle and waits, reported as idle with speed 0, for at most
8 m of lag behind its schedule (~6 s), then continues. It also stops while
the obstacle is close and the sidestep is not complete. Lateral motion uses
a 0.35 s relaxation; afterwards it catches up with its schedule. Lag carried
across consecutive walk segments no longer jumps to the next walk's start.
Pure function of the state and the reported positions.

Evidence: `pop.TestResidentsWalkAroundThePlayer` (seed-1234 morning, 4
residents whose path crosses the player's point: without the obstacle they
pass 0.20 m from it, with a 0.35 m player at least 0.80 m, all get 7-9.5 m
past it in 10 s; an obstacle 3 m above is ignored),
`TestResidentsWaitForABlockingBody` (1.5 m body: never closer than
radius + 0.3 m, stops 2.43 m from its centre, reported idle / speed 0),
`TestObstacleAvoidanceDeterministic` (bit-identical batches),
`wiring.TestObstaclesReachThePopulation` (validation, clearing, world
switch). Not done: standing / sitting people do not react, transitions
after clock jumps ignore obstacles, a body blocking a walk for more than ~6 s
is walked through, no reaction to moving obstacles' velocity (positions only).

## 4. Walkable routes (done)

`pop.Model.Route`: the nearest node of the walkway graph's main component to
each endpoint (within 50 m), A* on the graph (sidewalks, junction crossings,
front and park paths), straight legs to the endpoints; answered on the
engine goroutine. Evidence: `pop.TestRoutesFollowWalkways` (2 seeds x 12
routes: every network leg is a graph edge and passes the walkway check -
sidewalk / lawn / paving, carriageway only on crossing legs, never through a
building -, endpoints exact, length reported = summed, >= straight line,
deterministic, same length both ways), `TestRouteErrors`,
`wiring.TestGetRouteOnSuburb` (spawn to the farthest house: 298.9 m, 220
points, 184 sidewalk legs; errors as replies). `pop.BenchmarkRoute`: across
the suburb (263 m straight, 387 points, path cache cleared) 0.19 ms at load
23. Not done: the bench walker does not use it yet (client).

## 5. `tech_era` (done: reported, not invented)

Of the client's six values only `modern` (overhead utility poles),
`contemporary` (buried utilities) and `medieval` (medieval houses whatever the
arch_style) generate their own content; `postwar` and `industrial` generated
exactly like `modern`, `near_future` like `contemporary`, silently. They are
now listed in WorldInfo `unsupported` (as is free text), with the era they
generate as. Making them distinct would change every existing world of
those eras (another GenVersion step with pinned saves) for little value now.
`world.TechEraBase` mirrors the settle keyword rules and
`settle.TestTechEraContent` ties both together: the three supported values
produce pairwise different content (fingerprint of buildings, point
features and props; poles present / absent as documented; medieval houses
= the medieval_rustic profile), every other value byte-identical content to
its base; `world.TestUnsupportedTechEra`.

## 6. Progressive ceiling and roof failure (done; gen_version 4)

State is per component, so partial collapse needs more components: the top
ceiling of each block is emitted as strips across its joists and each gable
roof as prisms along the ridge (full cross-section), ~3.2 m each, in place
of the whole. In `core/structure` the sections form a **Group**: a section's
support line counts where the group's combined bearing on that line
(including rails and the walls under fallen sections) leaves no stretch
longer than `MaxBearingGap` (3.6 m) over the section and covers 25 % of the
group's width; each section carries its own load and fails on its own. So a
short hole is bridged exactly as for the whole ceiling (losing one pier stays
local), while a longer one drops the sections over it. Hip roofs stay one
piece (their sloped ends are no prism).

Evidence: `structure.TestSectionedCeilingFailsProgressively` (3 strips on
3-piece walls: a 3 m hole anywhere drops nothing, a 6 m hole drops exactly
the two strips over it, the whole wall drops all; ungrouped strips would drop
the one over a 3 m hole), `TestGroupMustBeOneWayBeams`,
`settle.TestLongHoleInEaveWallDropsOnlyThePartOverIt` (176 houses, a 4.2 m
hole from one corner of the eave wall: 356 ceiling / roof parts over it fell,
228 parts more than 2 m beside it stayed up; parts within 2 m may go with the
lintel of the next opening), `TestLongHoleInEaveWallBringsDownCeilingAndRoof`
(whole eave wall: everything over it down), unchanged
`TestGroundFloorDemolitionBringsDownEverythingAbove`,
`TestSinglePierRemovalIsLocal`, `TestPartitionRemovalIsLocal`.

Generation: only these components changed. `settle.TestSectionsMergeToGen3`
merges the sections back and matches fingerprints recorded with the gen 3
generator (3 seeds/styles, 7,743-8,818 components, 397-608 extra sections).
`TestDefaultArchStylesUnchanged` now pins the gen 4 fingerprint.

Migration 3 -> 4 is compatible: the step sets meta `settlement_index_gen: 3`
(committed with the migration); the settlement layer remaps every stored
building record while loading (`settle.Building.LegacyStarts`: each section
inherits its ceiling's / roof's status and damage, a settled debris pose of
a sectioned part is dropped so the sections fall again, other components
keep their state at their shifted index, open doors move with their index)
and marks the chunks dirty; the engine commits at once, which clears the
marker (a crash before that commit remaps again). Evidence:
`settlement.TestGen3DeltasRemapped` (a gen 3 record: destroyed roof ->
every section detached without pose, damaged component after it at its new
index, door, unsplit detached wall with pose; rewritten record reloads as a
plain current record; an out-of-range gen 3 index is reported corrupt),
`wiring.TestGenVersion3SaveMigrates` (real registry, migrated info, building
state kept, meta clean, second load plain), `sim.TestDefaultGenStepsCoverHistory`.
Limits: the historical event log keeps gen 3 component indices for old
events; restoring a named snapshot taken by a gen 3 core should go through
the same migration (the restored meta says gen 3), but that path is
UNVERIFIED (no test).

Cost: `settle.BenchmarkHouseStructureSolve` 233-250 us -> 314 us (one run
1.38 ms at load 41); plan creation unchanged within noise.

## 7. Flaky tests (done: one real ordering bug fixed)

Loops (one heavy run at a time):
- `sim.TestComponentRouting`: `go test -race -count=100 -cpu 1,2,4,8` (400
  runs) at load ~30 (other agents' suites): 0 failures. The CI panic was the
  test's own wait condition (fixed before this branch: it pumps until chunk
  (0, 0) itself arrived).
- `wiring.TestInterruptedSaveRecovery`: `-race -cpu 2,4`, 11 complete runs
  at load 5-13: 0 failures (12-13 rounds each, kills on both sides of the
  commit point every run); the 12th run was cut by my loop's 10 min
  `go test` timeout, not by the test. No ordering bug found in save or load.
- **Found and fixed**: StructuralUpdates were pushed on the control lane,
  which the outbox delivers before the bulk lane, while a re-issued ChunkData
  of the same building's chunk, generated before the event, could still be
  queued. The client applied the update and then the older frame, showing a
  component in its old state until the next re-issue arrived. A client that
  saves, quits or compares in that window sees a reload differ in exactly
  the way reported by the client engineer (a component 0 before reload, 1
  after: the update had set 1, the stale frame 0, the store had 1). Fix:
  updates are pushed after the batch's invalidation (from then on no frame
  with the older state can be queued: running jobs are restarted, their
  frames dropped) and fenced behind the queued frames of their chunk
  (`Outbox.PushControlAfter`; bulk frames carry their chunk). Regression:
  `sim.TestStructuralUpdateNeverOvertakesOlderChunkData` (deterministic: the
  first event's re-issue is held in the outbox while a second event changes
  components; failed before - "component 3 went back 2 -> 0 with a
  ChunkData" - passes 20/20 under `-race`), `stream.TestPushControlAfterFencesChunkFrames`.
  Whether this was the client test's cause is UNVERIFIED from the core side
  (the client engineer on `fix/game-stability` owns that test).

## 8. Persistence soak (done)

`wiring.TestPersistenceSoak`: cycles of a helper process that opens the
persistent suburb, streams (the viewer circles the spawn), applies a
deterministic random stream of modifications per step (counter prop move,
terrain edits, building damage / destruction / DebrisSettled / DoorState,
VegetationDestroyed, prop removal, spawned objects, and on every third step a
~100-chunk edit burst so that its manual save is long), saves manually every
third step and autosaves (0.5 s of tick time) otherwise, and prints every
save its client saw acknowledged; the parent SIGKILLs it at a random moment
(70 % while a manual save is in progress), reopens the save with a fresh
engine and requires: WorldInfo without `corrupt`; the loaded state is one
save no older than the last acknowledged one (decoded from the counter
prop); every chunk in view byte-identical (version aside) to a reference
engine that applied the same steps live. The next cycle continues on that
save. CI runs 6 cycles (3 under `-race`), ~7-9 s; nightly job
`persist-soak` runs 15 minutes (input `persist_soak`).

Runs: 6 cycles several times while developing (all PASS); 60 cycles at load
7-14 in 70.7 s: PASS, 42 kills mid-save and 18 between saves, 67 manual and
110 autosaves acknowledged, the reopened save was the last acknowledged one
28 times and a newer one (the save completed but its acknowledgement was not
printed before the kill) 32 times, never older. Not run yet: the nightly
15 min version (first scheduled night after merge).

## Verification

`tools/test.sh` on the rebased branch: see the PR description for the
result of the run before merging.
