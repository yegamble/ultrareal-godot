# Benchmarks

Reference machine: Apple M2 (8 cores: 4P+4E, 10-core GPU), 24 GB RAM, Metal, macOS 26, 2560×1664 display; a MacBook Air (`Mac14,2`, fanless: sustained GPU load can throttle).
This is a laptop SoC, not the eventual "reference desktop"; desktop numbers are UNVERIFIED until run on one.

Numbers are added only from executed runs, with the command that produced them.

## Combined regional map

2026-12-18 · Linux amd64, four-CPU quota, Go 1.26.12, Godot 4.5.2 headless.
One sample per seed and transport on a shared host. Times start after opening
the world and querying the six routes. They include the whole 1024² overview
request, worker jobs and map installation, with no 3D viewer. Concurrent
tests affected wall time. These samples cannot establish relative transport
speed or GPU frame time.

| Seed | IPC | Native | Cropped RG8 paving | Separate LA8 mask |
|---|---:|---:|---:|---:|
| 7 | 3,265 ms | 3,643 ms | 877 × 2053 | 1024 × 1024 |
| 42 | 4,116 ms | 4,115 ms | 2074 × 1677 | 1024 × 1024 |

Run `tools/region_trial.sh --map-only seed=7` and repeat with `seed=42`.
See the [rendered maps and measurements](docs/reports/region-atlas.md).

## R2 engine trial

On `7e1d7e6`, Linux amd64, Intel Xeon Platinum 8573C, four CPUs, Go 1.26.12, production erosion. No renderer or competing test jobs ran during the measurements. The [trial report](docs/reports/region-roads.md) gives commands. Times include frame handling and delivery to the Go engine outbox, excluding client decode. The separate player runs exercise both transports.

| Seed and metric | Five series in order | Median | Worst | Limit |
|---|---|---:|---:|---:|
| 7 · fresh open, s | 14.061, 13.844, 13.968, 14.023, 13.443 | 13.968 | 14.061 | 25 median, 45 each |
| 42 · fresh open, s | 13.024, 12.772, 13.586, 15.035, 13.443 | 13.443 | 15.035 | 25 median, 45 each |
| 7 · walk p95, ms | 0.452, 0.373, 0.559, 0.432, 0.495 | 0.452 | 0.559 | 5 |
| 42 · walk p95, ms | 0.899, 1.305, 1.439, 0.860, 0.964 | 0.964 | 1.439 | 5 |
| 7 · detail chunk p95, ms | 5.056, 4.286, 4.261, 4.478, 4.102 | 4.286 | 5.056 | 12 |
| 42 · detail chunk p95, ms | 4.577, 4.034, 4.735, 4.067, 4.450 | 4.450 | 4.735 | 12 |

Percentiles use nearest rank, independently recomputed from every raw series. Each series measured 108 unique unordered pairs of sidewalk nodes. The full-detail LOD 0 samples covered the chunks containing centreline samples and house origins. One warm-up lap preceded five laps of 41 chunks on seed 7 and three of 89 on seed 42. The largest frames were 114,594 and 110,022 bytes respectively. Across all ten runs WorldInfo JSON peaked at 12,546 bytes and Stats JSON at 1,193 bytes. No invalid frames or failed jobs. These sizes cover the sampled regional corridor, without an exhaustive sweep of the whole 4,096-chunk world.

All opens computed 16 erosion regions and evicted zero. Median allocated bytes per open including harness and decode were 181,871,704 and 176,666,608. With generator caches warm, five full seed 7 plan constructions averaged 1.501 s, 49,337,331 B and 23,974 allocations per operation with zero additional regions and evictions. The [per-run data](docs/reports/region-road-series.json) records opens, sizes and percentiles. Earlier exploratory runs with several processes competing for the same four cores exceeded the limits. The table is an isolated core measurement. Rendered High and 60 FPS remain separate gates.

### Repeat after crossing and surface corrections

I repeated both commands on 2026-12-14 at `aa78566` (code at `d3966b2`) on the same four CPUs, after stopping the captures and completing the Jolt runs. I recomputed the nearest-rank percentiles and checked the wire limits on all [ten series](docs/reports/region-road-final.json). Each cell gives the median and worst of five runs.

| Seed | Cold open, s | Uncached walk p95, ms | LOD 0 chunk p95, ms | Allocated per open, bytes | Largest chunk, bytes |
|---|---:|---:|---:|---:|---:|
| 7 | 15.501 / 15.868 | 0.495 / 0.656 | 5.381 / 8.190 | 181,871,784 / 181,971,280 | 114,594 |
| 42 | 14.788 / 15.542 | 1.337 / 2.241 | 5.960 / 7.010 | 176,668,560 / 176,669,984 | 109,662 |

