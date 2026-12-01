# Benchmarks

Reference machine: Apple M2 (8 cores: 4P+4E), 24 GB RAM, integrated GPU (Metal), macOS 26, 2560×1664 display.
This is a laptop SoC, not the eventual "reference desktop"; desktop numbers are UNVERIFIED until run on one.

Numbers are added only from executed runs, with the command that produced them.

## Go core: terrain streaming (2026-12-01, load average 6-7; details in docs/reports/core-engine.md)

`cd core && go test ./sim -run x -bench EngineChunks -benchtime 8x` (end to end through sim.Engine, warm erosion regions, 384 m radius, mixed LOD 0-2):

| workers | chunks/s | MB/s |
|---|---|---|
| 1 | 1465 | 35.6 |
| 2 | 2514 | 61.0 |
| 4 | 4422 | 107 |
| 7 | 7139 | 173 |

`go test ./terrain -run x -bench 'Tile|RegionErosion' -benchtime 5x`: tile LOD 0 1.24 ms, LOD 1 0.38 ms, LOD 2 0.13 ms, LOD 3 0.056 ms (0 allocs); one erosion region 430 ms (once per 2 km region, cached).
`go test ./proto -run x -bench .`: ChunkData LOD 0 encode 10.8 µs (0 allocs), decode 10.9 µs.

## Go core: population (2026-12-01, load average 2.5-3.7; details in docs/reports/core-pop.md)

`cd core && go test ./pop -run x -bench . -benchtime 2s` (dense 2 km town, 481 houses, 1,480 residents, weekday 07:45):

| benchmark | time/op | allocs |
|---|---|---|
| Tick with 50 / 200 / 1000 active people (60 Hz, incl. 2 Hz selection over all residents, 5 Hz messages) | 10.2 / 40.6 / 159 us | 0 |
| far-tier state query, cold / cached plan | 1.69 us / 40 ns (10^5 cold queries: 0.17 s) | 0 |
| walkway graph, 1 km suburb / 2 km town | 34.9 ms / 174 ms | |
| world open (`wiring.BenchmarkColdLoadModifiedWorld`) | 158 ms (122 ms before population) | |

## Go core: integration (2026-12-01, load average 2.5-3; details in docs/reports/core-integration.md)

`cd core && go test ./settle -run x -bench GradeChunk -benchtime 50x` (graded terrain for a built-up chunk, padded 67x67 tile): per-point Height+Surface as before integration 4.57 ms -> batched `ModifyGrid` 1.42 ms (LOD 1: 1.26 -> 0.50 ms), 0 allocs, bit-identical.

`cd core && go test ./wiring -run '^$' -bench 'ChunkGen|EventApply|StructuralSolve|SaveDirty|ColdLoad' -benchtime 30x` (test terrain settings, 1 erosion iteration; ColdLoad 10x):

| benchmark | time/op | notes |
|---|---|---|
| chunk with settlement, LOD 0, detail 0 (tile + grading + BUILDINGS + MESH + POINTS + VEGETATION + encode) | 4.16 ms | 127 KB frame, 39 allocs |
| ... detail 1 (+ interiors, PROPS) | 4.17 ms | 142 KB frame, 14 allocs |
| ObjectMoved applied | 1.9 µs | 3 allocs |
| ComponentDamaged applied (incl. structure solve) | 10 µs | 5 allocs |
| ComponentDestroyed of a foundation through the engine until StructuralUpdate | 0.16 ms | 185 component changes |
| Save, 1 / 20 / 200 dirty chunks (fsync) | 3.3 / 3.4 / 3.7 ms | 1.2 / 5.4 / 34 KB written |
| cold load of a modified world (137 chunks: edit, moved prop, damage, destroyed plant each) | 122 ms | plan + deltas + veg/env |
| on disk per modified chunk (that save, after compaction) | 122 B | |

`go test ./cabi -run TestNativeSendPollDoNotAllocate`: ur_send / ur_poll 0 allocs in steady state.

## Go core: vegetation and environment (2026-12-01, load average 5-6; details in docs/reports/core-veg-env.md)

`cd core && go test ./env ./veg -run x -bench .` (all 0 allocs/op):

| benchmark | time/op |
|---|---|
| veg chunk LOD 0, forest preset (489 plants) | 1.70 ms |
| veg chunk LOD 3, forest preset (101 trees) | 0.96 ms |
| veg chunk LOD 0, custom preset (425 plants) | 1.53 ms |
| env tick at x1 / at x10^4 | 2.1 µs / 13.5 µs |
| env weather evaluation | 0.95 µs |
| env new world (60-day surface spin-up, once per open) | 104 ms |


## Godot game on the real core: frame times while streaming (2026-12-01; details in docs/reports/game-sim-client.md)

`tools/test_godot.sh frametime` (headless) or `Godot --path game -s res://tests/run_tests.gd -- frametime` (windowed): Low preset, IPC, suburb seed 7, 40 s flight at 30 m/s; per-frame main-thread stage times.

| run | load avg | avg ms | p95 | p99 | max | drain p99/max | apply p99/max | terrain commit p99/max | building commit p99/max | chunks / MB |
|---|---|---|---|---|---|---|---|---|---|---|
| windowed 1600x900 (Metal) | 4.0-6.0 | 8.55 | 10.05 | 12.84 | 27.8 | 0.34 / 2.37 | 2.58 / 4.56 | 0.80 / 2.05 | 0.06 / 3.15 | 286 / 10.7 |
| headless | 2.4-2.9 | 6.91 | 8.80 | 9.85 | 32.1 | 0.40 / 2.46 | 2.34 / 7.06 | 0.80 / 2.22 | 0.09 / 3.28 | 288 / 10.8 |