The repeat covered 1,080 walk queries and 2,360 warm detail samples. WorldInfo and Stats peaked at 12,546 and 1,194 bytes. All ten engines had three households, 16 erosion regions computed, zero evictions, zero invalid frames and zero failed jobs. Five warm seed 7 plans averaged 1.666 s, 49,340,137 B and 24,000 allocations per operation with no further regions or evictions. All measured engine costs passed their limits. The [High comparison](docs/reports/region-roads.md#remaining-performance-gate) still needs hardware rendering.

## R1 site selection

2026-12-13 · `998b763` · Linux amd64 · Intel Xeon Platinum 8573C · four CPUs of cgroup quota, 16 GiB memory · Go 1.26.12 · `GOMAXPROCS=4`. Astra and the reviewer ran the [same benchmark commands](docs/region/astra-01.md#verification) in separate windows with the local test and rendering workloads idle. Timings exclude the race detector. These are planner measurements on seed 7, independent of game frame times.

Cold includes constructing the generator for each single iteration. Each warm sample measures ten complete selections on a generator prewarmed once outside the timer. Both include the terrain rectangle and all planner allocations. The [review](docs/reports/region-sites.md) covers the inputs and result ownership. The gates are 20 s cold median and 250 ms warm median.

| Run | Median ms/op | Worst ms/op | Median MiB/op | Worst MiB/op | Median allocs/op |
|---|---:|---:|---:|---:|---:|
| Astra · cold | 12,127.658 | 12,275.993 | 131.459 | 131.459 | 556 |
| Astra · warm | 92.651 | 103.008 | 6.750 | 6.751 | 44 |
| Reviewer · cold | 14,130.073 | 17,158.155 | 131.459 | 131.464 | 555 |
| Reviewer · warm | 84.325 | 108.756 | 6.750 | 6.750 | 44 |

Each cold operation computed 16 terrain regions. Each warm operation computed zero. All samples had zero evictions. The 32 MiB allocation gate applies to warm operations. Each 2,384-byte result is value-owned, independent of the erosion cache.

Raw samples in execution order follow. Times are nanoseconds per operation. The byte counts and allocation counts use the same order.

| Run | ns/op | B/op | allocs/op |
|---|---|---|---|
| Astra · cold | 12127657511 / 12275992551 / 12200965651 / 11690270249 / 11834776618 | 137844448 / 137844240 / 137844432 / 137844320 / 137844432 | 557 / 556 / 556 / 555 / 556 |
| Astra · warm | 93294999 / 103007887 / 92651052 / 87591406 / 89262155 | 7078602 / 7078056 / 7078067 / 7078056 / 7078056 | 44 / 44 / 44 / 44 / 44 |
| Reviewer · cold | 12547781669 / 13278746724 / 14130072848 / 17158154943 / 15070485945 | 137844320 / 137849800 / 137844208 / 137844432 / 137844208 | 555 / 565 / 554 / 556 / 554 |
| Reviewer · warm | 84324963 / 83956375 / 108756018 / 83144107 / 88929828 | 7078080 / 7078056 / 7078067 / 7078067 / 7078056 | 44 / 44 / 44 / 44 / 44 |

## Existing walk query baseline for regional planning (2026-12-13)

Linux amd64, Xeon Platinum 8573C, Go 1.26.10, `13ceae0`. From `core/`,
`GOMAXPROCS=4 go test ./pop -run '^$' -bench '^BenchmarkRoute$' -benchmem -benchtime=100x -count=5`
gave median 207,088 ns/op, 12 allocations/op for 387 points on synthetic
suburban hills. [Raw runs and terrain survey](docs/region/survey.md#baseline-checks).
Inter-settlement routes remain unmeasured.

## Rendered benchmark method

Window method (since 2026-12-02): game benchmarks render at 1600x900 in a small
(default 800x450) unfocusable window parked in the bottom-right screen corner
(`tools/bench.sh --window=full` for a 1600x900 window). Runs never capture the
mouse, take focus or raise the window (AGENTS.md); macOS does not draw a covered
window, so such runs count undrawn frames and are reported as contended. Godot
4.5.2 activates itself once when its window first appears; that is not preventable
from the project. Earlier runs used a 1600x900 always-on-top window.

## Country map

2026-12-17, Linux amd64, AMD EPYC 9V74, four-CPU quota. The host was
running tests and an isolated software renderer concurrently. These
measurements are unsuitable for a frame-rate comparison.

| Measurement | Result |
|---|---|
| Plan and encode a synthetic 128 × 128 survey, seed 7, Go 1.26.12 | 4 countries, 12 provinces, 60 sites, 28,354 JSON bytes. Three runs of 20 iterations took 87.85 / 56.36 / 17.62 ms per operation, 644–664 kB and 137–139 allocations per operation. Terrain sampling and map rendering are excluded. |
| Cold 32 km map sampling, 1024² grid, seed 42, 32-entry cache | Visiting narrower strips reduced region builds from 864 to 360. With **test erosion** (256 m grid, 1 iteration), median allocations per call fell from 35.73 to 14.88 MB across three runs. These figures exclude the caller's sample buffer. The number of distinct region keys is 324. |
| Small City 4 km, seed 7, native | One [Godot capture](docs/reports/geography.md) took 2.84 s from map request to installed layer. This includes production terrain, transport, worker rasterisation and texture upload, with no concurrent 3D streaming. |

Run in `core/` with the same four-CPU limit. The first benchmark ran at
reduced scheduling priority on the shared machine.

```bash
go test -v -run '^TestAtlasSites$' -bench '^BenchmarkAtlas$' -benchmem -benchtime=20x -count=3 ./region/geography
go test -run '^TestSampleRectRegional$' -bench '^BenchmarkSampleRectRegional$' -benchmem -benchtime=3x -count=3 ./terrain
```

## Game: leaf-cluster crowns at High, in-process against main 2b85abd's crowns (2026-12-02; details in docs/reports/veg-leafy.md Part B)

`scenario_run.gd scenario=<neighbourhood_walk|forest> preset=high ab=noveg=-veg:1/main=-crowns:1/... ab_reps=4` (`crowns_base=1`: `VegetationMeshGen.legacy = 1` reproduces 2b85abd's meshes exactly), unattended 800x450 window (render 1600x900), commit 2f28b6e. Vegetation cost new / 2b85abd (median of 12 interleaved pairs): walk x0.823 (views 40 / 140 / 260 m: 0.811 / 0.967 / 0.728; load 2.2-2.4), forest x0.593 (100 / 500 / 900 m: 0.687 / 0.654 / 0.560; load 2.2-2.5). Frame 2b85abd / new: walk 1.071, forest 1.175. Draw calls walk 3,323 vs 3,285, primitives 3.47 vs 3.22 M. Calibration runs (intermediate code): walk x0.713, forest x0.714. Texture +2.0 MiB on disk (leaf_clusters 1024 px).

## Game: clustered crowns at High, in-process against main 02bea1f's crowns (2026-12-02; details in docs/reports/veg-leafy.md)

New method: `scenario_run.gd scenario=<neighbourhood_walk|forest> preset=high ab=noveg=-veg:1/main=-crowns:1/... ab_reps=4` (walk views 40 / 140 / 260 m, forest 100 / 500 / 900 m): `-crowns` swaps every vegetation MultiMesh to main's meshes (`VegetationMeshGen.legacy` reproduces them exactly), so new and main crowns are timed on the same instances in one process, interleaved. Unattended 800x450 window (render 1600x900), commit 158f5af. Vegetation cost new / main (segment minus no-vegetation, median of 12 pairs): walk x1.016 (views 1.016 / 0.997 / 1.139; load 1.7-2.1), forest x0.997 (0.980 / 1.137 / 0.983; load 2.1-2.25). Frame main / new: walk 0.993, forest 1.000. Tiers (hidden / base): walk LOD0 0.945 vs 0.973 (main crowns), LOD1 0.853 vs 0.846; forest LOD1 0.845 vs 0.827. Draw calls walk 3,315 vs 3,281, forest 3,029 vs 3,038; primitives walk 3.24 vs 3.24 M, forest 3.17 vs 3.27 M. Startup (headless `VegetationLibrary.create_default`): first start 1.17 s (main 1.63 s), cache hit 34-38 ms (main 35-36 ms), cache file 6.7 MB (6.9 MB). Textures +2.50 MiB on disk (beech_leaves 1024 px, palm_fronds 512 px).

## Game: vegetation far trees at High, main 5a7eeb5 / branch (2026-12-02; details in docs/reports/veg-far.md)

In-process A/B (`scenario_run.gd scenario=<neighbourhood_walk|forest> preset=high ab=noveg=-veg:1 ab_reps=4`, walk viewpoints 40 / 140 / 260 m, forest 100 / 500 / 900 m), unattended 800x450 window (render 1600x900), one process per build, alternated, each started at 1-minute load < 5. Vegetation share of the frame, final code: walk branch 41.9, 42.1, 41.5 % vs main 42.3, 45.7, 42.9 % (cost vs the rest 0.72 vs 0.75); forest branch 47.1, 45.9 % vs main 48.6, 48.7 % (0.87 vs 0.95; pre-#43 47.3 %, 0.90). Impostor tier (walk): 0.985 vs 0.992. Draw calls walk 3,362 vs 3,343, forest 2,975 vs 2,933; primitives walk 3.11 vs 3.14 M, forest 3.25 vs 3.32 M. Startup (headless): mesh cache hit 235-237 ms; first start after a generator change 1.62-1.64 s (serial generation, was 0.83-0.95 s threaded). Impostor bake at load 1.2-1.9 s wall / 165-277 ms main-thread CPU, from the new cache 17-21 ms.

## Game: vegetation crowns at High, main / branch (2026-12-02; details in docs/reports/veg-crowns.md)

In-process A/B (`scenario_run.gd scenario=<walk|forest> preset=high ab=noveg=-veg:1/... ab_reps=4`, walk viewpoints 40 / 140 / 260 m, forest 100 / 500 / 900 m), unattended window, main = e573f46 in its own worktree, runs alternated, load 1.6-3.3, drawn frames in every segment. Vegetation share of the frame: walk main 45.5, 45.1, 49.0 %, branch 43.0, 43.0, 43.3, 42.5 % (cost relative to the rest 0.83 -> 0.75); forest main 46.9, 47.7 %, branch 48.7, 50.4, 49.4, 49.5 % (0.90 -> 0.98). Walk tiers main -> branch (frame with the tier hidden / base): LOD1 0.874 -> 0.908, shadows 0.928 -> 0.931, impostors 0.957 -> 0.963. Draw calls walk 2,797 -> 3,283, forest 2,562 -> 2,925; primitives walk 3.69 -> 3.27 M, forest 4.02 -> 3.20 M. Startup (`VegetationLibrary.create_default`, headless): main 212-224 ms, branch cached 232-250 ms, first start 0.94-1.08 s. Vegetation mesh data 2.0 -> 16.4 MB (estimate), cache file 8.3 MB.

## Game: ground, meadow and light under trees at High, before / after (2026-12-02; details in docs/reports/veg-ground.md)

In-process A/B (`scenario_run.gd scenario=neighbourhood_walk preset=high ab=nograss=-grass:1/noterrain=-terrain:1/noground=-grass:1,-terrain:1/noveg=-veg:1 ab_reps=4 ab_views=40,90,140,200,260`), unattended window, one process per build, alternated, load 1.5-3.4. Before = main `115c301`. Ground (grass field + terrain) = base x (1 - no-ground ratio): main 9.2 / 10.0 ms, branch 10.3 / 9.5 ms (mean 9.6 vs 9.9 ms); whole frame main 69.96 / 71.25 ms, branch 68.38 / 69.98 ms. Ratios main: no grass 0.915 / 0.916, no terrain 0.882 / 0.901, no ground 0.868 / 0.860; branch: 0.880 / 0.923, 0.906 / 0.906, 0.850 / 0.864. Draw calls median 2,270 vs 2,266, primitives 3.65 vs 3.68 M.

Walk benchmark (`tools/bench.sh neighbourhood_walk high --repeat=1`, IPC, alternated, load 2.1-2.8): main 17.9 (bimodal: p50 34.5 ms, p99 438 ms) / 14.5 FPS, branch 13.3 / 14.8 FPS; clean pair 14.5 vs 14.8 FPS (avg 69.1 vs 67.5 ms, p95 85.0 vs 95.2 ms). Texture memory 228.5 -> 238.6 MB (ground assets 6.0 MiB DXT + canopy raster 4 MiB). Ground-cover instances at High (meadow view, final code): 23,162 / 3,687 / 3,584 scattered per density band, 15,347 / 1,663 / 2,255 drawn.

## Game: vegetation at High, before / after scanned foliage (2026-12-02; details in docs/reports/veg-realism-1.md)

Same machine and method as below, but the CPU was shared with another agent (1-minute load 3-42) and the GPU with the desktop; ratios inside one process are the trustworthy numbers.
In-process A/B (`scenario_run.gd ... ab=noveg=-veg:1 ab_reps=4`, walk viewpoints 40 / 140 / 260 m), vegetation share of the frame = 1 - hidden / base: before (`5e794a6`) 51-65 %, median 54 % (7 runs); after 44-54 %, median 49 % (5 runs); every interleaved before/after pair cheaper after; vegetation cost relative to the rest of the frame 1.15 -> 0.97 (median), in ms inside a run 41 -> 28 ms (median).
`tools/bench.sh neighbourhood_walk high --repeat=1`, interleaved: before 14.0 / 15.6 FPS (frame avg 71.4 / 64.0 ms, draw calls 4,447 / 4,408), after 19.3 / 17.3 FPS (51.8 / 58.0 ms, 2,336 / 2,354 draw calls; the last run contended at its end). Primitives 3.6 M -> 3.8 M.
Triangles LOD0 / LOD1: oak 1,128 / 294 -> 4,500 / 1,080; spruce 712 / 130 -> 4,724 / 992; pine (was the spruce mesh) 3,340 / 544; birch 1,128 / 294 -> 3,240 / 820; hazel 212 / 84 -> 624 / 204; crown shadow hulls 96-104. Species generation (headless, `VegetationLibrary.create_default`): first call 1,067 -> 638 ms, warm 11 -> 72-78 ms (workers). Vegetation textures 4.4 -> 13.2 MB GPU memory. Forest scenario: not measured (window occluded during the attempts).

## Game: walk through the suburb at Low / Medium / High, quiet CPU (2026-12-01 evening; details in docs/reports/perf-high-preset.md)

MacBook Air M2 (`Mac14,2`, fanless, 10-core GPU), Godot 4.5.2 Metal Forward+, window 1600x900 (no hiDPI; 3D at 1600x900 x render scale: High 0.85 MetalFX, Medium 0.80 MetalFX, Low 0.67 FSR 1), vsync off. Only agent on the machine: 1-minute load 2.2-4.3 in every run; the owner's desktop shared the GPU (run-to-run spread up to 2x).
`tools/bench.sh neighbourhood_walk <preset>`: the GetRoute walk (2,263 m walkway loop around the settlement centre of suburb seed 7, 5.5 m/s, eye height, position = f(time)), rendered residents (15-16 active), props (82), vegetation, grass, interiors; 10 s warm-up + 30 s window; only drawn frames counted (0-1 undrawn iterations per run). Before = main `c477e5d` with the same bench script; after = `perf/high-preset`; runs interleaved before/after.

| preset | transport | build | FPS (runs) | frame avg / p50 / p95 / p99 / max ms | main-thread process phase avg / p99 / max ms | draw phase (incl. GPU wait) avg ms |
|---|---|---|---|---|---|---|
| High | IPC | before | 13.2, 13.7 | 75.6 / 77.9 / 91.5 / 99.4 / 103 ; 72.9 / 74.0 / 94.0 / 103.7 / 111 | 4.6 / 78.7 / 81.9 ; 4.5 / 73.3 / 80.3 | 69.1 ; 66.5 |
| High | IPC | after | 15.8, 13.6 | 63.3 / 64.6 / 88.3 / 93.0 / 96 ; 73.5 / 71.2 / 90.1 / 94.0 / 99 | 2.5 / 9.2 / 14.2 ; 3.7 / 12.3 / 14.5 | 59.1 ; 66.7 |
| High | native | before / after | 14.8 / 13.5 | 67.7 / 63.7 / 108.4 / 117.1 / 126 vs 74.1 / 74.2 / 83.7 / 88.9 / 93 | 3.8 / 61.8 / 71.2 vs 3.0 / 12.7 / 18.3 | 62.2 vs 69.1 |
| Medium | IPC | before | 8.3, 19.4 | 119.8 / 113.4 / 168.2 / 194.6 / 211 ; 51.6 / 51.6 / 73.7 / 77.4 / 89 | 8.4 / 110 / 189 ; 2.7 / 11.3 / 75.3 | 108.2 ; 47.5 |
| Medium | IPC | after | 18.2, 22.9 | 55.1 / 52.9 / 74.5 / 88.3 / 93 ; 43.6 / 41.3 / 66.0 / 71.7 / 73 | 2.2 / 8.2 / 11.0 ; 2.0 / 7.5 / 14.1 | 51.3 ; 40.3 |
| Low | IPC | before | 102.9, 54.2 | 9.7 / 9.5 / 13.3 / 15.0 / 30 ; 18.4 / 17.3 / 32.3 / 36.0 / 43 | 1.0 / 3.7 / 9.9 ; 1.4 / 5.4 / 23.7 | 8.4 ; 16.5 |
| Low | IPC | after | 98.5, 79.8 | 10.2 / 9.5 / 15.8 / 20.4 / 31 ; 12.5 / 11.0 / 23.3 / 29.2 / 32 | 1.0 / 3.4 / 7.5 ; 1.1 / 4.0 / 6.7 | 8.7 ; 11.0 |
| Low | native | before / after | 72.8 / 52.9 | 13.7 / 10.4 / 32.3 / 42.3 / 45 vs 18.9 / 17.8 / 29.7 / 33.8 / 39 | 1.1 / 4.6 / 14.9 vs 1.3 / 4.5 / 9.4 | 12.2 vs 16.9 |

**60 FPS at High: FAIL** (13-16 FPS, GPU-bound: draw phase 59-69 ms of a 63-74 ms frame; main-thread CPU work ~9-11 ms). The fixes removed the main-thread stalls (process p99 62-79 -> 9-13 ms at High: a GPU readback in the lit-window update and grass tiles on the main thread); averages differ only by GPU-state noise. Low averages 53-103 FPS. Draw calls / primitives: Low ~910 / 0.84 M, Medium ~2,730 / 2.2 M, High ~4,480 / 3.7 M.

GPU cost at High by in-process interleaved A/B (fixed viewpoints, 3 rounds; ratio = frame with the change / base): vegetation hidden 0.45-0.49, its shadows off 0.69-0.75, LOD1 trees hidden 0.73-0.77; sun shadows off 0.53-0.59; shadow filter 3 -> 1 0.84; atlas 4096 -> 2048 0.85; render scale 0.5 0.67-0.73; SSR / SSIL / SSAO / volumetric fog each 0.90-0.92, all post 0.79; vegetation hidden + all post off 0.30. Buildings, interiors, people, terrain, sky: within noise.

Headless guard (`test_sim_frametime` walk, High, both transports, load 3.5-3.8): world main-thread work avg 0.9-1.1 ms, p99 2.2-2.8 ms; people p99 0.85-0.95 ms.

The windowed figures in the sections below ("Game: people", "Benchmark scenarios") were taken on a loaded or shared machine and before undrawn iterations were excluded; they stay as recorded.

## Go core: wave 3 (2026-12-01; details and every run in docs/reports/core-wave3.md)

Machine shared with other agents throughout; before/after measured
alternating; load average per row.

| measurement (`cd core`) | before | after | load |
|---|---|---|---|
| `go test ./stream -run '^$' -bench IdleViewerUpdates -benchtime 1500x`: idle worker wakeups per viewer update (7 workers) | 6.85 | 0.14 | 4-10 |
| same: CPU per update above the pause-only floor | 42-48 us | 20-39 us | 4-10 (floor varied 17-38 us) |
| `go test ./wiring -run '^$' -bench 'FlythroughCoreCPU/speed=0.5' -benchtime 600x` (real engine, 60 Hz, no generation needed): CPU per frame | 80-138 us | 63-114 us | 4-10 |
| `go test ./wiring -run '^$' -bench VegetationStreaming -benchtime 1x` (one suburb fly-through lap, 1,083 generations): vegetation CPU per generated chunk, interleaved minima of 6 | 1977 us | 526 us (cache hit ratio 0.76) | 6-7 |
| `go test ./veg -run '^$' -bench 'ChunkForest$\|ChunkCustom$' -benchtime 300x` (cold placement), interleaved minima of 6 | 2.00 / 1.95 ms | 1.89 / 1.82 ms | 6-7 |
| `go test ./veg -run '^$' -bench Cached -benchtime 1000x`: forest chunk served from the placement cache, LOD 0 / LOD 1 | - | 2.3-4.1 / 1.2-1.9 us | 7-10 |
| `go test ./pop -run '^$' -bench Route -benchtime 200x`: route across the suburb (387 points) | - | 0.19 ms | 23 |
| `go test ./settle -run '^$' -bench HouseStructureSolve -benchtime 20x` (ceilings and roofs in sections, gen 4) | 233-250 us | 314 us (one run 1.38 ms) | 37-44 |
| `ULTRAREAL_PERSIST_SOAK=60 go test ./wiring -run 'TestPersistenceSoak$'`: kill / reload cycles | - | 60 cycles in 70.7 s, all PASS | 7-14 |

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

## Benchmark scenarios on the real core (2026-12-01, Apple M2 8-core / 10-core GPU, 24 GB, macOS 26, Godot 4.5.2 Metal Forward+, window 1600x900, vsync off, IPC and native transports, load 2.4-12; details in docs/reports/bench-scenarios.md)

`tools/bench.sh all all --transport=both --repeat=2 --warmup=8 --measure=20 --wait-quiet=120 --redo-contended`
(the game scene on the real core, seed 7, scripted paths; one Godot process per run; per-run JSON in
`docs/benchmarks/runs/`, full generated table in `docs/benchmarks/README.md`). 6 scenarios x 4 presets x 2 transports
x 2 runs = 96 runs, all completed. **Every run counted below had a 1-minute load average <= 12 at the start and end of its window**
(range 2.4-12.0). Runs above 12 were flagged contended and rerun: the first two passes ran at load 30-240 and are
not published. Code under test: main `69fceba` (only bench scripts differ).
Window: 8 s warm-up + 20 s measurement. It was shortened from 35 s so the full matrix fit into the quiet periods.

Medians of 4 runs (2 IPC + 2 native) unless split. 1% low = 1000 / p99 frame time. Budget use = average main-thread
stage time / per-frame budget (`mesh_budget_ms`: Low 2, Medium 3, High 4, Ultra 5 ms). Core RSS is the IPC child; with native
the core is inside the Godot process.

| scenario | preset | avg FPS ipc / native (min-max of 4) | 1% low ipc / native | p99 ms ipc / native | chunks/s | drain / apply budget use | core heap MB | core RSS MB | Godot RSS MB | GC pauses in window | VRAM MB | draw calls | load |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| suburb_flythrough | Low | 83 / 82 (55-109) | 42 / 34 | 24 / 30 | 17 | 4% / 13% | 23 | 43 | 343 | 0-2 | 163 | 509 | 3.2-7.9 |
| suburb_flythrough | Medium | 35 / 30 (26-45) | 17 / 19 | 58 / 52 | 26 | 5% / 40% | 25 | 47 | 438 | 0-2 | 323 | 2014 | 3.1-6.3 |
| suburb_flythrough | High | 17 / 16 (16-17) | 12 / 11 | 87 / 91 | 26 | 5% / 62% | 27 | 45 | 447 | 0-2 | 403 | 3446 | 3.1-5.7 |
| suburb_flythrough | Ultra | 9 / 9 (9-10) | 7 / 7 | 143 / 138 | 26 | 8% / 105% | 24 | 40 | 448 | 0-2 | 563 | 3976 | 2.4-12.0 |
| neighbourhood_walk | Low | 105 / 101 (62-141) | 50 / 45 | 21 / 22 | 3 | 2% / 4% | 20 | 38 | 331 | 0-2 | 167 | 747 | 2.6-11.3 |
| neighbourhood_walk | Medium | 77 / 133 (27-137) | 26 / 42 | 42 / 25 | 3 | 2% / 2% | 23 | 42 | 407 | 0 | 325 | 2331 | 4.6-10.4 |
| neighbourhood_walk | High | 72 / 32 (20-85) | 25 / 17 | 44 / 58 | 4 | 1% / 8% | 25 | 42 | 444 | 0 | 404 | 4027 | 6.0-9.6 |
| neighbourhood_walk | Ultra | 111 / 53 (12-145) | 70 / 12 | 36 / 88 | 1 | 1% / 1% | 25 | 30 | 421 | 0-2 | 571 | 5606 | 3.6-5.9 |
| forest | Low | 98 / 96 (58-136) | 39 / 35 | 27 / 29 | 13 | 3% / 9% | 37 | 64 | 337 | 0-2 | 169 | 691 | 2.7-5.0 |
| forest | Medium | 53 / 57 (27-88) | 23 / 25 | 46 / 44 | 24 | 4% / 23% | 49 | 59 | 388 | 0 | 312 | 2703 | 2.7-9.0 |
| forest | High | 22 / 33 (21-45) | 12 / 16 | 85 / 69 | 38 | 5% / 36% | 38 | 64 | 483 | 2-4 | 396 | 4276 | 5.1-11.1 |
| forest | Ultra | 10 / 11 (9-12) | 9 / 9 | 117 / 114 | 36 | 9% / 99% | 31 | 73 | 483 | 2-4 | 571 | 3650 | 4.4-10.7 |
| destruction_stress | Low | 101 / 110 (59-143) | 61 / 55 | 18 / 20 | 3 | 9% / 3% | 21 | 45 | 335 | 2 | 162 | 809 | 4.4-10.2 |
| destruction_stress | Medium | 87 / 101 (56-130) | 27 / 26 | 38 / 52 | 3 | 11% / 3% | 25 | 29 | 400 | 0-2 | 326 | 2715 | 4.0-11.8 |
| destruction_stress | High | 67 / 78 (15-126) | 17 / 27 | 69 / 41 | 4 | 18% / 5% | 25 | 43 | 467 | 0-2 | 405 | 4207 | 3.9-10.7 |
| destruction_stress | Ultra | 11 / 33 (8-54) | 7 / 7 | 208 / 153 | 3 | 64% / 10% | 25 | 40 | 434 | 0-2 | 572 | 5376 | 4.5-8.0 |
| weather_night | Low | 104 / 106 (72-138) | 46 / 49 | 22 / 21 | 10 | 2% / 8% | 23 | 34 | 321 | 0-2 | 165 | 914 | 4.2-10.0 |
| weather_night | Medium | 72 / 67 (32-112) | 28 / 27 | 36 / 37 | 12 | 2% / 13% | 24 | 34 | 423 | 0 | 314 | 2501 | 3.7-7.6 |
| weather_night | High | 19 / 17 (16-19) | 12 / 13 | 84 / 75 | 12 | 4% / 39% | 23 | 44 | 466 | 0-2 | 405 | 3630 | 3.5-11.7 |
| weather_night | Ultra | 20 / 11 (7-31) | 9 / 4 | 119 / 378 | 10 | 4% / 54% | 25 | 44 | 460 | 0 | 567 | 3363 | 4.4-9.6 |
| unbounded_flythrough | Low | 71 / 81 (65-82) | 36 / 46 | 28 / 22 | 58 | 9% / 23% | 36 | 67 | 410 | 2 | 167 | 139 | 5.0-11.1 |
| unbounded_flythrough | Medium | 64 / 48 (47-77) | 34 / 26 | 30 / 38 | 114 | 13% / 45% | 39 | 74 | 449 | 6 | 333 | 562 | 4.7-9.6 |
| unbounded_flythrough | High | 31 / 40 (30-49) | 15 / 22 | 69 / 49 | 223 | 20% / 83% | 42 | 83 | 507 | 4-6 | 421 | 890 | 6.1-11.3 |
| unbounded_flythrough | Ultra | 26 / 21 (20-30) | 13 / 9 | 81 / 113 | 262 | 26% / 115% | 47 | 77 | 535 | 4-6 | 591 | 652 | 5.3-10.5 |

How to read this: even below load 12, runs of the same cell vary by up to 2x (the min-max column). The machine was shared:
other agents ran windowed Godot sessions and Go test suites, and load average does not measure GPU contention. Treat
single cells as +/-50 %. The GPU-bound ordering is consistent: Low runs about 70-110 FPS, Medium 30-130, High 16-80,
Ultra 9-33 excluding the walk (Ultra renders natively with TAA, render scale 1.0). Destruction has an unstable median (2x between runs).
`neighbourhood_walk` is **not reproducible**: its route depends on which streetlights were loaded, and in about half of the
runs the walker got stuck against a house or fence within ~10-20 m and faced a wall, which inflates FPS. See the report.
IPC vs native shows no consistent difference at this noise level. GC: at most 6 pauses per 20 s window, every window under 6.1 ms in total.
People are simulated in the core (12-17 active near the spawn, NpcBatch at 5 Hz) but **not rendered** (no NPC rendering on main).

Go-side, same day, load 4-5 (quiet): `cd core && go test ./sim -run '^$' -bench EngineChunks -benchtime 4x`:
1907 / 3771 / 7328 / 8539 chunks/s with 1 / 2 / 4 / 7 workers (535-787 cpu-us/chunk, ~1515 allocs/op).
`./wiring -bench ChunkGen -benchtime 10x`: chunk with settlement 4.23 ms (detail 0, 127 KB frame, 97 allocs) / 4.52 ms (detail 1, 20 allocs).
`./terrain -bench Tile -benchtime 20x`: LOD 0-3 0.93 / 0.29 / 0.096 / 0.034 ms, 0 allocs.
`./proto -bench . -benchtime 2000x`: ChunkData LOD 0 encode 20.6 us (0 allocs), decode 13.3 us. `./pop -bench Tick -benchtime 200x`:
50 / 200 / 1000 active people 16.9 / 44.3 / 148 us per tick, 0 allocs. (A run of the same set at load 22-47 was 1.5-5.7x slower. It is not used.)

Core CPU profile (`tools/bench.sh suburb_flythrough low --pprof`, 30 s CPU + heap, load 3.3-3.8, IPC, 109 FPS):
the core used 2.65 s of CPU in 30 s (8.8 % of one core). 67 % of samples were chunk generation (stream worker -> sim generate):
vegetation `veg.AppendChunk`/`place` 42 %, terrain `GenerateTile` 24 % (`sampleWith`/fbm noise, region interpolation),
settlement grading `ModifyGrid` 4 %. About 31 % was Go scheduler wake/park overhead (`pthread_cond_signal` 14 %, `usleep`
14 %, `kevent`): the 7-worker pool is mostly idle at 16 chunks/s. Encoding and IPC writes were < 5 %. **GC impact ~0**:
no `gcBgMarkWorker` sample (< 0.4 % of core CPU), 1 GC cycle / 2 pauses / 0.08 ms in the 35 s window, live heap 22-29 MB.
Heap in use was led by erosion regions (`terrain.computeRegion`, 3.6 MB), settlement emitters and veg candidates. Allocation was led by
`terrain.newEroder` (once per 2 km region).