ChunkData decode on worker threads: ~0.25 ms per chunk (68-78 ms total per run).

## Go core follow-ups (2026-12-01; details in docs/reports/core-followups.md)

Machine shared with up to six other build/test jobs: 1-minute load average 38-68 during these runs; absolute times are inflated, ratios and byte counts are not.

Chunk re-issue traffic of a destruction burst (`go test ./wiring -run TestDestructionBurstSendsOnlyChangedSections -v`): 25 reports on one house of the suburb (4 panes destroyed + 4 echoes, 2 wall hits, foundations until collapse, 6 debris settles each reported twice, a prop knocked over and settling).

| | ChunkData frames | bytes |
|---|---|---|
| before (every report re-issued the whole chunk) | 25 | 1,812,348 |
| after (no-ops send nothing; updates carry only BUILDINGS + DEBRIS / PROPS) | 14 | 160,666 (-91 %) |

| benchmark | time/op | allocs | load avg |
|---|---|---|---|
| Overview 256 x 256 of the 1 km suburb (graded heights, water, roads, buildings; background job, through the engine) `go test ./wiring -run x -bench Overview -benchtime 10x` | 171-186 ms | 88 | 68 |
| Population Tick, 10^5 residents (synthetic: the 2 km town's 1,480 residents replicated 68x), 128 active, CPU time `go test ./pop -run x -bench 'Large|BenchmarkTick$' -benchtime 2s` | 1.83-2.88 ms -> 0.62-0.63 ms | 0 | 140-200 |
| Population selection at 10^5, r = 40 m (718 in radius) / r = 150 m (9,227 in radius), CPU time | 49-54 ms -> 2.5-4.0 ms / 50-78 ms -> 11-12.5 ms | 0 | 140-200 |
| Population heap after warm-up at 10^5 | 341 MiB -> 108 MiB | | 140-200 |
| Population selection after an EnvControl (all plans stale, full re-plan) at 10^5 | 418-424 ms -> 539-602 ms (worse; one-off) | | 140-200 |
| Population Tick, small town (1,480 residents) at 50 / 200 / 1000 active | 58-61 / 130-142 / 452-466 us -> 46-52 / 134-136 / 472-541 us | 0 | 140-200 |
| Vegetation chunk, batched terrain sampling (old/new test binaries alternating, 8 rounds, CPU medians): forest LOD 0 / forest LOD 3 / custom LOD 0 | 2.71 / 1.59 / 2.41 ms -> 2.32 / 1.37 / 2.32 ms (-14 / -14 / -4 %) | 0 | 38-66 |
| Habitat lattice 23x23 (terrain `BenchmarkSampleLattice{Point,Rect}`) | 163-180 us -> 107 us | 0 | ~6 |
| Terrain tile with WATER (`go test ./terrain -run x -bench 'BenchmarkTile$'`, interleaved, CPU medians) LOD 0 / 1 / 2 / 3 | 2.56 ms / 757 / 252 / 87 us -> 2.76 ms (+8 %) / 783 (+3 %) / 255 (+1 %) / 94 us (+8 %) | 0 | 30-100 |
| House structure solve, largest house, a ground-floor wall line removed (`settle BenchmarkHouseStructureSolve`, A/B alternating, 6 rounds) | 236 us -> 445 us (longer cascade: partitions, doors, frames now fail too) | 0 | 126-147 |

WATER adds 21,127 bytes to a LOD 0 chunk with water (TERRAIN: 50,706) and 8 bytes to a dry chunk.


## Game: people (2026-12-01, load average 120-285 - contended, see note)

`Godot --path game -s res://devtools/people_bench.gd -- out.json <preset> 30 <on|off> 17.5` (windowed, Metal Forward+, suburb seed 7, 120 active residents, everyone on the map simulated and rendered incl. indoors, fixed 120 m square camera path 6 m above the street):

| preset | people | visible avg / max | frame avg / p95 / p99 ms | people CPU avg / p99 ms | load |
|---|---|---|---|---|---|
| Low | on / off | 83 / 105 | 23.9 / 41.0 / 59.2 vs 12.4 / 22.7 / 29.3 | 2.94 / 6.31 | 149-181 |
| Medium | on / off | 87 / 105 | 38.0 / 52.3 / 64.6 vs 22.2 / 35.3 / 48.6 | 3.06 / 4.69 | 220-283 |
| High | on / off | 86 / 105 | 59.4 / 80.2 / 107 vs 115 / 184 / 231 | 3.25 / 8.15 | 273-285 |

Clean pair at Low after the merge (load 27-31): people on 19.5 / 27.3 / 39.5 ms (avg / p95 / p99) vs off 19.3 / 27.0 / 34.2 ms, people CPU 2.48 ms avg. The table above is not a clean benchmark: other agents' test suites saturated the machine (High "off" slower than "on"). The people system's own main-thread cost (~3 ms for ~85 visible) is the robust number. Per-person costs from `game/devtools/people_profile.gd` (headless, load 132, upper bounds): near pose 32 us + rig write 3 us, crowd gait 7.4 us + interpolation 2.1 us + instance write 1.5 us; mesh build 0.13-0.5 s per person on a worker. Details: docs/reports/game-people-visuals.md §4.
