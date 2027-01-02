# Benchmarks

Reference machine: Apple M2 (8 cores: 4P+4E, 10-core GPU), 24 GB RAM, Metal, macOS 26, 2560×1664 display; a MacBook Air (`Mac14,2`, fanless: sustained GPU load can throttle).
This is a laptop SoC, not the eventual "reference desktop"; desktop numbers are UNVERIFIED until run on one.

Numbers are added only from executed runs, with the command that produced them.

## Performance gate (`tools/perf_gate.sh`)

Floors in `tools/perf_gate.json` (TASKS tier 1 #4): Medium 60 FPS average and p95 <= 20 ms, Low 60 FPS, High 30 FPS, on `neighbourhood_walk` and `forest`; value = median over at least 2 uncontended runs of 3. Exit 0 PASS, 1 FAIL, 3 UNVERIFIED.

2026-12-26 · `c41b039` · M2 · `tools/perf_gate.sh --keep --wait-quiet=120` · IPC: **UNVERIFIED** (exit 3). 17 of 18 runs were contended: load 8-163 from another agent's core process and desktop apps. The only uncontended run, Medium `neighbourhood_walk` c, measured 27.9 FPS with p95 44.3 ms (load 11 to 8), far below the Medium floor. The contended medians are indicative only. Medium walk/forest ran at 28/25 FPS, Low walk/forest at 60/50 FPS, and High walk/forest at 22/18 FPS. A quiet rerun is expected to FAIL Medium and High.

2026-12-27 · `d40d444` (`main` at `66a7966`) · M2 · `tools/perf_gate.sh --keep --wait-quiet=120` · IPC: **FAIL** (exit 1). First quiet run: 17 of 18 runs completed, none contended (1-minute load 1.7-7.7, no covered window), 10 s warm-up and 35 s measured per run.

| Scenario | Preset | Floor | Median of quiet runs | Runs (average FPS) | Result |
|---|---|---|---|---|---|
| `neighbourhood_walk` | Low | 60 FPS | 106.8 FPS, p95 11.9 ms | 107.4, 106.8, 106.8 | PASS |
| `forest` | Low | 60 FPS | 93.4 FPS, p95 14.8 ms | 110.2, crashed, 76.5 | FAIL (one run crashed) |
| `neighbourhood_walk` | Medium | 60 FPS, p95 <= 20 ms | 38.7 FPS, p95 29.9 ms | 38.7, 39.2, 34.4 | FAIL |
| `forest` | Medium | 60 FPS, p95 <= 20 ms | 32.3 FPS, p95 36.2 ms | 32.3, 32.1, 33.7 | FAIL |
| `neighbourhood_walk` | High | 30 FPS | 22.2 FPS, p95 49.2 ms | 22.5, 22.2, 21.9 | FAIL |
| `forest` | High | 30 FPS | 15.0 FPS, p95 85.2 ms | 15.4, 15.0, 14.8 | FAIL |

Medium, the default preset, runs at 54-64 % of its 60 FPS floor and High at 50-74 % of its 30 FPS floor. Both Low runs that completed in the forest are above the floor, but they differ by 34 FPS. The crashed run (`forest` Low b, exit 134) died with signal 11 during start-up, in `SimProto.decode` under `SimClient._decode_task` on a worker thread, after "Caller thread can't call this function in this node (/root)". Neither file is changed by the gate's PR; the cause is UNVERIFIED and the crash did not recur in the other 17 starts.

## Complete walk intervals

2026-12-26 on Linux x86-64 (EPYC 9V74 VM, four CPUs of quota), Godot 4.5.2 headless, native bridge, a13d1a4. Run the following pair five times in sequence after building the core and importing the game. Both commands wait for the first frame ending at or beyond 60 s. Each rejects a wall frame over 100 ms even if the host was busy, and requires scheduler samples bracketing the maximum.

```sh
python3 tools/trace_walk_linux.py --minute --crowd
python3 tools/trace_walk_linux.py --minute
```

Only 8/10 passed the strict wall check across 86,012 measured frames. Times are milliseconds. Crowd counts are the minimum submitted per measured frame in the 128-person stress test. It reverses every 240 frames after walking across a fixed grid. The short 50-person control and first 61 warm-up frames are excluded. Laptop counts are peak visible residents on the streamed suburb route at 5.5 m/s. The two workloads are separate.

| Run | Frames | Residents | Longest frame | People on that frame | Peak people | Widest sample gap at longest frame |
|---|---:|---:|---:|---:|---:|---:|
| Crowd 1 | 8,543 | 128 | 73.995 | 67.542 | 67.542 | 51.501 |
| Laptop 1 | 8,691 | 37 | 29.126 | 26.872 | 26.872 | 3.897 |
| Crowd 2 | 8,521 | 128 | 93.563 | 72.481 | 72.481 | 32.195 |
| Laptop 2 | 8,651 | 37 | 95.784 | 59.699 | 59.699 | 4.506 |
| Crowd 3 | 8,571 | 128 | 79.555 | 62.349 | 64.271 | 23.123 |
| Laptop 3 | 8,652 | 37 | 231.238 | 1.292 | 16.019 | 3.598 |
| Crowd 4 | 8,462 | 128 | 58.666 | 48.828 | 48.828 | 15.741 |
| Laptop 4 | 8,661 | 37 | 110.083 | 0.333 | 10.923 | 3.049 |
| Crowd 5 | 8,577 | 128 | 74.293 | 61.566 | 61.566 | 22.593 |
| Laptop 5 | 8,683 | 37 | 43.039 | 0.938 | 33.882 | 2.465 |

On e91668d, ten earlier 60 s Laptop runs with `ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` logged 86,812 frames and 37 visible at peak. Walk 9 frame 4168 took 87.831 ms, including 1.196 ms in world systems and 80.684 ms after the physics callbacks. The sampler missed 67.858 ms and reported 80 ms of CPU steal in the surrounding 88.76 ms window. Steal is a virtual CPU counter with coarse accounting. It cannot establish which thread lost time. The old test discarded the interval crossing the deadline, so those runs are excluded from the table.

Laptop 3, frame 2218, spent 199.246 ms in the vegetation callback. In a 234.03 ms sample window the main thread stayed on CPU 2, with 103 runnable observations, zero runnable wait, zero quota throttles and 220 ms of CPU steal. Laptop 4 also stayed on CPU 2. Frame 6855 lasted 110.083 ms and included just 1.891 ms of world work, similar to the historical pause. The previous signal handler's test bookkeeping accounted for 85.412 ms in this interval. Its 112.42 ms sample window recorded 120 ms of steal, an example of delayed accounting. Neither event can be waived or charged to the crowd.

The follow-up reuses each chunk's viewer distance for both collision and detail, skips idle collection and reports the viewer and collection time on the peak vegetation frame. On a fixed 10×10 grid of empty chunks from (−5,−5) through (4,4), alternate viewer X 31.99 and 32.01 at Z 32 without yielding to workers. Ten batches of 400 crossings per process after one warm-up batch, three processes per revision, order ABBAAB. Median of batch medians fell from 139.22 to 90.13 µs per crossing. Each ended with five bodies and 100 pending builds. The test isolates range checks. It does not measure mesh construction.

One follow-up Laptop minute passed over 8,685 frames with 37 visible at peak. The maximum was 47.320 ms, vegetation p99 0.179 ms. The vegetation peak of 5.054 ms included 5.036 ms collecting jobs. One 128-person minute passed over 8,542 frames, with a maximum of 85.906 ms and mean people cost 4.37 ms. Both earlier failures remain in the table.

[Five-metre tree control](docs/screenshots/realism/tree-line-control.png) on software Vulkan. Replay `res://devtools/people_five_metres.gd -- <out_dir> residents Laptop trees` using the [fixed capture settings](docs/reports/resident-portraits.md#reproduce). With the same capture script on a13d1a4 and 99b5c7c, both 1600×900 PNGs were byte-identical, so one is stored. Each run registered six plants across two chunks and ended with two collision bodies and no pending builds, 31 draws and 226,138 primitives. This staged scene checks preservation only. The dark canopy and stiff front-facing walker remain conspicuous.

The historical 255.7 ms pause did not recur. Its cause is still unknown. These measurements say nothing about GPU frame rate or physical Macs. The strict minute check is opt-in. The separate CI stall limit is unchanged.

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

## Stationary crowd after a glance · 2026-12-30

[Matched frames, methodology and Linux traces](docs/reports/crowd-eye-bounce.md#when-a-conversation-ends), 93b379c to c821766. On a shared Linux EPYC VM two launches saved 40.75 and 40.50 µs per group of 128 idle residents and 43.00 and 42.50 µs per group at work. Only the stationary cases held up across both orders. Godot 4.5.2, `tools/test_godot.sh 'test_people:'` with 128 residents averaged 10.98 ms and peaked at 57.81 ms. A separate `python3 tools/trace_walk_linux.py` walk failed the Laptop p99 limit at 12.45 ms. No M2 or Neo measurement.

## Eye contrast during a glance · 2026-12-30

[Controlled poses, street and motion](docs/reports/crowd-eye-bounce.md), 45bc5e2 to 6f44ff6. Godot 4.5.2 Linux llvmpipe on two CPUs, 128 people, 1600 × 900. The isolated pan median for draw plus readback was 1,323 → 1,302 ms Laptop and 1,695 → 1,621 ms Medium. Reversing order changed the sign on each preset. No change to the draw or geometry counts. The unchanged mesh builder varied from 49 to 66 ms per person. No Mac measurements.

## Receding hair and seated poses · 2026-12-30

[Five-metre captures and timing details](docs/reports/crowd-nape-shadow.md), db5b067 to 20d2344. In 420 alternating Linux pairs the seated median moved from 43.50 to 40.93 µs per update. Walking showed no clear gain. With all 128 people, median forced draw plus readback shifted from 1,188 to 1,039 ms on Laptop and 1,510 to 1,559 ms on Medium. Godot 4.5.2, 1600 × 900, Linux Vulkan llvmpipe. Draw and primitive counts stayed fixed. Both Medium pairs were slower. No Apple GPU tested.

## Exposed scalps at five metres · 2026-12-30

[Walking, turning and full-crowd draws](docs/reports/crowd-crown-ripple.md), c3bb71f to 24d9787. Linux x86-64, Godot 4.5.2 llvmpipe, 1600 × 900. All 128 people retained. Pooled draw plus readback medians fell 5.1% on Laptop and rose 0.24% on Medium. The first revised Medium run peaked at 9,434 ms, the repeat at 1,848 ms.

## Silver beards at five metres · 2026-12-30

[Matched captures, collision scans and full-crowd draws](docs/reports/crowd-silver-beard.md), ba5602d to d977123. Linux x86-64, Godot 4.5.2 llvmpipe, 1600 × 900. Five detailed people and 123 shared, 35 and 45 draws. Pooled forced draw plus readback medians rose 6.6% on Laptop and fell 10.5% on Medium. With 128 visible and 19 in range, median paired collision tick cost fell 33.8%. With 128 moving bodies it rose 2.1%.

## Light under the chin · 2026-12-30

[Five-metre jaw, motion and Linux timings](docs/reports/crowd-throat-contour.md), d3eebe4 to e5403ce. Godot 4.5.2 software Vulkan at 1600 × 900. Five detailed people and 123 shared. Forced draw with readback took a median 1,245 → 1,388 ms on Laptop and 1,718 → 1,714 ms on Medium, with 35 and 45 draws unchanged. The first revised runs had stalls up to 13.73 s. A second warmed Laptop comparison went the other way at 1,245 → 1,053 ms. No hardware speed claim.

## Blinks on a turn · 2026-12-30

[Five-metre pulse and Linux timings](docs/reports/crowd-closing-lids.md), a584ecc to cf1e045. Godot 4.5.2 software Vulkan at 1600 × 900, five detailed plus 123 shared. Median forced draw with readback was 1,100 → 1,119 ms on Laptop and 1,359 → 1,376 ms on Medium. Draw counts stayed at 35 and 45. First revised runs stalled up to 14.7 s. Reversed runs stayed below 1.84 s. Five headless turns took 256 → 252.5 µs per tick.

## Tied hair and clothing · 2026-12-30

[Five-metre nod, walk and timing evidence](docs/reports/crowd-tail-motion.md), 46362cc to 00493cc. Linux Godot 4.5.2 software Vulkan at 1600 × 900. Five tied rigs plus 123 shared walkers. The median of four five-person walking pose medians held at about 278 µs. Two reversed draw and readback runs per revision gave Laptop 1,211 → 1,015 ms and Medium 1,434 → 1,494 ms, with 35 and 45 draws unchanged. Two High IPC timing failures and one native failure remain in the report. The historical 255.7 ms frame remains unexplained.

## Tied and silver hair · 2026-12-30

[Five-metre street and profile checks](docs/reports/crowd-combed-hair.md), 3b08660 to 2b75c88. Godot 4.5.2 on Linux x86-64 with software Vulkan (llvmpipe). Repeat the [two draw orders](#sparse-roots--2026-12-29), 1600 × 900, 5 detailed and 123 shared residents. Ten forced draws with image readback after four warmups per process, two processes per preset and revision.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 982.4 (858–1,278) | 1,056.1 (882–1,376) | 35 | 956,922 |
| Medium, 0.80 FSR2 | 1,375.1 (1,157–1,784) | 1,350.6 (1,156–1,702) | 45 | 1,461,718 |

The final Laptop median rose 7.5%, slower in both orders. Medium fell 1.8%, with opposite results by order. The earlier 85bd4f3 run on the same five detailed looks gave −4.1% and −1.3%. Over 30 builds the final median per person rose from 32.99 to 34.70 ms even though the mesh builder was unchanged. The five bodies totalled 33,928 vertices and 199,728 indices in both builds. These readbacks include software rendering and host noise. No reliable speedup or Apple GPU timing follows from these runs.

## Brows and moving eyes · 2026-12-30

[Five-metre turn, blink and pan](docs/reports/crowd-orbital-light.md), 1e809ee to 6354d6d. Repeat the [two draw orders](#sparse-roots--2026-12-29) on Godot 4.5.2, Linux x86-64 EPYC 9V74 VM, four CPUs of quota, Vulkan llvmpipe with two rendering threads. Keep five near and 123 shared figures. Each median includes 20 forced draws with readback at 1600 × 900, ten after four warmups per order. These are software timings. No hardware GPU or Mac was available.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,092.8 (962–1,558) | 1,166.9 (955–12,661) | 35 | 956,922 |
| Medium, 0.80 FSR2 | 1,333.5 (1,223–1,811) | 1,417.1 (1,215–6,845) | 45 | 1,461,718 |

Medians rose 6.8% and 6.3% respectively. On the first run of the revised shader, Laptop draw 4 coincided with the specialisation counter rising from 10 to 11. Draw 6 on both presets also took multiple seconds with the counter unchanged at 11. The reverse order repeated the same counter changes but peaked at 1,303 and 1,575 ms on the revision. This pattern suggests a first-use cost. The counters alone cannot establish where that time went. Laptop warmup draw 0 took 35.80 s on first use.

Earlier trials varied widely. The brow change alone measured −7.1% Laptop and +13.1% Medium, with maxima of 10,465 and 7,926 ms. The darker pupil trial measured +5.8% and +6.5% with maxima of 12,158 and 7,870 ms. All outliers count. The two shader changes leave CPU mesh generation unchanged. The initial 30 batches per build took 35.04 and 32.06 ms at the median for the same 33,928 vertices and 199,728 indices.

The first shader trial kept all 128 in the separate CPU stress run but failed the additional 100 ms frame ceiling. `python3 -B tools/trace_walk_linux.py --minute --crowd` recorded 7,487 frames at 128, averaging 6.04 ms per people update. At the worst **131.31 ms** frame, people rendering preparation used 52.19 ms and four physics ticks took 51.71 ms combined. The slowest tick sent 128 transforms in 5.89 ms of its 39.49 ms. The other three reused all 384 targets. The peak people update of 80.59 ms occurred in another frame.

The native Laptop `--minute` walk also failed at **133.50 ms** with up to 37 people. Frame 8,282 spent 69.54 ms on buildings, including 35.52 ms on passages, and 20.64 ms on people. The sampling window recorded 80 ms of virtual CPU steal, 7.49 ms queued, and a 58.87 ms gap between samples. These intervals can overlap and kernel accounting can lag. A concurrent short fixed-work loop on CPU 4 also saw scheduling gaps. Both underlying Godot tests passed. These separate traces do not establish the cause of the earlier 255.67 ms hitch.

A separate gait experiment preserved 36,000 poses and 30,720 pivot cases. It skipped some interpolation and trigonometry. In three runs of five workloads with 1,800 batches of five residents, 10 of 15 p95s rose. Left it out.

## Head pitch and nape · 2026-12-30

[Matched game views and measurements](docs/reports/crowd-neck-profile.md), 4fb3e6c to fc04a2c. Repeat the [same two draw orders and mesh builds](#sparse-roots--2026-12-29) with five detailed figures and 123 shared, Godot 4.5.2 on Linux x86-64, EPYC 9V74 VM, four CPUs of quota, llvmpipe Vulkan. Each median covers 20 forced draws with readback at 1600 × 900.


| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,118.2 (903–1,541) | 1,182.0 (993–1,550) | 35 | 956,922 |
| Medium, 0.80 FSR2 | 1,525.8 (1,291–1,762) | 1,488.0 (1,398–1,956) | 45 | 1,461,718 |

Laptop rose 5.7% overall. In the first order it moved from 1,246.2 to 1,226.5 ms, in the opposite order from 1,009.6 to 1,152.5 ms. Medium fell 2.5% overall. Building a detailed body moved from 37.98 ms (31.98–105.94) to 39.64 ms (31.14–93.69) over 30 batches, still 33,928 vertices and 199,728 indices for all five. The cut adds work during mesh generation. These noisy software results cannot predict frame rates on M2 or MacBook Neo.

Both [minute checks](#complete-walk-intervals) passed with `GOMAXPROCS=2 taskset -c 0-3`. The native Laptop walk had 8,629 frames, 37 visible at peak, 11.62 ms p99 wall and 67.85 ms maximum. The stress run kept all 128 submitted over 8,023 frames. Its 92.19 ms maximum included 88.05 ms in people, with 53.05 ms in the drive stage for shared resident 29 and just 0.067 ms posing that resident.

In the last 2.3 ms sample interval overlapping that drive, the VM reported 50 ms of steal time on CPU 2. The main thread was runnable in 22 samples. A separate probe pinned to CPU 4 summed squares of 0–1,099 in Python, sleeping 4 ms between trials. The twelve trials inside the drive took a median 0.096 ms of thread CPU against 0.105 ms over the run. Delayed per-CPU accounting and the timing on CPU 4 are consistent with a pause local to a virtual CPU, but do not prove one. All delays count. The earlier 129.07 ms crowd failure and the 255.67 ms hitch remain unexplained.

## Standing foot placement · 2026-12-30

On the same Linux VM as the [sparse roots captures](#sparse-roots--2026-12-29), compare ecfdae6 and f6040f6 headless. Alternate the first version each tick for the five residents in the age fixture, 60 warm ticks and 1,200 measured at 60 Hz. Test each of six activities, a mixed sequence and turning conversationally. In the last two cases vary slope height and support, reverse yaw every 120 ticks and use a 160 ms step every 57 ticks. Across 50,400 comparisons including warmup, the roots, hips, joint transforms, clamp counts and both feet's contact and target data matched exactly.

For idle and conversation separately, ground queries fell from 12,000 to zero. Mixed activity went from 3,205 to 1,277, turning speech from 5,244 to 386 and walking stayed at 4,478. Across two trials, median microseconds per five idle poses moved from 164 to 157 and 183 to 174. Conversation moved from 233 to 227 and 268 to 265. Mixed medians rose from 256 to 265 and 229 to 234. Tail times varied in both directions. The repeatable saving is in calls.

Run `GOMAXPROCS=2 taskset -c 0-3 python3 -B tools/trace_walk_linux.py --high` on each checkout using the same tracing tool from 6b9fddb. Both 30 s walks run in suite order, with each peak checked against its own timestamps.

| Walk | Frames | Wall p99 ms | Wall max ms | People max ms |
|---|---:|---:|---:|---:|
| IPC before | 3,604 | 10.68 | 56.38 | 16.21 |
| IPC revised | 3,593 | 10.45 | 65.72 | 21.63 |
| Native before | 3,585 | 11.89 | 75.17 | 23.22 |
| Native revised | 3,612 | 10.93 | 36.35 | 11.40 |

Two earlier full suites on ecfdae6 exceeded the 60 ms people limit in different places. IPC frame 3 took 109.19 ms including 62.92 ms in visibility. Native frame 22 in the second run took 64.03 ms including 43.15 ms on detailed residents. Neither ran mesh jobs. The paired baseline captured 21.74 ms in visibility with 30 ms of virtual CPU steal in the surrounding sample window. Accounting can lag and covers a whole virtual CPU. All wall time counts. These samples cannot establish the cause of the two failures or the historical 255.67 ms hitch.

The [strict minute checks](#complete-walk-intervals) on 6b9fddb with the same affinity and Go settings split. Laptop passed in 8,669 frames with 37 visible at peak, 10.16 ms p99 and 67.96 ms maximum. Crowd **failed** the separate 100 ms wall limit, with all 128 submitted throughout 7,665 frames. Its 129.07 ms maximum included 119.73 ms in people, distributed across detailed drive (15.01), pose (37.30), rig (23.45) and other work. The longest of eight physics steps took 2.19 ms. No major or minor faults or cgroup throttles appeared in the bracket. The independent sampler also slowed, spending 12.37 ms on one task read in a 22.50 ms gap. The peaks at 50 and 128 people occurred 14.89 s apart. This single pair cannot establish periodicity.

## Sparse roots · 2026-12-29

[Five-metre game comparisons](docs/reports/crowd-crown-shade.md) from f1588c0 to c511bab. Repeat the [short grey hair measurements](#short-grey-hair--2026-12-29) on Linux x86-64, EPYC 9V74 VM, four CPUs of quota, Godot 4.5.2 and Vulkan llvmpipe. Pan across five detailed and 123 shared figures at 1600 × 900. Each version and preset gets ten forced draws with readback after four warm frames, then ten in reverse order after the same warmup. Neither the mesh topology nor the shader changed.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,052.5 (938–1,907) | 1,084.5 (920–1,519) | 35 | 956,922 |
| Medium, 0.80 FSR2 | 1,385.3 (1,125–1,689) | 1,441.6 (1,270–1,663) | 45 | 1,461,718 |

The pooled medians rose 3.0% on Laptop and 4.1% on Medium. Ranges overlap. The two Medium runs differed by 4 ms when the revision ran first and 132 ms when it ran second. This is software rendering with synchronization. It cannot establish the cost on an M2 or MacBook Neo.

For mesh construction, build the same five bodies in 15 batches after two warm batches, in original, revised, revised, original order. The median time per resident across 30 batches moved from 32.45 ms (28.08–70.56) to 31.33 ms (27.56–66.11). Both sets contain 33,928 vertices and 199,728 indices. The extra shading runs when building the detailed mesh. This shading change leaves the pose loop and shared templates unchanged.

## Short grey hair · 2026-12-29

[Five-metre game captures](docs/reports/crowd-grey-fringe.md) compare 37f1ae3 with feeeade. Linux x86-64 on an EPYC 9V74 VM with four CPUs of quota, affinity 0–3, Godot 4.5.2, Vulkan llvmpipe with two rendering threads. No physical GPU or Mac was available. These measurements cannot predict performance on an M2 or MacBook Neo.

**Draw and readback.** Repeat the [speaking pan](#speaking-at-five-metres--2026-12-29) at 1600 × 900 with the five detailed residents from `AGE_CAST` in their usual clothes and 123 shared figures. Time ten forced draws with readback after four warm frames, then repeat in reverse order. Both orders kept the same geometry and draw counts.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,229.6 (999–1,380) | 1,074.7 (965–8,348) | 35 | 956,922 |
| Medium, 0.80 FSR2 | 1,722.4 (1,350–2,426) | 1,397.9 (1,167–7,951) | 45 | 1,461,718 |

Pooled medians fell 12.6% on Laptop and 18.8% on Medium. The first run of the revision stalled for 8.35 s and 7.95 s respectively. Its second run peaked at 1.29 s and 1.49 s. The samples include synchronization on the software renderer. The order dependence warrants a cold shader cache check. These numbers do not establish a GPU speedup.

**Mesh construction.** Run `HumanMesh.build` for the five residents in 15 batches after two warm batches, in original, revised, revised, original order. Median time per resident over 30 batches moved from 37.75 ms (31.02–84.20) to 37.85 ms (29.27–98.64). The five meshes still total 33,928 vertices and 199,728 indices.

**One-minute traces.** Run `python3 -B tools/trace_walk_linux.py --minute` and then add `--crowd`. The first native Laptop walk failed the 60 ms people limit. Frame 8,093 of 8,600 took 68.75 ms with 62.06 ms in people. The transform assignment and its timing bracket took 48.72 ms. Bones and materials together took 0.068 ms. The 51.06 ms sample window around the second rig included 50 ms of CPU steal on CPU 3 and 0.34 ms queued, with no faults or quota throttling.

All 7,236 frames in the 128-person stress test kept the entire crowd. The underlying test passed, but the extra 100 ms trace limit failed. The 118.18 ms peak included 56.70 ms in people and 58.49 ms in physics. A shared pose took 35.99 ms. The longest physics step took 45.98 ms with all 128 targets reused and zero write time. Linux reported 110 ms of steal on CPU 0 over the frame bracket, including 40 ms around the resident and 50 ms around the physics step. These per-CPU counters can post late and cannot be subtracted from game timings.

A repeat on the same build with unchanged limits passed both tests. The 8,550-frame Laptop walk had p99 14.09 ms, maximum 64.23 ms and peak people 39.41 ms. The 7,579-frame stress test submitted 128 people each frame and peaked at 67.82 ms. The swings across the two runs leave limited evidence about the cause of the stalls. The historical 255.67 ms pause remains unexplained.

## Speaking at five metres · 2026-12-29

[Paused and moving faces](docs/reports/crowd-speaking-lips.md) compare d7e29f4 with the next changes on the same branch. The speaking test uses the residents' usual clothing. The angle and motion comparisons use long hair and hoodies. The replay in suburb 7 keeps the character's original cut. Linux EPYC 9V74 VM, four CPUs of quota, CPUs 0–3, Godot 4.5.2 and Vulkan llvmpipe. These software measurements cannot predict frame times on M2 or MacBook Neo.

**Leg placement.** Compare the old and new poses of the five residents for 660 updates in each of seven activities or transitions, including 160 ms time steps, then 1,200 steps into each of sitting, sleeping and working. All 41,100 comparisons matched on root, hips, rotations and clamp totals. A separate count gave 10 full solves in 6,670 targets for bodies starting seated, 10 reclining and 42 working. Walking, standing and talking each kept all 6,670. A gradual transition continues solving until the inputs stop changing.

In an alternating run without the counter, discard 60 steps and time 600 groups of five per case. Median microseconds moved from 192 to 175 seated, 142 to 128 reclining, 129 to 117 working, 245 to 256 walking, 166 to 167 standing, 214 to 217 talking and 203 to 207 across transitions. Walking p95 went from 1,037 to 949 µs. The savings are specific to settled poses. Each existing foot carries 13 additional values. The pose loop creates no cache objects.

**One-minute traces.** Both extra Linux checks passed their 100 ms wall limit with the original population settings. The native Laptop walk (`tools/trace_walk_linux.py --minute`) logged 8,667 frames, p99 9.80 ms and maximum 46.24 ms. The largest people step was 27.33 ms. With `--crowd`, every one of 8,225 frames submitted 128 people. Peak wall time was 68.71 ms and the people update peaked at 53.94 ms. At that peak 118 shared figures took 39.17 ms, including 24.01 ms for posing. Ten detailed figures took 3.44 ms. No mesh jobs ran. The measured bottleneck differed from the prior 69.0 ms Laptop people step which included 63.77 ms on one pair of legs. These traces neither reproduce nor explain the historical 255.67 ms pause.

**Render cost.** The 1600 × 900 pan keeps five detailed residents with long hair and hoodies and 123 shared figures. Each run discards four warm draws and times ten forced draws with readback. Repeat with the order reversed for 20 samples per version and preset. The counts include both orders.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,167.6 (927–1,600) | 1,223.2 (1,002–13,130) | 35 | 997,023 |
| Medium, 0.80 FSR2 | 1,548.7 (1,254–1,894) | 1,510.1 (1,369–8,830) | 45 | 1,501,819 |

Laptop's pooled median rose 4.8%. Medium's fell 2.5%. In the first order the revision had two Laptop stalls of 9.07 and 13.13 seconds and one Medium stall of 8.83 seconds. With order reversed its maxima were 1.49 and 1.76 seconds respectively. The cause is unknown. These forced readbacks on a software renderer include synchronization. They do not establish a GPU speedup.

For detailed mesh construction, time 15 groups of five after two warm groups in each run, in original, revised, revised, original order. Median time per person over the 30 groups went from 47.40 to 44.41 ms. Ranges overlapped at 41.49–110.43 and 37.11–118.29 ms. The five bodies still total 40,888 vertices and 239,829 indices.

## Light over the hood · 2026-12-29

[Five-metre comparison](docs/reports/crowd-shoulder-light.md) from c9cd72b to b9074e1. Repeat the [hoodie turn](#hood-contact-and-snapshot-interpolation--2026-12-29) and sample the fourth resident inside the blond lock. In the 112 × 126 tile, use x29–39 and y63–78 inclusive. Convert RGB to 8-bit luma (0.299 R + 0.587 G + 0.114 B). Take the largest drop in the mean over two rows and separately count the most columns dropping at least 20 together.

| Held frame, Medium | Largest drop | Columns out of 11 |
|---|---:|---:|
| Original | 22.36 | 9 |
| Disable sun shadows for diagnosis | 22.55 | 9 |
| Average direction across ten row intervals | 16.91 | 6 |
| Extend the upper span by one interval and fade earlier | 15.64 | 3 |

Through frames 24–36 the largest drop eased from 21.91–24.18 to 11.00–14.91. At the ends, x22–48 and y86–100, at most two pixels per frame changed sides of the R−B > 4 colour threshold. In three blond and two dark interior patches on the enlarged street frames, four displayed rows apart, the drops were 1.0–5.6 and 2.8–4.8. No column dropped 20. Those comparisons describe the shape of the light change. They do not set an exposure or resolution target.

The regression test measures the angle between successive normals along ten outer columns. The peak row average fell from 8.74° to 7.10° and 10.14° to 7.97° on two builds. Across the columns, row averages remained at least 13.99°. All 63 hair tests passed.

**Face trials.** Extending the upper lid’s skylight over the filtered lash took the Medium walking iris down to 49.8% contrast and four pixels wide. Starting the change farther above the lash restored 50.2% and five pixels. In Laptop shade, the weaker outer lid showed only 3.6% and 7.1% lift in those trials against a 13.5% minimum. With both changes discarded, the Medium lid, rest, jaw and temple checks passed. Laptop shade passed with 15.1% and 24.5% lift.

**128 speakers.** Use the [same two readback orders](#hood-contact-and-snapshot-interpolation--2026-12-29) on Linux, EPYC 9V74 VM, four CPUs of quota, CPUs 0–3, Godot 4.5.2 and Vulkan llvmpipe. The five detailed meshes kept 40,888 vertices and 239,829 indices. All 123 shared speakers remained. The pooled medians moved −3.61% on Laptop and +2.16% on Medium. The direction reversed with order on both presets. These are software readbacks. No M2-class GPU or Mac was available.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,065.8 (949–1,313) | 1,027.4 (959–1,473) | 35 | 997,023 |
| Medium, 0.80 FSR2 | 1,512.6 (1,290–2,047) | 1,545.3 (1,380–2,012) | 45 | 1,501,819 |

Median construction time per detailed mesh rose from 38.964 to 40.993 ms over 30 five-person batches per version. The first order went up 5.273 ms and the reverse order went down 0.304 ms. The extra normal work runs once at build time on the affected cuts.

**One-minute stress trace.** `python3 -B tools/trace_walk_linux.py --minute --crowd` passed the extra 100 ms limit on this run. All 8,276 frames submitted 128 walkers. The longest frame took 95.546 ms, with 92.900 ms for people. Detailed posing took 88.163 ms including 65.274 ms in arm targets. The external sampler had a 72.062 ms gap. The surrounding interval overlapped 90 ms of reported virtual CPU steal. These observations cannot establish the cause of this delay or the earlier 255.672 ms hitch.

## Hood contact and snapshot interpolation · 2026-12-29

[Five-metre renders](docs/reports/crowd-nape-and-lids.md#how-hair-falls-over-a-hood) compare 32645c6 with ee881eb on the [same Linux VM](#hair-roots-and-pose-preparation--2026-12-29). Only the detailed long cut on hoodies changes. There are no extra simulation steps, material passes or strands.

**Shoulder contact.** Replay the suburb speaker with the original hoodie and again with 30 mm of ease. For each garment skin the hair and clothing on the CPU at speech ticks 37, 49, 61 and at ticks 24, 48, 72, 96, 120 of both walking at 1.492 m/s and sitting at 0.44 m. Count each of the 406 hair triangles in rows 19–27 once per pose if its edges intersect the torso, collar or sleeves, or vice versa. Probe the last four rows along +Z from behind the shoulder at 96 vertices per pose. A negative depth means the hair went inside the garment.

| Shape | Hair triangles touching cloth across 26 poses, out of 10,556 | Worst sampled depth, mm | Triangles crossing at street tick 49, out of 406 |
|---|---:|---:|---:|
| Original | 2,664 | −24.72 | 101 |
| Lower ends only | 2,879 | −28.79 | 106 |
| More room at the back | 190 | −4.19 | 8 |
| Flatter curve around the hood | 44 | +0.25 | 8 |
| Lift before the fold | 0 | +0.25 | 0 |

At street tick 49, the closest depth changed from −23.82 to +5.42 mm. The shortest outer lock at rest moved from 5.56 mm above shoulder height to 6.75 mm below. These samples exclude shader motion and accessories. Small clearances can still close between samples or on another body.

**Pixels.** In the [street panel](docs/screenshots/realism/crowd-nape-and-lids-hood-final.png), take the first copper pixel (R−B ≥ 37, G−B ≥ 13, B < 85) per column x745–772 at row-relative y132–167. The longest level run changed from 11 to six pixels. In the [Medium turn](docs/screenshots/realism/crowd-nape-and-lids-hood-turn.png), count luma below 15 with values above 25 both above and below it within y90–108, testing x18–29 and y95–102 in the third 112 × 126 tile. Frames 24–36 gave 13–22 such pixels before. One pixel remained at frame 25, zero elsewhere. The panel shows every sixth frame. This is a local check for the dark break in the hair.

**Visibility.** At 32645c6 the full local suite passed 651/653 Godot checks with no skips. IPC High and native Laptop spent 104.422 and 85.146 ms in visibility alone against a 60 ms budget for all people. Neither peak included rig release or mesh jobs. The new sampler walks pairs in the packed history directly across the wrap. Across two launches, all 983,040 paired resident samples agreed, including activity, visibility, delay, position, heading, distance, speed, indoor state, rig requests and stationary flags.

Measure 128 residents over 960 frames at 60 Hz with 5 Hz snapshots and 240 ms of delay, alternating the order within each run. Exclude the first 120 frames from timing. The last case includes holds, shifts of the local origin and tied arrivals. Times below cover sampling and visibility, excluding the scene, rigs and transport.

| Residents | Launch 1 median µs before → after | Launch 2 median µs before → after | Launch 1 p95 µs | Launch 2 p95 µs |
|---|---:|---:|---:|---:|
| All moving | 197 → 184 | 165 → 152.5 | 702 → 709 | 446 → 435 |
| Half stationary | 111 → 111 | 112 → 105.5 | 401 → 367 | 319 → 326 |
| All stationary | 59 → 59 | 56 → 55 | 209 → 223 | 237 → 214 |
| Delayed | 302 → 257 | 248 → 207 | 1,028 → 878 | 603 → 507 |

The moving scans still peaked at 235.763 ms on the revised code in launch 1 and 106.596 ms on the original in launch 2. A separate replay with individual timers and the Linux sampler found 11 scans of at least 12 ms. The slowest original and revised scans took 120.631 and 89.038 ms. Their longest individual calls were 11.581 and 8.136 ms. Neither call contained an interior scheduler sample. This evidence cannot attribute the stalls to a particular operation or the VM. The original 255.672 ms hitch remains open.

**128 speaking residents.** Use the same [two orders](#hair-roots-and-pose-preparation--2026-12-29) with five detailed long cuts on hoodies and 123 shared residents. Pool ten forced image readbacks per order after four warm-ups at 1600 × 900 on llvmpipe. Median times changed −1.40% on Laptop and +0.31% on Medium. These shifts are small relative to the spread. The counts below held on both revisions.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,245.9 (1,005–1,948) | 1,228.5 (1,046–1,638) | 35 | 997,023 |
| Medium, 0.80 FSR2 | 1,612.0 (1,387–2,061) | 1,617.1 (1,304–3,204) | 45 | 1,501,819 |

The five detailed meshes retained 40,888 vertices and 239,829 indices in total. The median five-body construction time divided by five rose from 48.290 to 50.311 ms over 30 batches per revision. The ranges were 39.249–100.255 and 35.996–170.929 ms. Construction is separate from animation. No Apple hardware or comparable laptop GPU was available.

**Separate Linux traces.** Run `python3 -B tools/trace_walk_linux.py` with each flag set below. All three Godot cases passed internally. The extra 100 ms frame limit applies to the two minute runs. The 128-walker trace failed that limit.

| Flags | Frames | Longest frame ms | People on longest frame ms | Peak people ms | Largest sampler gap on longest frame ms |
|---|---:|---:|---:|---:|---:|
| `--ipc` | 3,482 | 136.351 | 38.779 | 51.627 | 48.248 |
| `--minute` | 8,393 | 93.951 | 2.053 | 56.364 | 85.129 |
| `--minute --crowd` | 6,236 | 140.279 | 133.129 | 133.129 | 90.397 |

Every stress frame submitted 128 people. On the longest frame, shared poses took 126.151 ms, including 71.116 ms in one pose at slot 71, already visible. Visibility took 1.531 ms. The individual interval contained just one scheduler sample. The surrounding frame sample window overlapped 150 ms of reported virtual CPU steal and no cgroup throttles. These windows extend past the work. No time has been deducted from the results.

## Hair roots and pose preparation · 2026-12-29

[Five-metre comparison](docs/reports/crowd-nape-and-lids.md) from ceec780 to the mesh in 40dae85 and profiling code in f4a433f. All timings below use Linux x86-64, EPYC 9V74 VM, five vCPUs with four CPUs of quota, Godot 4.5.2. The paired runs used CPUs 0–3. Vulkan used llvmpipe. There is no hardware GPU or Mac result.

**Pixels.** Coordinates are zero-based, inclusive, relative to each 112 × 126 tile apart from the two-pixel gutters. The Medium turns hold through frame 24 and advance at 60 Hz for 12 steps with −0.009 rad of body yaw per step. The two motion panels show frames 24, 30 and 36.

- In the fourth rear tile count eight-bit luma ≥60 at x=47…57, y=33…43. The total over frames 24…36 fell from 192 to zero. The eight sampled outer root columns per cut started 10–13 mm inside the skull profile on all five residents. Some previously projected up to 5 mm outside.
- For the fourth tile's tips, take the lowest pixel with R>B and G<70 per column over x=27…40, y=83…103. Ignore columns missing either neighbour. One column extended at least four pixels below both neighbours in 0, 8 and 0 frames respectively for the original, first trial and revision. Peak extensions were 1, 5 and 3 px. The first trial traded a blunt edge for a narrow spike.
- For each frontal hairline, average the largest absolute vertical luma step in each of 20 columns over 12 rows. At (43,30) on resident two it fell from 26.10 to 16.65. At (52,22) on resident five it fell from 22.00 to 15.40. The eyes are at (57,53) and (76,46). Across five pixels centred on each eye, divide the mean luma two rows above it by the median four through six rows below. That ratio rose from 23% to 38% and from 29% to 48%. Six and eight rows respectively remained below 60% of cheek brightness from y−6 to y+4. The same comparison on MOT17-02 frame 360 and MOT17-09 frames 435 and 450 gave 64%, 83% and 76%, with two to three dark rows. Those three samples are illustrative.
- Recheck with the existing people_five_metres.gd resident views. Medium check-lid check-rest went from 52.5% iris contrast and 5 px width to 49.2% and 4 px in the broad trial, then 50.2% and 5 px. Laptop shade check-socket went from 15.1/24.5% outer lid lift to 13.3/23.6%, then 15.1/24.5%. Medium side check-jaw check-temple also passed. All original thresholds stand.

**Pose inputs.** Run the old unconditional drive and the cached drive on the same 128 samples per frame, alternating measurement order after sampling. Use 60 Hz, 5 Hz arrivals, 240 ms delay, 60 warm-up frames and 480 measured frames. Both versions include the support and identity fixes. Across two launches all 414,720 pairs including warm-up agreed on position, heading, activity, speed, outdoor and seated state, support cache, bed angle and cumulative query counts. This compares pose inputs only. Stepping the pose, grip and hair continues every scheduled update.

| Stationary | Reused per 61,440 | Launch 1 median µs | Launch 2 median µs | Launch 1 p95 µs | Launch 2 p95 µs |
|---:|---:|---:|---:|---:|---:|
| 0 | 0 | 785 → 738.5 | 595.5 → 561 | 2469 → 2188 | 1398 → 1246 |
| 64 | 29,733 | 466 → 363 | 433.5 → 341.5 | 1903 → 1631 | 1945 → 1895 |
| 128 | 59,466 | 146 → 39 | 148 → 39 | 659 → 195 | 922 → 311 |

The moving control skipped no work. Its p95 also rose from 2750 to 2952 µs in an earlier comparison. Treat differences there as noise. Changing buildings at unchanged coordinates now releases the old stair height of 2.4 m and restores the 2.3 m sample when the new floor is unknown. Replacing a sleeping resident’s pose resolves the bed direction again.

**IPC High.** The incoming ceec780 passed all nine GitHub checks. Locally, tools/test.sh passed 646/647 Godot tests with zero skips. The people step on the IPC walk hit 89.597 ms against 60 ms, with 32.386 ms across five detailed preparations. Native High and Laptop peaked at 31.515 and 43.479 ms for people. No mesh jobs or incoming messages on the slow IPC frame.

Run `python3 -B tools/trace_walk_linux.py --ipc` to isolate this route. The new trace records the longest single detailed preparation, including whether the resident returned from hiding or queried support before the snap. On f4a433f all 20 retained frames had an interval. The walk failed again, this time at frame 1435 of 3264. People used 81.380 of 128.972 ms. Preparation totalled 0.828 ms, with 0.811 ms for the longest resident, already visible with no new support query. Pose updates took 39.332 ms, including 28.588 ms in upper-body targets across four steps. That path has bounded pose arithmetic. A 35.027 ms sampler gap and 70 ms of reported virtual CPU steal overlap the frame. Neither identifies which function lost time. The earlier 255.672 ms hitch remains unresolved.

**128 speaking residents.** Repeat the two orders from the shoulder check with four warm-ups and ten forced readbacks per run. Five detailed and 123 shared figures, identical mesh counts, draws and primitives. Pooled medians changed by −14.19% on Laptop and +8.39% on Medium. Both signs flipped with order. These software timings are too noisy to infer a GPU gain or regression.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,462.3 (967–2,465) | 1,254.8 (1,023–2,361) | 35 | 996,279 |
| Medium, 0.80 FSR2 | 1,630.3 (1,440–2,351) | 1,767.1 (1,348–2,484) | 45 | 1,501,075 |

For the five long-haired bodies the totals stayed at 40,720 vertices and 239,085 indices. Time 17 five-body builds per launch with the first two as warm-up. Over two launches per version, the median batch time divided by five changed from 53.283 to 55.024 ms. Mesh construction is separate from steady animation.

**Optional 60-second Linux traces.** Both Godot cases passed internally. Both failed the additional 100 ms wall limit in `python3 -B tools/trace_walk_linux.py --minute` with and without `--crowd`.

| Case | Frames | Longest frame ms | People on that frame ms | Peak people ms | Sampler gap at longest frame ms |
|---|---:|---:|---:|---:|---:|
| Native Laptop | 8,444 | 107.557 | 4.476 | 45.517 | 8.539 |
| 128 walkers | 5,668 | 231.402 | 26.870 | 145.803 | 10.236 |

Water processing accounted for 86.044 ms on the Laptop peak. All stress frames submitted 128 people. On the 231.402 ms frame the four people physics calls totalled 8.111 ms. About 196 ms lay outside the two people callbacks. The separate 145.803 ms people peak spent 109.176 ms in visibility with an 84.608 ms sampler gap. The longest stress frame overlapped 220 ms of virtual CPU steal and zero cgroup throttles. These counters cover a sampled interval. Do not subtract them from frame times.

## Hair at the cheek and rig updates · 2026-12-29

[Matched five-metre game views](docs/reports/crowd-jaw-locks.md) compare 1bcc9f0, a711018 and ad500c3 on the shoulder branch. The Linux x86-64 EPYC 9V74 VM has five vCPUs and four CPUs of quota. Godot 4.5.2 used Vulkan llvmpipe. No Apple measurements or hardware equivalence.

**Recheck the pixels.** Use eight-bit channels, inclusive bounds and zero-based coordinates. These colour tests track the same hair and lighting only.

- In the middle street tile, x=138…153 and y=112…136, count G−B ≥26, R−B ≥67 and B <73. Copper covered 25 rows before and 14 after. Of those, 14 then zero rows had five or more such pixels. The selected active population was 35 then 34. Each view submitted all 20 visible people.
- In the first 112 × 126 motion tile, use x=73…81 and y=71…79, R−B ≥75, G−B ≥26 and B <70. Frames 24 through 36 had 142 matches under the chin in total before and zero after. The sheet shows 24, 30 and 36. For the same frames, the longest run below the ear with copper below a non-copper pixel fell from 8–9 to 2–5 px. Use x=46…62 and y=44…57, R−B >82, G−B >31 and B <80.
- In four turn fixtures the final upper lock cleared the cheek by 1.45–4.88 mm. The first cut missed one cheek on seed 442. The next version reached 7.29 mm and looked nearly detached in shade. Reining in the free end allowed tightening the furthest row’s limit from 10 to 6 mm. No curtain intersections along the tested edges in 16 seeds × 44 frames. The shape and under-ear regressions each failed against their respective prior mesh.
- All 57 hair, 58 face, 67 detail and four focused visibility and timing cases passed, plus 27 Python trace cases. The integrated build also passed the three detailed resident checks in the shoulder report (Medium lid and rest, Laptop shaded socket, Medium side jaw and temple).

**Linux timing investigation.** The incoming 1bcc9f0 passed all nine GitHub checks. The complete local run passed 641 of 644 Godot tests with zero skips. IPC High, native High and native Laptop reached 90.403, 71.953 and 104.951 ms for people against the 60 ms limit. The first and last spent 88.651 and 89.299 ms in visibility, with heartbeat delays of 71.103 and 93.290 ms. Native High spent 39.213 ms in poses and 11.834 ms updating five rigs. None reported a mesh job at the peak. Across that run the VM reported about 14% stolen CPU time. Neither the heartbeat nor that average identifies a single cause.

The rig trace now keeps the longest individual rig’s ordinal, offset and duration in addition to the frame sum. Both measurements use the same end timestamp. Only probes record the interval. The external Linux reader can compare scheduler samples within that one update. It does not assign changes in frame-wide counters to an unobserved interval.

**Visibility.** Evaluate 128 residents at 60 Hz for 960 steps with arrivals at 5 Hz and 240 ms delay. Discard the first 120 samples, alternate measurement order and compare position, distance, visibility, heading, speed and indoor state at each step. For zero, half and all stationary, median scan times went from 165 to 162, 126 to 116 and 73 to 54 µs. The moving group’s p95 went from 495 to 504 µs. The other two went from 767 to 564 and 427 to 270 µs. A cached interpolation bracket did not consistently help. Only repeated stationary samples skip a call. Camera movement, purpose changes and reaction delays still take effect each frame.

**Rig writes.** Alternate update order with identical poses for 420 ticks per group at 60 Hz. Reassign every 140 ticks. Compare all 43 bone positions and rotations and 12 cached controls after every pose. All 15,120 poses matched. Medians and p95 below cover the last 360 group updates in microseconds. Write counts cover all 420. The release case alternates hand shapes with different periods. Five outer rotations per hand can stay put while the middle and ring fingers finish moving.

| Group | Median before → after | p95 before → after | Finger writes before → after |
|---|---:|---:|---:|
| 6 walking | 30 → 28 | 121 → 83 | 30,168 → 30,168 |
| 10 mixed | 35 → 34 | 97 → 78 | 9,189 → 8,839 |
| 10 talking | 54 → 50 | 419 → 399 | 17,721 → 13,326 |
| 10 releasing | 40 → 32 | 142 → 168 | 67,392 → 30,997 |

An exploratory run comparing several implementations reached 100.875 ms in a single mixed group. The comparison with the chosen implementation alone peaked at 0.347 ms for that group. These microsecond savings cannot explain or close the historical 255.672 ms hitch.

**128 speaking residents.** Repeat the two-order, ten-readback test in the shoulder section on CPUs 0–3 with five detailed and 123 shared figures. Laptop shifted +0.53% overall and changed direction between orders. Medium shifted −11.83%. Readback on this shared software renderer varies too much to claim a hardware speedup. Across the five detailed bodies the totals remained 40,720 vertices and 239,085 indices. In two runs per build the median of 30 timed five-body batches, divided by five, was 53.347 → 52.211 ms per mesh. Each run skipped two warm-up batches. These are construction costs, separate from frame updates.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,226.8 (1,056–1,849) | 1,233.2 (994–1,661) | 35 | 996,279 |
| Medium, 0.80 FSR2 | 1,997.4 (1,603–2,916) | 1,761.1 (1,423–2,403) | 45 | 1,501,075 |

**One-minute Linux traces.** With the same affinity, the Laptop route passed at 8,311 frames, p99 19.188 ms and maximum 86.206 ms. Its longest frame spent 69.591 ms in vegetation. The people peak of 30.430 ms included a 9.552 ms rig update entirely between samples. No scheduler cause is assigned to it.

The 128-person run **failed** the separate 100 ms guard at 259.161 ms. All 6,472 measured frames submitted 128 figures. The peak people update took 244.140 ms with ten detailed and 118 shared figures and no mesh job. Detailed posing accounted for 94.137 ms and driving shared poses for 51.486 ms. The longest of ten rig updates was 4.594 ms out of 11.480 ms combined. The longest physics callback took 2.762 ms in an eight-step catch-up. There were 38 interior samples of the runnable main thread on CPU 3 with no observed wait site, page fault or cgroup throttle. The bracket recorded 170 ms of CPU steal in ten separate counter increments and a 49.749 ms maximum sampling gap. Steal counters are coarse and overlap the callback timers. Subtracting them would not produce a valid corrected frame time.

A second controlled crowd minute on CPUs 0, 1, 2 and 4 **failed** at 209.843 ms with 200 ms of steal recorded around that frame on CPU 0. It retained all 128 figures through 5,909 frames. The largest cost moved to detailed posing (137.716 ms), and no single rig exceeded 10.237 ms on this frame. The measurements show substantial host interference across CPUs. They do not isolate the historic stall. Repeat on a less contended Linux worker before attributing the tail to the game or declaring a fix.

## Long hair at the shoulders · 2026-12-29

[Matched game frames](docs/reports/crowd-shoulder-locks.md) compare 04a8ca5 with f96dc7e. Godot 4.5.2, Linux x86-64 EPYC 9V74 VM, four CPUs of quota, Vulkan llvmpipe. These timings do not establish M2 or MacBook Neo performance.

**Contact.** In the native profile sheet, count pixels with green ≥75 bracketed in the same row by green <60 on the left and <25 on the right. Use inclusive x=238…265 for the third resident and x=125…153 for the second, y=93…118 from the start of each 126 px tile. The silver cut went from 20 pixels on eight rows to two on one row to zero. At green ≥85 the count was 15, one, zero. The black cut went from five pixels to zero. For silver, the leftmost luma <80 relative to the mean left edge 24…33 rows below the patch origin projected 13.9, 0.9 and 1.9 px beyond the coat. Use the first 20 rows at x=228…283, y=86 in each tile. These tests measure this silhouette only.

**Feedback.** In rear tile four, x=375…390 across the sheet and y=58…77 in each row, the largest four-row drop in mean Rec. 709 luma on 8-bit RGB was 10.6, 59.3, 44.1 and 44.4. The first trial fixed most of the overhang but created a hard shadow. The final version also cleared the dark strip across the silver neckline. The blond shadow remains stronger than in the original.

**Motion.** In Laptop sun, after 12 initial draws, hold the speaking pose for 24 intervals then advance it by 12 ticks at 60 Hz while rotating by −0.009 rad each tick. The motion tiles have no horizontal gutters. In x=234…261, y=93…118, median silver gap area during the hold fell from 16 to zero. Summed over the 12 advancing frames it fell from 68 to zero. For 19 × 29 and 15 × 29 patches starting at (253,57) and (371,62), mean absolute frame-to-frame luma change during the hold was 0.50 → 0.46 and 0.59 → 0.48. During the turn it was 2.30 → 2.04 and 2.46 → 2.09. A darker 19 × 32 patch at (491,50) rose from 0.06 to 0.11 held and 0.38 to 0.55 moving. The turn includes actual motion.

**Geometry.** For each of the five resident identities with long hair, measure maximum outward offset beyond half chest depth on the last eight rings, scaled to 1.75 m stature. The offsets in mm went from 73, 86, 81, 82, 75 to 45, 49, 32, 35, 63. The outer tips still reach 124, 78, 52, 41, 173 mm below the shoulder. Both new tests failed on 04a8ca5 and passed here. All 181 tests across test_hair_shape, test_people_detail and test_facial_structure passed. Three people_five_metres.gd preview checks passed with these arguments after the output directory.

```text
residents Medium check-lid check-rest
residents Laptop shade check-socket
residents Medium side check-jaw check-temple
```

**Render load.** On CPUs 0–3, use 128 speaking figures in eight rows of 16 starting at 7 m. Five in the first row use detailed rigs with long hair. The other 123 use shared geometry. The camera pans 14 cm either way. After four warm-ups, time ten forced 1600 × 900 draws including readback per process. Repeat with order reversed. These software timings include synchronisation and are unsuitable for estimating gameplay FPS.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,093.3 (962–24,139) | 1,191.1 (975–13,629) | 35 | 996,279 |
| Medium, 0.80 FSR2 | 1,717.4 (1,403–10,099) | 1,882.4 (1,458–12,866) | 45 | 1,501,075 |

The first Laptop pair was 1,197.1 → 1,316.4 ms and the reverse-order pair was 1,009.8 → 1,026.8 ms. Medium was 1,709.9 → 2,092.5 ms in the first pair (revision first) and 1,757.7 → 1,687.7 ms in the second. Pooled medians rose 8.95% and 9.61%. Seven of these 80 readbacks exceeded three seconds, all in the first round. The long waits affect both versions. No inference about the historical 255.672 ms gameplay stall follows from these forced readbacks.

**Mesh construction.** Two warm-up builds of the group, then 15 timed rounds of five detailed residents per process in the order previous, revised, revised, previous. Each group had 40,720 vertices and 239,085 indices in both versions. Per-person process medians were 43.41, 55.78, 49.27 and 47.96 ms. Pooled medians rose from 44.60 to 50.54 ms. This is work at mesh creation on a worker, with no new per-frame pose callbacks or bone uploads.

**Warm repeats.** Repeating both orders gave these results with no readbacks over three seconds in 80 measurements.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,335.7 (1,051–1,988) | 1,356.4 (1,038–2,124) | 35 | 996,279 |
| Medium, 0.80 FSR2 | 1,532.0 (1,243–2,038) | 1,553.1 (1,357–2,405) | 45 | 1,501,075 |

Laptop rose 1.56% pooled, with paired medians of 1,315.8 → 1,293.2 and 1,339.2 → 1,626.2 ms. Medium rose 1.38%, with 1,525.9 → 1,631.7 and 1,545.4 → 1,542.3 ms. The paired differences change sign. This cannot rule out a cost on either preset.

Timing the changed curtain builder alone, 60 timed rounds per process after two warm-ups, revised, previous, previous, revised, gave a pooled 3.249 → 3.428 ms per figure. Each call emits 672 vertices. The isolated difference is smaller than the variation across complete mesh builds. No construction speedup is established.

**Separate Linux minutes.** The underlying headless Godot tests passed. Both optional [100 ms traces](#complete-walk-intervals) failed on CPUs 0–3.

- Laptop walk, 8,394 frames, peak visible 37, p99 18.193 ms. Frame 629 took 154.493 ms, with 136.474 ms measured in detailed posing, including 117.064 in balance and 19.110 in gait. The heartbeat ran 127.264 ms late. The 157.31 ms sampling window stayed on CPU 3 and recorded 150 ms of steal, zero cgroup throttles and no major page faults. The clocks overlap. The samples cannot isolate that delay to balance arithmetic.
- The crowd submitted at least 128 people in all 6,501 frames. Two sampled frames exceeded 100 ms. The longest took 141.135 ms, including 80.360 ms in crowd posing and 25.058 ms in crowd drive. The largest single instance write was 2.612 ms. The thread migrated between CPUs 0 and 3 and the largest sampling gap was 61.769 ms, preventing a reliable per-frame steal estimate. The historical 255.672 ms hitch remains unresolved.

## Temple and eyelid shadows · 2026-12-29

[Matched images and limitations](docs/reports/crowd-temple-shadows.md). Compare 25d4654 to 746d195. Linux x86-64 EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2, software Vulkan llvmpipe. Apple hardware and M2 equivalence remain unverified.

For the native crops use Rec.601 luma in eight-bit levels. In the front detailed panel start at (400,40), advance 0.75 px horizontally per row for eight rows, round to the nearest even integer at ties and take a five-pixel horizontal minimum. The median rose from 19 to 70, with 16/40 pixels below 35 before and none after. Turning off cast shadows or blending wisp normals alone gave 19. Eye centres in this panel were (43,41), (171,53), (302,37), (387,52) and (532,46). Count dark rows from −6 to +4 inclusive, using the median of the same five columns from +4 to +6 as cheek. Reference centres on raw video frames 435 and 450 in MOT17-09 were (326,145) and (202,128), and on frame 360 in MOT17-02 were (510,230).

In the shared shade comparison the first eye at (63,39) rose from 73% to 86% of cheek brightness two rows below the lash, with 35% to 38% at the centre. The equivalent return in two MOT17-09 crops was about 78–88%. For the first four shared hairlines take 12 × 11 patches at source coordinates (255,442), (525,441), (795,401), (1065,457). Average the strongest absolute vertical step in each column.

| Lighting | Curly | Tied | Short | Long |
|---|---:|---:|---:|---:|
| Laptop shade | 19.75 → 14.05 | 14.16 → 11.52 | 17.38 → 11.69 | 8.52 → 7.99 |
| Medium sun | 33.82 → 29.88 | 53.04 → 48.69 | 45.11 → 40.99 | 46.86 → 45.36 |

**Checks.** Both new headless regressions failed on the old mesh. The revised build passed 55 hair and 58 facial tests. The first eye trial raised lower lids to 91.1–93.1% of cheek at the diagnostic zoom. A screen-dependent response kept them at 86.3–88.5%, below the original 91% ceiling. Minimum exposed corner brightness rose from 71.9% to 76.6%. In the separate shared parting diagnostic, RMS spread about each column's mean transition row, weighted by squared positive luma steps, averaged 4.40 → 5.92 px across four cut and part combinations. The first treatment lost the tied hairline retreat on one side. The final retreat is 3.15 and 0.80 px with no sky holes. In the detailed Laptop shade check the overly broad eye adjustment gave 10.7% left and 17.3% right lift over the inner crease. Final lift is 15.1% and 24.5%, inside the original 13.5–32% bounds.

All 18 shared preview modes passed on the combined shaders. Six detailed preview configurations passed, including the side jaw and temple, lid and resting mouth, shaded socket, cheek, bridge and 120-frame glance checks. Run each with the unattended 800 × 450 window and a fresh output directory as described in AGENTS.md. The shared script is `res://devtools/crowd_face_preview.gd`, with modes listed in that file. Detailed checks in `res://devtools/people_five_metres.gd` used these arguments after the directory.

```text
residents Medium check-lid check-rest
residents Laptop shade check-socket
residents Medium side check-jaw check-temple
age Medium check-age
age Laptop bridge
age Medium glance
```

In the motion sheet, use a 29 × 25 px patch starting at (42,25) relative to the fourth 112 px tile, a 15 × 14 patch at (69,38) in the fifth, then 38 × 30 at (37,17) in the fourth and 26 × 18 at (50,32) in the second. Measure mean absolute luma difference between consecutive draws in screen space. The still interval measures temporal noise. The turn includes genuine motion, so smaller changes alone would not imply more natural motion.

| Patch | Held, before → after | Turning, before → after |
|---|---:|---:|
| Detailed temple | 0.41 → 0.33 | 1.86 → 1.60 |
| Detailed eye | 0.28 → 0.28 | 4.31 → 4.32 |
| Shared crown | 0.35 → 0.35 | 1.43 → 1.43 |
| Shared eye | 0.38 → 0.39 | 1.79 → 1.78 |

**Cost.** Repeat the [128-person readback](#silver-hair-and-crowd-submission--2026-12-29) on CPUs 0–3 in opposite orders. Every third speaker has silver hair. Draw and read back 1600 × 900 on a moving camera after four warmup frames, ten measured draws per run and two runs per version and preset. These are software renderer times with a synchronous copy.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,080.6 (930–1,388) | 1,102.5 (885–16,299) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,571.3 (1,350–1,873) | 1,555.8 (1,303–8,747) | 25 | 1,313,290 |

Laptop median changed by +2.03% and Medium by −0.98%. The first revised Laptop run included 9.31 and 16.30 second outliers, and Medium one of 8.75 seconds. The reverse runs peaked at 1.40 and 2.34 seconds respectively. No pipeline counters were collected to distinguish compilation from other stalls. All samples are retained. Neither an improvement on Apple silicon nor a fix for the earlier 255.7 ms game hitch can be inferred from these copies.

In a separate headless test call `HumanMesh.build` on the same five detailed residents in order, discard two rounds, then time 15 more with `Time.get_ticks_usec` and divide each by five. Repeat in reverse build order. Both versions built 37,154 vertices and 218,160 indices per round. Previous, revised, revised, previous medians in ms per person were 45.05, 51.13, 43.05, 44.56. Pooled median rose from 44.80 to 49.34 ms with the direction reversing between pairs. The lighting fix adds some work to cached mesh creation on a worker. No added pose work, geometry, textures, slots or material passes.

**Separate headless minutes.** The [walk and crowd commands](#complete-walk-intervals) ran on CPUs 0–3 with their original thresholds. Both underlying Godot tests passed. The optional 100 ms limit failed on the walk and passed for the crowd.

- Walk covered 8,446 frames with 37 visible at peak and p99 16.181 ms. Frame 1,500 lasted 109.882 ms, including 100.658 ms charged to recording the previous sample and 1.849 ms to people processing. The sampler stayed on CPU 2 and saw 100 ms of CPU steal in its bracket. These clocks overlap. This does not isolate the earlier 255.672 ms hitch.
- The crowd submitted at least 128 people on all 7,826 measured frames. The 98.306 ms peak included 71.617 ms in people, 24.416 ms of it in visibility. The frame bracket saw 40 ms of steal on CPU 0. Its largest individual instance write took 0.431 ms. The 100 ms margin is small.

## Silver hair and crowd submission · 2026-12-29

[Four iterations with native crops](docs/reports/crowd-conversation-height.md#silver-hair-and-facial-depth-in-the-shared-model) after c2b5bdf. Linux x86-64, four CPUs of quota on an EPYC 9V74 VM, Godot 4.5.2. Vulkan uses llvmpipe software rendering. M2 Air and MacBook Neo remain unverified.

Compare the horizontal differences of 8-bit luma within a 22 × 12 px patch of hair. For each translation by 3–10 px across and −5 to 5 down, take the Pearson correlation on the overlap. Report the median of the highest correlation over nine placements within one pixel of the nominal crop. A repeated shape scores high. Blurring can also lower this score, so check the standard deviation of the differences at the central placement.

| Five-metre profile, x 797 y 428 in the 1600 × 900 frame | Repeat | Edge deviation |
|---|---:|---:|
| c2b5bdf | 0.682 | 5.69 |
| Soft trial | 0.410 | 3.48 |
| Stronger clumps | 0.412 | 8.68 |
| Narrower sweep | 0.471 | 7.72 |
| Curved sweep | 0.264 | 8.74 |

Sample MOT17-09 at frames 108, 126, 132 and MOT17-02 at frames 300, 326, 385, zero-based. For 960 × 540 video the upper left coordinates are (696,155), (610,143), (586,141), (528,211), (544,211), (586,211). Repeats ranged from 0.257 to 0.479, deviations from 9.08 to 16.52. Lighting, focus and compression differ. A single patch can miss an artificial outline or a broad dark spot.

For a separate regression check run `res://devtools/crowd_face_preview.gd` with mode `silver` on the same High setup as `scalp`. A 450p viewport and narrower lens preserve pixel scale. This uses a single patch and normalized dot products without subtracting the mean. The earlier shader failed at 0.622. The revision passed at 0.484 with RMS edge contrast of 9.45 against 7.61. The guard requires less than 0.60 and more than 4.0 respectively.

A second, single-placement check uses the preview's dot product on the other street views. In the 18 × 9 patch at (782,425) the three-quarter repeat rose from 0.614 to 0.690 on the narrower sweep before dropping to 0.369. On the front 20 × 7 patch at (789,423), it stayed effectively level at 0.615 and 0.616. These small samples are sensitive to positioning.

In the front street shot the upper nose and cheeks used to change little beside the dark eyes. Around (807,446), compare the standard deviation of luma in a 14 × 5 patch starting three pixels below the eye line with a 22 × 5 strip centred on it. The median ratio across the same nine offsets rose from 0.363 to 0.649 in the narrow sweep trial and settled at 0.586 after softening the transition. The original and final eye strips both measured about 14.75. In MOT17-09 at frame 108, around (708,178), the ratio was about 0.73 with glasses. This checks relative contrast only.

The 37-frame Laptop turn starts after 12 frames of warmup. Pool four 18 × 9 crown patches starting at (46,21) in each of the first four 112 × 126 crops. The 95th percentile absolute change between successive frames was 1.30 luma levels on both builds over 24 still intervals. Across twelve turning intervals it rose from 3.89 to 5.00. Fixed image patches include moving highlights, so this cannot separate shimmer from motion. No popping was apparent in the independent review. A dark patch over the ear remains visible.

### CPU and upload cost

The first implementation checked individual slots. A separate headless microbenchmark submitted 128 instances across two templates, alternating 64-frame batches in forward and reverse order. Across 42 batches per variant the original, per-slot and per-template versions took median 156, 178 and 165 µs per static frame and 165, 196 and 185 µs per moving frame. The two exploratory cache variants sampled the probe switch once per batch of residents. The retained version compares packed slices in engine code at commit time. It still slices every visible template and keeps up to 50 KiB of prior data. It avoids redundant uploads, with no benefit to upload count during continuous motion.

The earlier slot check on CPUs 0,1,3,4 failed both optional minute traces. The 157.668 ms walk frame included 106.292 ms in physics. Its longest CPU instance write reused the slot without changing the basis or look, and all 7.774 ms fell in a sampler gap. The 243.886 ms crowd frame included 93.152 ms of visibility and a longest write of 0.822 ms. The surrounding CPU 4 interval recorded 170 ms of steal, with 90 ms around visibility. These counters overlap. Neither case identifies the cause of the historical 255.672 ms frame.

On CPUs 0–3, repeat the [128-person grid](#crowd-conversation-height--2026-12-29) in the order below. These are headless PeopleSystem medians in ms after 60 warmup updates and 480 measured updates at a step of 1/60 s. In the last row each resident receives a new position at 1.3 m/s before each timed update. Count uploads in a separate run. Two occupied templates used to require 960 submissions in each case.

| Activity | Previous | Revised | Revised | Previous | Revised uploads |
|---|---:|---:|---:|---:|---:|
| Idle | 1.282 | 1.221 | 1.618 | 1.062 | 0 |
| 8 speaking | 1.729 | 1.402 | 1.585 | 1.110 | 820 |
| 128 speaking | 2.170 | 1.745 | 2.436 | 1.872 | 922 |
| 128 walking | 3.084 | 3.259 | 2.931 | 3.967 | 960 |

All runs retained 128 residents. Idle medians averaged 0.248 ms higher and walking medians 0.431 ms lower, with the direction reversing between pairs. CPU savings are unproven. A moving template still uploads every frame. The longest individual update measured 133.802 ms before and 46.082 ms after.

For rendering use the [same synchronized grid readback](#crowd-conversation-height--2026-12-29) with every third speaker assigned the street subject's silver tone. Pool ten measured frames per run after four warmups, two runs per version in opposite orders. The earlier per-slot experiment increased Laptop and Medium medians by 5.2% and 4.5% respectively, including single readbacks of 22.75 and 12.99 seconds. These costs include the software renderer and readback. The following repeat measures the final renderer.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,051.8 (879–2,533) | 1,070.5 (910–1,305) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,403.4 (1,199–1,571) | 1,477.8 (1,268–2,217) | 25 | 1,313,290 |

The revised medians rose 1.8% on Laptop and 5.3% on Medium. Both were slower in both orders. This is a potential rendering cost. Draw and primitive counts were identical. The per-slot and final cache versions produced byte-identical PNGs for all 37 Laptop turn frames and the Medium front. All 18 crowd preview modes passed on the final code.

**Frame traces.** Both underlying Godot tests passed, but both [one-minute checks](#complete-walk-intervals) failed the additional 100 ms wall limit on CPUs 0–3.

- Laptop walk, 8,352 frames, 37 visible at peak, p99 15.857 ms. Frame 6,640 lasted 163.203 ms with 130.275 ms in physics, including 53.772 ms in people physics. The people process took 4.262 ms. A 91.960 ms sampling gap and CPU migration limit attribution.
- The slowest observed CPU buffer write in the retained walk frames came on frame 231. It took 46.701 ms with no basis or appearance change, no tilt and zero uploads. Only one sample landed inside. A gap covered 42.406 ms of the write and the CPU 1 bracket recorded 50 ms of steal with no quota throttling. This rules out a buffer upload for this particular stall.
- The crowd trace kept at least 128 visible over 7,764 frames. Its 123.015 ms peak included 24.640 ms ranking residents, 21.727 ms applying detailed rigs and 13.987 ms posing them. The largest write in that frame took 5.443 ms, changed the basis and kept the look. Three templates uploaded. The CPU 0 bracket recorded 30 ms of steal.

Each retained write has a separate start and length, independent of which resident took longest overall. The Linux sampler reports observations and gaps for that interval. Check repeated physics steps and resident ranking next. The original hitch is unresolved.

## Crowd conversation height · 2026-12-29

[Game captures](docs/reports/crowd-conversation-height.md) against ed172da. In 384 ticks at 60 Hz the pair's vertical pupil codes leave centre at tick zero, before the neck starts at 50 ms. Pitch first reaches a full encoded step at tick four. The eye anchors at 1.501 and 1.662 m imply 6.89° elevation. Both shared heads previously stayed level. The first trial rounded to ±7.16° and mirrored on 295 of 344 ticks from tick 40. At 60–85% neck contribution and different settling rates, the shorter person looks up 4.30° and the taller one down 5.73° between nods. The rounded values never mirror in this sample, though only 41 ticks deviate from that dominant pair.

The elevation mode of `res://devtools/crowd_face_preview.gd` holds a head about 180 px high. Pupil movement changed upper and lower eye samples by at least 13 luma levels without moving the mouth. Opposite inclinations of 0.075 rad moved the lip shadow by 4.44 and 6.81 px across the two templates. The slot test exercises 9,912 slot writes across all seven lateral gaze codes. Pitch stops at 0.225 rad, and small pupil offsets can round to zero. The nearest 16 eligible shared speakers use the existing shortlist. A partner changing posture later in the update can leave eye height a frame behind. Outdoor occlusion and reciprocal matching in groups remain open.

In the fourth unpaired profile compare luma at x 407 minus x 404 over y 164–177 and again 128 rows down. Mean contrast fell from 100.2 to 78.8 with the new cross sections, then measured 79.2 with the softer tip. That last adjustment shifts just nine pixels in the revised row by over five levels. It offers little improvement on its own. The 100 hair vertices clear both ear rims across 72 tested combinations of style, side, yaw and pitch.

A reconstruction of the 128-speaker grid in the [previous probe](#crowd-speaking-jaw--2026-12-29) counts 400 loop visits and 368 separation checks for the first 16 partner searches. Skipping candidates whose distance from the camera rules them out brings these to 236 and 192 with identical matches in this layout. The headless PeopleSystem replay checks that 128 remain submitted on every tick. Timings include visibility, ranking, animation and submission. Each column is a run in order, with 60 warmup ticks then the median of 480 ticks in ms.

| Speaking | Previous | Revised | Revised | Previous |
|---|---:|---:|---:|---:|
| 0 | 1.691 | 1.446 | 0.931 | 1.318 |
| 8 | 1.540 | 1.792 | 1.133 | 1.534 |
| 128 | 2.037 | 2.606 | 1.492 | 2.260 |
| 0 repeat | 1.687 | 1.241 | 1.137 | 1.368 |
| 8 repeat | 1.414 | 1.492 | 1.421 | 1.338 |
| 128 repeat | 2.122 | 2.567 | 1.918 | 1.823 |

The first control overlapped the end of the street renderer process. The fastest and slowest all-speaking medians both came from the revised build. Its mean of two medians fell by 0.100 ms on the first comparison and rose by 0.270 ms on repeat. No consistent CPU saving.

The eight-speaker case hit 243.585 ms before and 355.561 ms after. The revised idle case peaked at 202.949 ms and the all-speaking case at 324.708 ms. These were isolated script updates with no renderer, physics step or simulation client in the measured interval. Their causes were unsampled. On repeat every peak was below 57 ms. A third comparison with FrameProbe and 2 ms Linux sampling peaked at 46.776 ms with nobody speaking. Ranking used 24.554 ms with a 40.37 ms gap between samples. At eight speakers a 30.383 ms update had 24.987 ms in poses and 30 ms of CPU steal in the surrounding interval. The peaks do not reliably follow an activity or function.

For the graphics probe, 128 residents face targets 45 cm left or right and 26 cm up or down at 1.25 m during a speaking beat. They hold still as the camera moves. Four warmup draws precede ten synchronous draws with readback at 1600 × 900 per configuration, then repeat in reverse order. Both revisions keep identical draw and primitive totals. The Linux VM uses an EPYC 9V74 with four CPUs of quota, Godot 4.5.2 and Vulkan llvmpipe. Software rendering on this host gives no hardware timing for an M2 or MacBook Neo.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,022.2 (890–1,455) | 1,110.8 (900–15,025) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,546.5 (1,320–2,336) | 1,557.0 (1,315–10,264) | 25 | 1,313,290 |

Laptop rose 8.7% in the first comparison and Medium rose 0.7%. On a second Laptop comparison, again in both orders, the median rose 0.6% from 1,082.6 to 1,088.7 ms. The revised build was slower in all four Laptop pairs. The large outliers and spread make the size of the penalty uncertain.

The one-minute headless traces below use the unchanged 100 ms limit. Street counts are peak visible and crowd counts are minimum submitted.

| Route | Frames | People | Peak ms | Result |
|---|---:|---:|---:|---|
| Street | 8,501 | 37 | 115.236 | FAIL |
| Street repeat | 8,520 | 37 | 107.515 | FAIL |
| Crowd | 6,893 | 128 | 133.697 | FAIL |
| Crowd repeat | 6,937 | 128 | 113.469 | FAIL |

Street p99 was 13.888 and 14.928 ms. Both runs also exceeded the separate 60 ms people limit, at 94.4 and 90.7 ms. On the repeat, frame 4,178 spent 90.272 ms on the first shared pose. All 34 interior samples showed the main thread runnable or running. There were no page faults or quota throttles. CPU 1 accumulated 90 ms of steal across the 92.017 ms bracket. These overlapping counters cannot be subtracted from the measured times.

The first crowd peak spent 46.067 ms on poses and 21.647 ms packing results. Its bracket includes 130 ms of CPU steal. The second included 27.149 ms of poses and 20.538 ms of thread queue time. None of the samples establishes the cause of the historic 255.7 ms pause.

For a control on the same host I switched the CPU set from 0,1,3,4 to 0–3 for both revisions. The previous street build peaked at 158.730 ms over 8,550 frames and the revision at 43.372 ms over 8,641 frames. Both had 37 visible at peak. In reverse order the revised crowd reached 163.834 ms over 5,877 frames and the previous crowd 99.991 ms over 6,580 frames, each with at least 128 submitted. Only the revised street and previous crowd met the strict limit. On the revised crowd peak, person 33 spent 141.492 ms in pose. The sampler left 133.064 ms between reads and CPU 1 recorded 150 ms of steal in the frame bracket. No quota throttle was recorded there. The precise cause remains unresolved.

## Crowd speaking jaw · 2026-12-29

[Five-metre game captures](docs/reports/crowd-speaking-jaw.md) against 511f91b. To measure a lip shadow, average luma over three columns. Take the darkest relative dip across three rows, using the mean three rows above and below as the local reference. Report the median over nine placements displaced by up to one pixel on either axis.

| Image | First | Second | Third |
|---|---:|---:|---:|
| MOT17-09 at 4.1, 4.2, 4.4 s | 0.564 | 0.256 | 0.574 |
| MOT17-02 at 12.9, 13.2, 13.3 s | 0.283 | 0.373 | 0.457 |
| Fourth front crop, previous, first opening, revised | 0.304 | 0.687 | 0.631 |
| Fifth front crop, previous, first opening, revised | 0.443 | 0.800 | 0.744 |

The darkest two mouths still exceed these samples. Wider filtering also weakened the second face from 0.396 to 0.267. Exposure, angle, motion and compression differ. These are observations from two short turns, too few to define a target.

In the speech mode of `res://devtools/crowd_face_preview.gd`, compare the shadow centroid at the centre and five pixels to each side. The centre dropped 1.15, 1.38 and 0.96 px below the sides on the first trial. Relaxing the lip corners and smoothing the open seam brought this to 0.39, 0.44 and 0.15 px on the three templates. Eye and return changes were zero. In the native Laptop profiles, 49, 49, 39, 19 and 47 pixels moved by more than six luma levels in crop rows 64–73. None did in rows 0–53.

For each of three 480-tick turns at 60 Hz, the detailed and shared jaws crossed 5% opening on the same 169, 167 and 165 ticks respectively before packing. The previous shared rig never opened. The largest four-bit hinge error was 0.00270 rad rounded up. The slot test covers 340 arm and aperture combinations. On the paired replay, the two jaws exceeded 5% on 134 and 132 ticks. No tick had both open. The search takes the first 16 eligible crowd speakers in camera distance order within the existing shortlist. It checks rooms indoors. It can miss obstructions outside, and groups need not pair reciprocally. Unmatched speakers keep their individual clocks.

On Linux with Godot 4.5.2, submit 128 shared residents to PeopleSystem at 60 Hz. Use a grid of 64 pairs, 60 warmup ticks and 480 measured ticks per case in each run. These headless timings include visibility, ranking, animation and submission. Entries are medians in ms, in execution order.

| People talking | Previous | Revised | Revised | Previous |
|---|---:|---:|---:|---:|
| 0 | 0.889 | 1.057 | 0.945 | 1.320 |
| 8 | 0.870 | 1.126 | 1.074 | 1.098 |
| 128 | 1.043 | 1.609 | 1.442 | 1.302 |

The all-speaking case adds about 0.35 ms comparing the means of the two medians. The worst individual tick was 62.486 ms with eight speakers on the first revised run, 5.065 ms on the repeat. This probe did not sample scheduler counters. The worst case merits a separate look at how many candidates are visited per speaker.

The [128-person render probe](#crowd-nose-and-lips--2026-12-28) holds everyone in a speaking turn at phase 0.31. The camera moves while the poses stay fixed. Four warmup frames then ten synchronous draws with readback at 1600 × 900, repeated in reverse order. The machine is a Linux EPYC 9V74 VM with four CPUs of quota and Vulkan llvmpipe. These include software rendering and readback. They cannot predict M2 or MacBook Neo frame times.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,109.3 (895–21,022) | 1,095.6 (886–15,551) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,325.0 (1,120–8,297) | 1,415.0 (1,268–8,781) | 25 | 1,313,290 |

The Laptop median decreased 1.2%. Medium increased 6.8%, and a separate Medium repeat in both orders increased 6.6% from 1,258.8 to 1,341.6 ms. Large readback outliers on both revisions and shared CPU time limit the estimates. A trial baking jaw weights into unused head segment data still cost 7.3% over its matching Medium control. It changed just one channel level on one pixel over nine enlarged speech captures, with no clear performance benefit. We kept the simpler shader path. Crowd density, geometry and draws stay fixed. Medium cost still needs work.

One-minute headless traces with the original 100 ms limit gave mixed results.

| Run | Frames | People | Peak ms | Result |
|---|---:|---:|---:|---|
| Street walk | 8,545 | 37 peak | 111.261 | FAIL |
| Street repeat | 8,492 | 37 peak | 91.623 | PASS |
| Crowd | 7,930 | 128 minimum | 123.863 | FAIL |
| Crowd repeat | 7,891 | 128 minimum | 64.737 | PASS |

Street p99 was 12.710 ms and 14.505 ms. The first peak at frame 1,113 spent 36.993 ms in people, 20.467 ms in environment and 14.300 ms in world processing. Seven physics steps used 7.593 ms. The second peak had only 0.164 ms of people processing and 25.083 ms of physics.

The first crowd peak included 51.459 ms of visibility and 22.390 ms of ranking. The sampler missed 90.769 ms spanning those stages, with 40 ms of CPU steal and 85.011 ms counted as thread execution within that gap. Those counters overlap. No quota throttles were observed there. The repeat spent 0.735 ms in visibility at its peak. Neither run isolates a cause for the historic 255.7 ms frame.

## Crowd gaze and part · 2026-12-29

[Five-metre comparisons](docs/reports/crowd-gaze-and-part.md) against 3932aac. On the five adult crops at tick 122 (Medium, 1600 × 900, 42° vertical, yaw −0.13 radians), compare the strength of each eye and the mouth. Use the darkest relative dip in three adjacent rows, relative to the mean three rows above and below. Average across three columns for each eye and five for the mouth. Take the median across nine placements shifted by up to one pixel each way, then across faces. The last column uses the ratio on each face before taking medians.

| Source | Mean of the two eyes | Mouth | Mouth / eyes |
|---|---:|---:|---:|
| Seven crops from two street clips | 0.448 | 0.292 | 0.648 |
| Front, previous | 0.704 | 0.371 | 0.494 |
| Front, revised | 0.667 | 0.372 | 0.549 |
| Reverse, previous | 0.547 | 0.171 | 0.325 |
| Reverse, revised | 0.469 | 0.172 | 0.397 |

The video samples are MOT17-02 at 12.9, 13 and 13.2 seconds and MOT17-09 at 4 seconds (two walkers), 14.9 and 15.2 seconds. Repeated walkers, glasses, scale, compression and different exposures limit the comparison. Most of the change at native size is in the eyes. A first trial washed out the darker face at 180 px per head, leaving only 0.08 iris contrast and 0.04 brow separation. Scaling the reflected light with projected pixel width restored iris contrast to 0.20–0.26 across the two templates. Inverting only bit 29 moved the inner brow 2.03–2.33 px and changed pupil luma by less than 0.005. The slot test exercised 64 expression codes in each of seven successive clothing and frame configurations, including a return to zero.

On the first street column the same eye measure changed from 0.412 to 0.418 and the lip dip from 0.236 to 0.265. Sample centres were (51,65), (67,65) and (59,83) in each tile. This single case shows how much the lighting and pixel placement matter.

At 180 px per head the neutral lip dip 16 px either side of centre rose from 41% to 47% of the centre dip. At 20 px it fell to 17–18% of centre. On the frontal walk, the mean lip dip increased from 19.04 to 19.94 luma levels. The 22 frames still have 21 with distinct nose and mouth shadows. At tick 117 the nose dip stayed just below eight levels (7.75 to 7.85), while the mouth went from 11.86 to 13.02. All 15 preview modes passed after correcting a confound in the beard check. The old pair of seeds changed brow height and gave 1.34 levels of eye difference. Seeds 4 and 870 match outside the beard bits and gave zero at the same threshold.

For the crown, divide twice the sum of horizontal times vertical luma gradients by the sum of both squared gradients. Use centred differences in the 56 × 16 patch starting at (372,136), excluding its border. In the previous render opposite parts were identical within that patch. Now the signed value changes from −0.44 to +0.75 for short dark hair, −0.63 to +0.81 for short red hair, −0.55 to +0.55 for dark curls and −0.55 to +0.51 for red curls. On MOT17-09 at 5.8 s, adjacent 17 × 13 patches at (329,76) and (347,76) gave +0.25 and −0.45. On MOT17-02 at 12.9 s, 9 × 7 patches at (512,212) and (522,212) gave +0.73 and +0.04. Local direction varies within a single head. Reversing the overall sweep still leaves the game locks too uniform.

The left temple still has a straight edge. In the side −1 preview at 180 px per head, take the largest rightward increase in luma within x=398–433 on each row from 102 to 128. The RMS distance in x from a linear fit was 0.29 px for the short cut and 0.25 px when tied, for both dyes. Curls gave 1.10–1.13 px. Look for the return towards the ear in profile and during a turn before changing the shape.

The [128-person render probe](#crowd-nose-and-lips--2026-12-28) uses four warmups and ten synchronous draws with readback at 1600 × 900. Linux EPYC 9V74 with four CPUs of quota, Vulkan llvmpipe and Godot 4.5.2. Repeat both orders and pool 20 samples per revision per preset.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 984.3 (899–1,344) | 932.8 (779–1,295) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,216.0 (1,046–1,559) | 1,213.0 (1,061–1,461) | 25 | 1,313,290 |

The Laptop median fell 5.2% across both orders. Running the previous version first gave 967 ms before and 877 ms after. Reversing the order gave 997 and 1,015 ms. The pooled Medium median was within 0.3%, with 1,228 and 1,216 ms when starting on the previous build and 1,216 and 1,173 ms in reverse order. The spread and order effects prevent a speedup claim. Draw counts and submitted primitives stayed constant. Software Vulkan with readback cannot predict M2 or MacBook Neo frame rates.

The extra [headless walk](#complete-walk-intervals) **failed** its 100 ms check. Across 8,579 frames with 37 people visible at peak, p99 was 10.864 ms. Frame 299 took 135.944 ms including 42.556 ms of walk bookkeeping, 32.231 ms in the world update, 12.818 ms on people and 5.330 ms over eight physics steps. The interior light interval within the world update took 26.207 ms. That interval includes a ray query every 200 ms. The sampler missed 40.448 ms across this part of the frame. The same vCPU reported 30 ms stolen and 40.074 ms of main thread runtime in that gap. Those counters overlap. Neither a slow ray query nor a VM pause can be isolated from this sample.

The stress minute passed with all 128 submitted in every one of 8,436 frames. The peak reached 70.342 ms, including 44.528 ms on people and 21.493 ms of that in visibility.

An unchanged walk repeat passed in 8,573 frames with 37 visible at peak and p99 12.230 ms. Frame 5,350 reached 86.575 ms. This time the interior check did not run. Four physics steps took 54.896 ms with 15.034 ms in the people physics scan and no body writes. The sampler missed 47.033 ms. Keep both runs. They leave the historical 255.7 ms hitch unresolved.

## Crowd temples and jaw · 2026-12-29

[Five-metre renders and feedback](docs/reports/crowd-temples-jaw.md) against 0de856d. Use the first five walkers from `people_five_metres.gd` at tick 122, 1600 × 900 and 42° vertical field of view. For profiles, Laptop, sun, yaw 1.38 radians. Each 112 × 126 crop starts 56 px left and 42 px above the projected eye.

In the first three profiles take 16 × 11 patches at (56,54), (56,55) and (57,70). Count pixels at or above each row’s midrange luma. Fit the decrease in count per row by least squares and take the median over nine placements shifted by ±1 px. The three slopes averaged 0.506 before, 0.527 on a rejected trial using a single hm08 slope per column, and 0.321 after. The detailed rig averaged 0.161. For comparison, the same measure on the 960 × 540 MOT17-09 frames at 6.5 and 4.4 s from (168,144) and (596,171) gave −0.636 and 0.027. On MOT17-02 at 12.6 and 12.9 s with smaller 11 × 8 patches from (511,235) and (513,234) it gave 0.060 and −0.083. The game still tapers faster. Lighting, scale and pose limit comparison.

On both adult templates, compare the six lateral lower cheek normals against the detailed rows at 16% and 17.7% of head height, interpolating by angle and rest height. Mean error fell from 9.42° to 2.27°. The surface samples run once when building the template. Each ear still uses 13 vertices and 18 triangles. At 230 mm scale its sharpest corner opened from 74.9° to 93.7° and its longest segment shortened from 35.4 to 32.7 mm. On the same three profiles, mean 8-bit luma in 5 × 5 ear patches centred at (50,49), (45,49), (49,62) went from 119/50/73 to 95/32/53 on the first combined trial. After review, tilting the recess towards the light restored 115/47/72. The detailed ears gave 111/57/83. The first two centres remain 19 levels below the upper rim, compared with two levels on the visible ear in MOT17-09 at 6.5 s.

All 15 `crowd_face_preview.gd` modes passed. At 180 px per head the first temple trial changed short-to-tied retreat from 0.60/0.80 px to 1.70/−0.05. Keeping the parting at the temple and taking up more slack gave 1.65/0.40 px with zero sky gaps. The original frontal walk resolved separate nose and lip shadows on 21/22 frames against 22/22 before. At tick 117 the centre estimate moved from x=402 to x=403. Holding x=402, the nose dip was 13.15 before and 13.20 after. Holding x=403 it was 7.52 and 7.75, both below the 8-level threshold. Lip contrast fell from 14.16 to 12.63 at x=402 and from 13.97 to 11.86 at x=403. The mean lip dip over the walk fell from 21.38 to 19.04 levels. Retain this as a separate check of mouth readability.

The [128-person render probe](#crowd-nose-and-lips--2026-12-28) uses four warmups and ten synchronous draws with readback at 1600 × 900. Linux EPYC 9V74 with four CPUs of quota, Vulkan llvmpipe and Godot 4.5.2. Repeat both orders and pool 20 samples per revision per preset.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 915.0 (647–1,171) | 859.7 (724–1,265) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,034.9 (909–1,349) | 1,112.1 (929–1,278) | 25 | 1,313,290 |

Laptop’s pooled median fell 6.0% and Medium’s rose 7.5%. With the previous build first, medians went from 935 to 888 ms and 1,015 to 997 ms respectively. With the revision first, previous and revised medians were 766 and 803 ms on Laptop and 1,037 and 1,155 ms on Medium. Both changed direction with order. The possible Medium cost needs a hardware GPU check. The software readback timings cannot predict M2 or MacBook Neo frame rates.

Both [headless minutes](#complete-walk-intervals) passed. The Laptop walk recorded 8,659 frames with 37 visible at peak and p99 9.601 ms. Its 57.693 ms peak included 33.572 ms on people and 11.471 ms in physics. The stress run submitted all 128 people on each of 8,576 frames. Its peak was 71.077 ms with 58.215 ms on people. The historical 255.7 ms pause remains unresolved.

The peak stress frame spent 31.942 ms on crowd poses, including 15.812 ms posing resident 26 in the batch. Over 73.14 ms the main thread recorded 56.23 ms running and 14.41 ms queued. A 14.70 ms gap in sampling and migration between CPUs prevent finer attribution. The new jaw samples run when creating the templates, outside pose updates.

## Crowd hairline and shoulders · 2026-12-29

[Five-metre images and limitations](docs/reports/crowd-hairline-shoulders.md) compared with 012ecba. Repeat the first five walkers in `people_five_metres.gd` at tick 122, 1600 × 900, 42° vertical field of view. Each crop starts 42 pixels above the projected eye.

For both shoulders in front and reverse light on Medium, measure the largest outward contour step between adjacent rows 90–121 at least 32 px from centre. Require two adjacent pixels differing by over 12 levels in any channel from that side’s median background at 65–74 px. The mean peak step fell from 5.15 to 2.05 px and the count reaching 4 px fell from 17/20 to 0/20. The detailed rig averaged 3.05 px with 4/20 reaching 4 px. The blue polo in MOT17-09 at 4 s gave 3 and 4 px and the unobstructed side of the purple jacket in MOT17-02 at 12.9 s gave 4 px. Garments and image scales differ. The first revision had the same mean but left a 19-row vertical edge on the red sleeve from behind. The final slope leaves eight rows.

Measure the maximum positive adjacent-row jump in luma (0.299 R + 0.587 G + 0.114 B) per column within ±8 px of centre, using row intervals [26,40), [28,40), [38,51), [29,41) on four foreheads. Across 68 columns, the median fell from 60.5 to 45.8 in front light, 42.1 to 33.2 in reverse and 21.0 to 13.2 in shade. The detailed rig measured 37.0, 23.1 and 14.0. In front light 51 columns exceeded 55 levels before, 15 after and nine on the detailed rig.

In 13 × 13 patches divide the mean of those column peaks by the mean column range. At 960 × 540, MOT17-02 at 12.9 and 13.2 s from (516,214) and (517,215) gave 37% and 28%. MOT17-09 at 14.9 and 15.2 s from (227,104) and (126,87) gave 32% and 31%. For walker two, starting six pixels left and 16 above the projected eye, the ratios went from 59% to 48% in front, 59% to 38% in shade and 60% to 55% in reverse. The long-lens `parting` check in `crowd_face_preview.gd` uses dark dye at 800 × 450 and about 180 px per head. The peak step was 35.6–37.0 over spans of 124–129 levels on the two templates and seeds.

Sample the sagittal profile at rest every 1% of head height from 4% to 36% above the chin. Against the corresponding detailed mesh, mean absolute depth error fell from 1.32 to 0.85 mm and 1.72 to 0.69 mm on the two templates. The upper lip at 21% now projects 3.27 and 2.54 mm beyond the hollow at 26%. Both lip and nose were distinguishable in 22/22 sampled walk frames.

The [128-person render probe](#crowd-nose-and-lips--2026-12-28) uses four warmups and ten synchronous draws with readback at 1600 × 900. Linux EPYC 9V74 with four CPUs of quota, Vulkan llvmpipe and Godot 4.5.2. Repeat both orders and pool 20 samples per revision per preset.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 832.3 (702–1,096) | 893.7 (762–1,129) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,194.8 (1,067–1,485) | 1,194.6 (1,059–1,445) | 25 | 1,313,290 |

The pooled Laptop median rose 7.4%. Medium moved less than 0.1%. With the previous build first, median times went from 861 to 844 ms on Laptop and 1,211 to 1,149 ms on Medium. With the revision first, the previous and revised medians were 789 and 945 ms on Laptop, 1,158 and 1,221 on Medium. The order reverses the direction on both presets. The possible Laptop cost needs a repeat on a hardware GPU. This synchronous software rendering and readback test cannot predict M2 or MacBook Neo frame rates.

The first of the [headless minutes](#complete-walk-intervals) failed the optional 60 ms people limit. The Laptop walk covered 8,638 frames with 37 visible at peak, p99 9.691 ms and maximum 86.819 ms (frame 427, 47.123 ms on people). A different frame, 1,678, took 66.325 ms including 63.806 ms on people. Two detailed poses took 49.228 ms, including 25.945 ms on the upper body. In the 69.31 ms window, Linux recorded 66.66 ms of main-thread runtime, no queue time, faults or quota throttles, and six 10 ms steal ticks on CPU 1. These counters overlap. They cannot separate guest work from host delays or attribute the stall to a particular pose operation.

The immediate repeat and stress run passed. The repeat recorded 8,693 frames with 37 visible at peak and p99 9.286 ms. Its 25.282 ms peak included 0.307 ms on people and 0.199 ms in physics. The stress run submitted all 128 people on each of 8,627 frames. Its peak was 51.352 ms with 49.523 ms on people. The historical 255.7 ms pause remains unresolved.

## Crowd posture and long hair · 2026-12-29

[Five-metre captures and limitations](docs/reports/crowd-temple-edge.md) against 0f8b709. For both five-person casts in `people_five_metres.gd`, advance straight at 1.49226 m/s or stand outdoors at 60 Hz. For ticks 87–181 transform the rest point (0, eye height, −10 mm) with the detailed head joint. Measure the absolute forward difference to the shared eye pivot with the same root travel and height and girth scales. The new estimate includes the shader’s saturated chin displacement, (1 + 1.3 × bend) percent of template stature times the depth scale. This isolates forward placement. It excludes vertical error, lateral sway and facial shape.

| Sample | Median before → after | 95th percentile before → after |
|---|---:|---:|
| 950 walking poses | 18.73 → 3.30 mm | 54.50 → 9.20 mm |
| 950 resting poses | 18.68 → 3.39 mm | 54.50 → 9.21 mm |

For a separate calibration, vary 28 adult seeds at every other age from 58 through 90 and sample four walking poses each. The 95th percentile fell from 93.29 to 16.10 mm. A first trial with four bend steps per unit stoop reached 17.47 mm. The final factor of 3.8 approximates the measured slope of 5.04% of stature per unit stoop with 1.3% spacing. The four positions saturate for strong stoops.

Run `res://devtools/crowd_face_preview.gd` at 800 × 450 with an output directory and `posture`. With a fixed profile camera at five metres, successive bends moved the hair edge by 0, 5, 10, 15, 0 px on one adult and 0, 5, 9, 14, 0 px on the other. Both shoe edges stayed fixed. Recentring the dye profiles on the forward chin restored the original sampling patches. All 14 render checks passed, including the original chin limits after changing the bend to a smooth curve.

The [128-person render probe](#crowd-nose-and-lips--2026-12-28) uses four warmups and ten synchronous draws with readback at 1600 × 900. Linux EPYC 9V74 with four CPUs of quota, Vulkan llvmpipe and Godot 4.5.2. Repeat both orders and pool 20 samples per revision per preset.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 855.2 (686–1,112) | 810.7 (675–974) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,043.1 (925–1,267) | 1,115.9 (926–1,378) | 25 | 1,313,290 |

The pooled Laptop median fell 5.2% and Medium rose 7.0%. With the previous build first, the medians went from 879 to 777 ms on Laptop and 1,019 to 1,147 on Medium. With the revised build first, the previous and revised medians were 783 and 823 ms on Laptop, 1,090 and 1,088 on Medium. The ranges overlap substantially. The possible Medium cost needs another check on a hardware GPU. This Linux software renderer cannot establish M2 or MacBook Neo performance. The hand now uses 45 vertices instead of 48 at the same 86 triangles. The bend adds vertex arithmetic without adding instances or draw calls.

Both [headless minutes](#complete-walk-intervals) passed. The Laptop walk recorded 8,635 frames with 37 visible at peak and p99 9.364 ms. Its 66.178 ms peak included 23.788 ms on people and 17.726 ms in physics. The stress run submitted all 128 people on each of 8,581 frames. Its peak was 58.853 ms with 51.477 ms on people. The surrounding 61.43 ms sample window recorded 49.46 ms running and 11.78 ms queued on the main thread. There were no page faults or quota throttles in that window. The historical 255.7 ms pause remains unresolved.

## Crowd lip shadow · 2026-12-29

[Five-metre images and two street clips](docs/reports/crowd-lip-shadow.md) compared with d2f15b4. Repeat the previous [parting probe](#crowd-parting--2026-12-29) at 180 pixels per head height. For each column use the last row of dye difference above five luma levels. Search columns 378–422 for the lowest three-column mean, then take the smaller rise 18 px either side. The weaker slope helps distinguish a point from a broad lock.

| Hair and seed | Previous rise, px | Revised rise, px |
|---|---:|---:|
| Short 140 | 3.67 | 1.00 |
| Short 9 | 5.67 | 3.00 |
| Curly 140 | 7.33 | 5.00 |
| Curly 9 | 7.00 | 6.67 |

Mean rise fell from 5.92 to 3.92 px. At the two measurement strips the edge still moves in opposite directions by at least 10 px. The render test uses the same eight-column strips as the parting check and compares the lower one with another 18 px farther out. The largest rise there fell from 8.38 to 5.38 px. At native scale in the [front panel](docs/screenshots/realism/crowd-lip-shadow-front.png), the smaller rise four pixels from the fourth peak went from 1.7 to 0.9 px using the previous method. In shade the first head has an ambiguous edge.

In expression mode, locate the rounded crease row as in the [expression check](#crowd-expression--2026-12-29). Compare the 4×4 luma patch at x 400, ten rows below the crease, with the mean of the patches five and fifteen rows below. Over five expressions the dip was about 1.4% before, 10.1–10.2% at a shadow strength of 0.32, 6.6% at 0.22 and 5.1% at the final 0.18. The mouth remained darker than the hollow by 13.7% of the lower lip brightness. The separate two-tone eye probe gave seam contrasts of 19.4% and 26.5%.

The two new render checks failed on the previous shading and root positions. In the frontal walk, the minimum lip contrast over the 22 frames was 16.5 luma levels before. Strengths 0.32 and 0.22 dropped it to 4.9 and 9.6 respectively. Only 18/22 and 21/22 frames retained clear lip and nose shadows. At 0.18 the minimum was 11.4 and all 22 frames cleared both thresholds again. The shadow still has less contrast margin in motion. All 119 focused tests and 13 final render probes passed. The signed fall across the fringe spanned 3.98–16.78 mm on a 230 mm head.

The 1600 × 900 street replay had 34 active and 20 visible on both runs. Take three two-row bands at y 489, 491, 493 and compare the centre band's Rec. 709 luma with the average of its neighbours. For the frontal view average columns 796–800. For the oblique view centre three columns at 810 for shared and 812 for detailed. The frontal dip went from −1.1% to +1.1% against +15.3% on the detailed reference. The oblique dip went from 2.1% to 3.0% against 9.5%. With one-pixel shifts in both axes the median revised oblique dip fell to 0.9%. This is a small change relative to alignment and lighting differences. The detailed face still has much more relief.

The detailed shade frame was byte-identical. Two 13-tick glances kept all yaw samples. The first and last rows of the fringe controls use identical dye, templates and pose. The dotted hairline above the ear persists through the oblique view. Check the temple against the face silhouette through a turn before further changes to colour.

The [128-person render probe](#crowd-nose-and-lips--2026-12-28) uses four warmups and ten synchronous draws with readback at 1600 × 900. One pair per preset on Linux EPYC 9V74 with four CPUs of quota and Vulkan llvmpipe, Godot 4.5.2. Laptop ran previous first, Medium ran revised first. The mesh edit changes existing vertex positions at build time and the shader reuses the existing mask.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 730.7 (664–897) | 763.3 (701–864) | 15 | 787,974 |
| Medium, 0.80 FSR2 | 988.9 (917–1,139) | 991.7 (902–1,117) | 25 | 1,313,290 |

The Laptop median rose about 4.5% and Medium about 0.3%. Ranges overlap. The earlier Medium increase still needs an independent hardware check. These are Linux software renders, with no evidence of a speedup or validation on M2 or MacBook Neo.

Both [headless minutes](#complete-walk-intervals) passed. The Laptop walk recorded 8,657 frames with 37 visible at peak and p99 8.930 ms. Its 54.148 ms peak included 10.747 ms on people and 1.949 ms in physics. The stress run submitted all 128 people on each of 8,670 frames. Its peak was 48.226 ms with 26.987 ms on people. The historical 255.7 ms pause remains unresolved.

## Crowd parting · 2026-12-29

[Game images and real street comparisons](docs/reports/crowd-parting.md) against 9841167. In the new parting mode of crowd_face_preview.gd the adult templates are fixed at 180 pixels per head. Age 17 disables stubble. For x 380–387 and 412–419 average the last row between 145 and 201 where changing dye moves luma by more than five levels. The seeds have the same expression. Larger values are lower.

| Cut and seed | Previous left / right | Revised left / right |
|---|---:|---:|
| Short 140 | 184.12 / 168.50 | 171.38 / 180.75 |
| Short 9 | 184.12 / 168.50 | 182.88 / 169.62 |
| Curly 140 | 181.75 / 191.88 | 181.75 / 193.00 |
| Curly 9 | 181.75 / 191.88 | 191.88 / 182.88 |

At native scale the fourth resident's lowest forelock moved from x 390 to 382.5 in front and 403.5 to 395.5 in shade. Three of four cuts previously peaked four pixels to the right of centre in front. Now the offsets are +3.5, +4, −4.5 and −3.5. Use the strongest positive vertical luma gradient over y −9 to +4 around (50,35), (159,35), (281,49), (386,39) in each 126 px front strip. For the fourth shade sample use (400,39). Smooth columns with weights 1,2,1. Locate each edge by weighting positive gradients within one row of the strongest, smooth across three columns again and average positions within two pixels of the deepest point and 0.24 rows of its value. A two-row gradient gives the same direction. This measures the visible lock, not the scalp part.

On the first head, compare the central 3×3 chin patch 22 px below the eye line to one six pixels towards the light. The anchors are (48,46) for detailed and (49,47) for shared. Mirror the reverse shot. Take the median ratio over nine one-pixel shifts. To check for a hard edge, take the strongest two-pixel rise between x −4 and +10 divided by the brightest value on each row 18–24 below the eyes, then the median.

| Light | Central chin / flank, previous → revised (detailed) | Two-pixel rise, previous → revised (detailed) |
|---|---:|---:|
| Front | 49 → 60% (80%) | 36 → 37% (23%) |
| Reverse | 81 → 62% (44%) | 51 → 36% (30%) |

The central fit started at 60%. At 87% with slightly stronger flanks the front ratio reached 67% but lip contrast was 0.2716 against a 0.27 limit. At 72% centre and 45% flanks, contrast was 0.2688. Front edge steepness remains a regression. In the street replay, the shadow below the mouth also remains weak. Across columns 57–62, mean luma on rows 84 and 89 minus rows 86–87 of each 125 px strip was +0.4 before and −0.8 after, against +16.9 detailed. Both runs had 34 active and 20 visible. The interior behind the walker streamed at different times.

All 131 focused tests and 13 render modes passed. The previous build failed the seed, root direction and chin checks and the new render control. At 230 mm head height the signed fall spanned 3.96–16.73 mm with 96 forehead contacts in tolerance. The 22-frame walking probe retained distinct lip and nose shadows. Both 13-tick glances kept the original yaw samples and the detailed shade frame matched byte for byte. Across the whole 1600 × 900 frame, 208 pixels in shade, 727 in front sun and 60 at 22 m changed by at least six luma levels. The five-metre images show the residual repetition better than the counts.

The [128-person probe](#crowd-nose-and-lips--2026-12-28) ran on a Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2 and Vulkan llvmpipe at 1600 × 900. Four warmups followed by ten synchronous draws with readback, repeated in reverse build and preset order. No change to the 20 floats per slot, geometry counts or population.

| Preset | Previous → revised median ms | Reverse pair | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 858.2 → 838.9 | 847.0 → 831.8 | 15 | 787,974 |
| Medium, 0.80 FSR2 | 976.7 → 1,026.6 | 1,025.2 → 1,060.5 | 25 | 1,313,290 |

Laptop medians fell around 2%. Medium rose 3–5% in both pairs, a possible cost to recheck. The ranges overlapped on both presets. The work adds a bit test and a displacement on the shared cap, with the chin fit done once per mesh. These are software measurements, with no validation on a laptop GPU, M2 or MacBook Neo.

Both [headless minutes](#complete-walk-intervals) passed. The Laptop walk covered 8,672 frames with 37 visible at peak and p99 8.116 ms. Frame 666 peaked at 51.256 ms with 9.605 ms on people and 4.849 ms across four physics steps. The stress run submitted all 128 people on every one of 8,689 frames. Its 37.138 ms peak included 24.994 ms on people, with 12.855 ms on visibility. The scratch street replay showed an ObjectDB exit warning on the previous build only. These samples did not reproduce or explain the historical 255.7 ms pause.

## Crowd expression · 2026-12-29

[Five-metre captures and street observations](docs/reports/crowd-expression.md) against 90d2339. The expression mode of crowd_face_preview.gd holds one face still at 180 pixels per head. Use the canonical female template with short hair, no glasses, skin 0.4, then change the seed after constructing the body. In each four-column strip at x = 388, 400, 412 measure the centroid of positive luma dips over rows 271–285 relative to patches five rows above and below.

| Corner lift in pixels | Lowered | Neutral | Raised | Difference between sides on the last two poses |
|---|---:|---:|---:|---:|
| Previous | 1.15 | 1.15 | 1.15 | −0.17, −0.17 |
| Crease only | −0.48 | 0.16 | 2.41 | −1.66, 2.19 |
| Full tint movement | −1.48 | 0.03 | 3.20 | −3.62, 4.00 |
| Revised | −1.20 | 0.05 | 2.79 | −2.90, 3.41 |

The revised centre stayed at y = 280.70–280.71. Between neutral and raised, mean luma in the 4 × 4 patches centred on x = 378 and 422 gained 5.00 and 3.70 at y = 229, lost 2.08 and 2.09 at y = 237 and stayed fixed at y = 221. At 54 px per head only one pixel above row 48 across the five crops varied by more than three display levels, versus 38 in rows 48–57. The lower lid responds, but at normal size the midface still looks stiff.

At tick 122 on Laptop in shade, use the 112 × 126 tiles centred on eyes five metres away at 1600 × 900 and 42°. Sample a 9 × 5 luma patch per mouth. In each outer three-column strip, weight the three inner rows by positive darkness relative to the mean of the top and bottom rows. Measure the absolute vertical difference between the two centroids. Detailed centres on the full 568 px strip are (67,63), (174,65), (295,79), (401,66), (528,77). Crowd centres are (63,63), (172,64), (294,78), (399,66), (524,76).

The median difference was 0.40 px detailed and 0.06 on the previous crowd. Moving the crease gave 0.41, moving all the tint gave 0.80 and the final result gave 0.69. The trials used the same light and pose. Ten MOT17 street crops of three walkers at 960 × 540 gave 0.71 px using the same patch. The samples cover 02 at 12.7, 12.9, 13.0 and 13.2 s, and 09 at 5.8, 6.1, 14.7, 14.9, 15.0 and 15.2 s. Head angles, scales and speaking differ. Matching a median cannot establish natural expression.

In the [street replay](docs/reports/crowd-expression.md) both runs had 34 active and 20 visible. At (798,487) use three-column strips centred four pixels either side and at the mouth centre. Weight rows 485–489 by positive luma dip relative to two rows above and below. Repeat one pixel to either side and take the median. Centre row minus mean outer row went from 0.24 to 0.31 px against 0.46 detailed. Signed right minus left tilt went from 0.01 to 0.49 against 0.37. The tilt overshoots and the one-pixel sensitivity ranges overlap. The detailed rig also relaxes one corner during the glance.

On Linux EPYC 9V74 with four CPUs of quota, Godot 4.5.2 headless, time 400 loops of begin and add on 128 adult female slots with fixed transforms, no commit or draw. Use appearance seeds 3001 + 23457i. Discard one block then take the median of seven. Repeat in reverse build order. Times in microseconds per 128 submissions include the loop.

| Slot contents | Previous | New packing alone | Reuse fixed words on gaze changes |
|---|---:|---:|---:|
| Same gaze | 87.9 / 89.3 | 102.3 / 88.4 | 91.6 / 90.7 |
| Cycle all seven gaze codes | 123.4 / 124.4 | 149.4 / 130.4 | 108.7 / 111.2 |
| Rotate all identities every frame | 118.3 / 114.5 | 134.8 / 126.7 | 130.3 / 143.5 |

The saving is specific to changing gaze. Replacing all occupants costs another 12–29 µs. All 32 expression codes fit the existing 20-float instance. The [128-person render probe](#crowd-nose-and-lips--2026-12-28) uses Vulkan llvmpipe at 1600 × 900, four warmups and ten synchronous draws with readback. Previous → revised medians in ms, then a repeat in reverse order.

| Preset | First pair | Reverse pair | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 707.8 → 783.6 | 761.0 → 721.7 | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,143.7 → 1,098.1 | 966.3 → 1,038.3 | 25 | 1,313,290 |

The order reversed the direction of the difference for both presets. All ranges overlap. This is software rendering on a Linux VM and cannot establish a gain on M2 or MacBook Neo.

All 131 focused tests and 12 render modes passed. The original renderer fails the blue word and expression checks. The frontal tracking check retained contrast in 22/22 walking frames. Both 13-tick glances retained their yaw samples. The detailed shade image matched byte for byte. Across the entire five-person shade frame, 30 pixels changed by at least six luma levels. The rear view and the 22 m frame each had zero at that threshold. The scratch street replay logged an ObjectDB warning on exit on both versions.

Both [headless minutes](#complete-walk-intervals) passed. The Laptop walk covered 8,660 frames, p99 8.645 ms, with 37 visible at peak. Frame 503 peaked at 66.318 ms with 7.560 ms on people and four physics steps. The stress run submitted 128 people on every one of 8,640 frames. Its 57.209 ms peak included 54.413 ms on people, with 23.249 ms on detailed poses and 17.554 ms on rigs. The surrounding sample window included 50 ms of CPU steal ticks. That counter cannot identify the cause of a specific slow stage. The historical 255.7 ms stall remains unresolved.

## Crowd ponytail · 2026-12-29

[Five-metre comparisons and street observations](docs/reports/crowd-ponytail.md) against 8102f0c. Same cast at tick 122, 1600 × 900, 42° field, 09:00. Laptop covers profile and oblique shade. Medium covers front, reversed sun X and rear. The suburb:7 street replay at 17:15 matches walk phase on a 61-year-old resident with silver hair. Both runs showed 20 people while the active count changed from 35 to 34.

At 1.75 m the detailed length in mm before the tip cap is 235 + 64 cos(2πk/43). For all 43 phases k compare the old fixed length at template seeds 11, 22, 33 and 44 to 276 mm for k ≤ 10 or k ≥ 33 and 194 mm otherwise. Median absolute differences went from 43/61/44/66 to 17 mm on each template. The worst went from 128 to 39 mm. The ponytail mode of crowd_face_preview.gd changes only dye to find the lowest visible row in enlarged profiles. At 180 px per head both shirt and hood gave row 274 for both phases on the previous build. For phases 24 and 0 the shirt now gives 291 and 352, the hood 291 and 355. The hood shifts the outer edge back 12 px. The two turn checks with packs do not establish clearance for every pose.

For the second profile, measure the median longest run of at least two pixels with all channels below 15 across the left 39 px of rows 80–89. For the silver street profile use rows 105–114, maximum channel below 145 and channel range below 12. For the outer edge take the first run of three pixels below luma 50 in columns 0–52 of the second resident, rows 53–95. Report the median row within one pixel of the leftmost extent. The jacket can hide the hair, especially from behind.

| At five metres | Dark width px | Silver width px | Outermost row in profile | Outermost row from behind |
|---|---:|---:|---:|---:|
| Detailed | 12 | 10.5 | 89 | 86.5 |
| Previous crowd | 3 | 5 | 65.5 | 67 |
| Revised crowd | 10 | 12 | 86 | 86 |

The lower edge still moves only 1 px over rows 80–95 in both views, against 3 px on the detailed rig. From behind the dark area remains joined to the jacket on all 22 rows from 83 to 104. The detailed rig shows a gap on 12.

For nose light, divide the brightest 3 × 3 mean luma 5–9 px below the eye line, x−4 to x+3, by cheek luma at x+8 to x+11 over the same rows. Use the median over ±1 px shifts of each anchor in the front tiles. Detailed anchors are (48,46), (40,47), (51,62), (43,50), (52,58). Crowd anchors are (49,47), (41,48), (52,62), (43,50), (54,57).

| Tip as % of cheek | 1 | 2 | 3 | 4 | 5 |
|---|---:|---:|---:|---:|---:|
| Detailed | 112 | 140 | 131 | 153 | 164 |
| Previous crowd | 98 | 61 | 77 | 77 | 55 |
| Revised crowd | 103 | 82 | 89 | 79 | 73 |

The [underside ratio](docs/reports/crowd-relief.md) in shade went from 0.56 to 0.55 against 0.51 detailed. In sun it worsened from 0.44 to 0.39 against 0.48. A 0.60 bridge weight lost nose contrast at tick 108. Reducing it to 0.45 raised the dip from 6.46 to 8.16 levels, restoring 22/22 walking frames above the test threshold. All 120 focused tests and 11 render modes passed. The 13-tick glance retained its angles. At 22 m just 36 pixels changed by six or more luma levels.

Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2 Vulkan llvmpipe, [128-person synchronous readback](#crowd-nose-and-lips--2026-12-28) at 1600 × 900. Four warmups then ten measured draws. Previous → revised medians in ms. Laptop ran previous first and Medium ran revised first, then each repeated in reverse order.

| Preset | First pair | Reverse pair | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 798.0 → 755.4 | 829.4 → 844.9 | 15 | 787,974 |
| Medium, 0.80 FSR2 | 1,101.1 → 1,083.7 | 1,093.5 → 1,123.9 | 25 | 1,313,290 |

Both presets ran faster in the first pair and slower in the second. The ranges overlap. The shared ponytail retains 27 vertices and now uses its existing UV for two conditional offsets. These software timings cannot predict performance on M2 or MacBook Neo hardware.

The [headless Laptop minute](#complete-walk-intervals) passed over 8,673 frames with 37 visible at peak. The p99 was 8.747 ms. Frame 282 peaked at 50.230 ms with 20.097 ms on people.

The separate 128-person minute **failed** the 100 ms limit. Across 8,664 frames the peak reached 102.751 ms. People took 68.544 ms, including 12.996 ms in visibility, 12.776 ms in near poses and 12.274 ms in crowd motion. Four physics steps included 21.334 ms in the people physics callback, with 384 of 512 body targets reused. The surrounding 110.897 ms sample window recorded no main thread queue time, one 10 ms CPU steal tick and a 17.577 ms sampling gap. That cannot establish the cause. The repeat passed with a 45.383 ms peak over 8,674 frames, 29.036 ms on people. Both submitted all 128 every frame. The historical 255.7 ms stall remains unresolved.

## Crowd hair roots · 2026-12-28

[Game captures against d8202f3 and video observations](docs/reports/crowd-hair-roots.md). On each shared head, sample columns 2–5 of the fringe where interpolated coverage reaches 0.5. Cast along the head's Z axis into the forehead triangles. Normalize distances to a 230 mm head height. The old curly edge stood 8.5–17.2 mm forward across 16 samples, mean 14.1 mm. The revised range is −2.3 to +0.7 mm, mean absolute distance 0.93 mm. All 48 revised samples across short, tied and curly cuts meet the 5 mm limit and both ear rims stay clear. The previous mesh fails the new test.

At 800 × 450 the temples mode of crowd_face_preview.gd scans rows 58–118 outward from the forehead, counting sky only where the silhouette resumes. Across six profiles at 180 px per head it counted 200 px before and zero after. Dye changes measured 0.55 and 1.30 px less temple coverage on tied hair than short hair, previously zero on both sides. Brow and ear patches stayed unchanged. At five metres the [six-row temple retreat](#crowd-temple--2026-12-28) went from 5/5/5 to 3/3/4 px. The detailed profiles measure 4/2/3.

For the cheek, take three-row mean luma 8–12 px below each eye. Over the 17 px leading up to the eye, divide the steepest three-pixel rise by the luma range. Median percentages on residents 1, 2, 3 and 5 follow. Hair covers the fourth cheek. Use the eye centres from the temple comparison and (537,56) detailed or (529,58) crowd for the fifth.

| Sunlit cheek | 1 | 2 | 3 | 5 |
|---|---:|---:|---:|---:|
| Detailed | 30.7 | 32.1 | 32.9 | 33.5 |
| Previous crowd | 30.2 | 46.1 | 35.1 | 44.7 |
| Revised crowd | 31.4 | 40.3 | 35.5 | 40.7 |

Extending the scan from three pixels ahead of the ear to the eye and 4–16 px below it highlights a tradeoff. The largest three-pixel rise on resident 1 increased from 23.7 to 32 display levels in the trial and settled at 27.7. On resident 3 the same figures were 32, 37 and 33.

All 118 focused tests and ten render modes passed. Two 13-tick glances retained their gaze angles. The detailed shade frame matched byte for byte. At 22 m, 27 pixels changed by at least six luma levels. The street replay retained all 20 visible walkers as the active count changed from 34 to 35.

Linux EPYC 9V74, four-CPU quota, Godot 4.5.2 Vulkan on llvmpipe. The [128-person probe](#crowd-nose-and-lips--2026-12-28) used four warmups then ten synchronous draws with readback at 1600 × 900. Each pair lists previous → revised medians in ms. The second run reversed the order. Laptop uses 0.75 FSR2 and Medium 0.80.

| Preset | First pair | Reverse pair | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop | 717.0 → 795.0 | 735.4 → 748.1 | 15 | 787,974 |
| Medium | 1,006.7 → 1,054.4 | 1,076.9 → 953.0 | 25 | 1,313,290 |

The first pair drew the previous Laptop and revised Medium first. Laptop took 10.9% and 1.7% longer. Medium took 4.7% longer then 11.5% less time. Ranges overlap in each pair. The 113-vertex cap, attributes and draw counts are unchanged. Tied roots add a conditional vertex offset. A Laptop slowdown remains possible. Software rendering cannot predict results on M2 or MacBook Neo hardware.

The [headless Laptop minute](#complete-walk-intervals) passed over 8,655 frames with 37 people visible at peak. The p99 frame took 8.331 ms. Frame 803 peaked at 56.424 ms. People took 22.681 ms including 10.630 ms on visibility. SimWorld took 9.448 ms and 0.411 ms went to the simulation client's process callback.

The first 128-person minute kept every resident for 8,640 frames. The underlying Godot test passed but the optional 100 ms wall limit **failed** at 108.011 ms. People took 94.938 ms including 37.662 ms preparing the crowd poses and 15.297 ms updating them. The slowest resident took 14.262 ms. The longest of six physics steps was 3.216 ms. The enclosing 110.630 ms sample window spanned two CPUs, 90.552 ms running and 19.229 ms queued. There were no cgroup throttles or faults. Only one sample fell inside the slowest resident's update.

The unchanged repeat passed with 128 submitted in all 8,657 frames, peaking at 53.612 ms with 40.538 ms on people. The 108.011 ms miss remains. Neither run isolates the earlier 255.7 ms hitch.

## Crowd temple · 2026-12-28

[Five-metre comparisons and video observations](docs/reports/crowd-temple.md) against ae02804. In each profile row locate the rising hair-to-skin luma edge by comparing the means of two pixels on either side. Use eye centres (77,46), (185,47), (301,60) for the detailed heads and (72,46), (179,48), (296,61) for the crowd, relative to the top of the row. Take the median edge position at 11–13 pixels above the eye, then at 5–7 above it. Over those six rows the horizontal retreat was 4/2/3 px on the detailed heads, 10/7/8 previously and 5/5/5 now. An independent review caught the repeated square tip on the first attempt. We shortened the tip, carried its neighbour forward, and moved the texture wrap to the back. The edge is still sharp. The median largest single-pixel rise over those nine rows on the first three profiles increased from 41/32/41 to 50/41/43 display levels.

An early revision had ten intersections with the ear rims across four shared heads and two settings for curls. The final test covers both rims in each setting. The original build fails the new width, tip height and slope checks. At a 230 mm head height, two points now span 15 mm along the upper rim. The outer ear still uses 13 vertices including the attachment and recess. Run crowd_face_preview.gd in temples mode with the render loop disabled at 800 × 450. Switching black hair to auburn at 180 pixels per head height changed the temple patch by 0–0.52 levels before and 8.45–43.62 after across the two adult cuts and both sides. The brow and ear samples stayed at 0.00.

The first broader ear looked hollow on the three sunlit heads. Measure centre brightness in 3 × 3 patches at (45,49), (155,50), (274,63) on the crowd row and (50,49), (158,50), (276,63) on the detailed row. Divide by the 80th percentile luma over the 5 × 4 patch starting three pixels left and six above the centre. This is sensitive to the pose, rim position and shadow.

| Inner ear as a percentage of upper rim luma | Curly | Tied | Short |
|---|---:|---:|---:|
| Detailed | 84 | 71 | 69 |
| Previous crowd | 80 | 45 | 59 |
| First broad rim | 34 | 23 | 31 |
| Revised crowd | 79 | 51 | 67 |

The first attached ear left six sky pixels in the curls probe, all on row 121. With the upper attachment level with its rim, the original probe recorded zero. The ten render modes passed along with 118 focused tests. The two 13-tick walking sequences reproduced identical gaze angles across revisions. At 22 m, 51 pixels changed by at least six luma levels in the 1600 × 900 frame. The street replay held all 20 visible people while streaming changed the total active population from 34 to 35.

Linux x86-64 EPYC 9V74 with a four-CPU quota, Godot 4.5.2 Vulkan on llvmpipe. The [128-person probe](#crowd-nose-and-lips--2026-12-28) repeats five appearances at 1600 × 900. Each median covers ten synchronous draws with readback after four warmups. Laptop ran previous first at 0.75 FSR2 and Medium ran revised first at 0.80.

| Preset | Previous median ms | Revised median ms | Draw calls | Primitives |
|---|---:|---:|---:|---:|
| Laptop | 810.7 | 847.9 | 15 | 787,974 |
| Medium | 994.1 | 1,213.3 | 25 | 1,313,290 |

In reverse order Laptop was 680.5 → 747.7 ms, Medium 1,084.2 → 1,053.2 ms. Laptop was 4.6% and 9.9% slower. Medium changed direction, from 22% slower to 2.9% faster. Ranges overlapped. The vertex count, shader, crowd submission and animation work are unchanged. These software measurements leave a possible Laptop regression open and cannot predict M2 or MacBook Neo performance.

On the first [headless minute](#complete-walk-intervals) Laptop saw 37 at peak over 8,668 frames, p99 9.235 ms, maximum 61.060 ms. Stress submitted 128 in all 8,644 frames but **failed** the optional 100 ms wall limit at 105.868 ms. The people update took 102.254 ms, including 33.176 ms on detailed poses and 65.919 ms on crowd poses. One resident accounted for 64.723 ms of pose time. Of six physics steps, the slowest took 0.482 ms.

The 107.24 ms sampling window recorded 105.06 ms of thread runtime and 100 ms of steal on vCPU 1. The 67.28 ms window around that resident included 70 ms of steal and 28 runnable samples. One interval of 2.28 ms recorded a jump of 60.81 ms of thread runtime and 60 ms of steal. Counter updates arrived in bursts. They cannot be subtracted from wall time to infer CPU cost. There were no page faults or cgroup throttles in the frame. This does not isolate the historical 255.7 ms hitch.

Both unchanged repeats passed. Laptop saw 37 at peak over 8,667 frames, p99 8.541 ms and maximum 47.938 ms. The second stress minute submitted all 128 in each of 8,658 frames. Its maximum was still a visible pause at 86.935 ms. This time 81.048 ms landed in leg posing for detailed people. The sampling window recorded 90 ms of steal. Both maxima need a repeat on dedicated hardware.

## Crowd orbit · 2026-12-28

[Five-metre captures](docs/reports/crowd-orbit.md) against 9690c96. The new slope test and the extended eyes mode in crowd_face_preview.gd both fail on the old revision. The 8 mm centred differences use the existing [hm08 facial depth data](game/assets/people/orbit.gd). The average deviation of ten vertex normals from these slopes fell from 15.06° to 6.92° and 15.58° to 7.09° on the adult templates. Child and toddler normals stayed unchanged.

On the shaded gallery the checked eye coordinates in each 112 × 126 crop are (57,47), (52,48), (58,61), (51,51), (61,58) for the crowd and (60,47), (52,48), (60,61), (54,50), (65,59) for the detailed models. Sample cheeks six pixels left and eight below. Measure standard deviation divided by mean in a 9 × 9 patch after 3 × 3 averaging. Take the median over one-pixel offsets on both axes, then over residents 1, 2 and 4 to avoid facial hair. The previous 2.67% rose to 3.48%, against 3.72% on detailed models. Adding baked shadows overshot at 4.84% and 5.30%, so the final test checks that lighting alone drives that gradient.

At 180 px per head, the lower lid five pixels below eye centre changed from 92.9–93.9% to 84.9–87.2% of cheek luma across four eyes. The first two trials failed the existing brow contrast check on the darker template. The final version keeps the original gaze, iris and brow checks.

We checked 13 walking ticks at five metres. The separate nose and lip shadow probe passed all 22 samples. In the separate 22 m test 32 pixels reached a change of six levels or more across the 1600 × 900 frame. The shared normals persist at a distance even as the eye detail fades. In the 17:15 street replay all 20 people remained visible.

Linux x86-64 EPYC 9V74 with a four-CPU quota, Godot 4.5.2 Vulkan on llvmpipe. The [128-person probe](#crowd-nose-and-lips--2026-12-28) repeats the same five appearances at 1600 × 900 with readback after four warmups. Each median covers ten draws. Laptop ran previous first at 0.75 FSR2 and Medium ran revised first at 0.80.

| Preset | Previous median ms | Revised median ms | Draw calls | Primitives |
|---|---:|---:|---:|---:|
| Laptop | 722.3 | 859.8 | 15 | 787,974 |
| Medium | 1,094.5 | 1,100.6 | 25 | 1,313,290 |

In reverse order Laptop was 902.2 → 900.4 ms and Medium 1,060.1 → 1,090.7 ms. The large initial Laptop difference did not repeat. Medium was slightly slower both times. The ranges overlapped. The revision adds arithmetic around the eyes and adjusts ten normals once per adult template, with no extra draws, textures or vertices. These software timings cannot establish performance on a laptop GPU, M2 or MacBook Neo.

The [headless minute](#complete-walk-intervals) on Laptop saw 37 people at peak over 8,642 frames, p99 9.394 ms, maximum 63.017 ms. The stress minute submitted all 128 every frame over 8,621 frames, with a 67.014 ms maximum including 27.922 ms of people physics callbacks and 22.820 ms of people processing. The 255.7 ms hitch remains unresolved.

## Crowd facial hair · 2026-12-28

[Five-metre captures](docs/reports/crowd-facial-hair.md) against 2fe71d3. Two new headless tests fail on the old code. They cover age and appearance flags and 120 uploads to one slot, including endpoint colours and both frame signs. The existing 20-float layout is unchanged. Encoding adds integer work when the appearance word changes. The flat skin varying gains one component and visible facial hair costs additional arithmetic. No extra textures, mesh surfaces or animation passes.

Run crowd_face_preview.gd in beards mode at 800 × 450 with the render loop disabled. At a fixed 180 pixels per head height, measure mean absolute luma changes from the bare face. The original failed with zero chin response. The first trial changed the throat by 34.94 levels and failed the new spill check. The final dark dye check gave the following changes on a 0–255 scale.

| Mode | Chin | Side of cheek | Lip | Eye | Throat |
|---|---:|---:|---:|---:|---:|
| Stubble | 4.44 | 1.33 | 0 | 0 | 0 |
| Trimmed | 21.65 | 0.01 | 0 | 0 | 0 |
| Full | 36.74 | 33.23 | 0 | 0 | 0 |

The first taper kept the mouth clear in the still but the moving probe fell from 22/22 to 19/22 distinct nose and lip shadows. Stubble darkened the patch just below the mouth by 5.57 levels. Tightening coverage around the lower lip restored 22/22 with zero measured change in this patch. A trial with a deeper crease failed the spill check by changing the lip itself by 6.90 levels. The dye, glasses, eyes, chin, scalp, collar and curl probes also passed. The three gallery frames matched the reviewed trial byte for byte and the detailed front view was unchanged.

Linux x86-64 EPYC 9V74, four CPUs of VM quota, Godot 4.5.2 with Vulkan on llvmpipe. The [128-person probe](#crowd-nose-and-lips--2026-12-28) repeats five resident appearances, one with a beard and one with stubble, at 1600 × 900. Medians cover ten synchronous draws with readback after four warmups. Laptop runs previous first with 0.75 FSR2, Medium revised first with 0.80.

| Preset | Previous median ms | Revised median ms | Draw calls | Primitives |
|---|---:|---:|---:|---:|
| Laptop | 811.8 | 836.0 | 15 | 787,974 |
| Medium | 1,065.3 | 1,177.4 | 25 | 1,313,290 |

In reverse order Laptop medians were 810.4 → 807.8 ms and Medium 1,118.6 → 991.1 ms. Both comparisons changed direction, with overlapping timing ranges. The counts stayed fixed at all 128 people with the same draw calls and primitives. These software measurements do not establish a speedup or predict M2, MacBook Neo or laptop GPU performance.

The first [headless minute](#complete-walk-intervals) on Laptop saw 37 people at peak in 8,631 frames, p99 9.681 ms, maximum 97.175 ms. Stress submitted 128 each frame for 8,573 frames and **failed** the optional 100 ms wall limit at 125.494 ms. Crowd drive took 35.137 ms and pose 28.824 ms. Five physics steps included 20.700 ms in people callbacks. The slowest resident spent 12.845 ms in drive. The sampling window logged 30 ms of CPU steal on the same virtual CPU with no cgroup throttling or major faults. The sampler itself lost 37 ms between readings. The cause cannot be assigned to one operation.

With the same simulation code and revised fragment shading, both repeats passed. Laptop saw 37 at peak over 8,683 frames with p99 8.625 ms, maximum 44.745 ms. Stress submitted all 128 over 8,669 frames with a 45.668 ms maximum, including 17.678 ms in pose. The 255.7 ms hitch remains unexplained.

## Crowd hair at the ear · 2026-12-28

[Five-metre comparison](docs/reports/crowd-hair-at-ear.md) against e1014c8. Count intersections of six outer rim segments per ear with long hair on each of four templates. The original had four per pose in all 84 cases. Neither revised parting had any across the same 21 yaw steps from −40/64 to 40/64 radians per template. The two new regression tests fail on the old code and pass on the revision. The clearance test covers neutral and both extremes. It checks the rims, leaving contact inside the ear unmeasured.

All four gallery views matched the reviewed revision pixel for pixel. The detailed profile was unchanged. The rendered collar, eyes, glasses, chin, curl and walk probes passed, including 22/22 moving frames with distinct lip and nose shadows. In 13 ticks of the separate glance, 314–364 pixels of the middle head and shoulders changed by more than six luma levels against the previous version. At 22 m just 207 pixels in the whole five-person frame changed by at least six levels.

Linux x86-64 EPYC 9V74, four CPUs of VM quota, Godot 4.5.2 with Vulkan on llvmpipe. The [128-person probe](#crowd-nose-and-lips--2026-12-28) repeats five resident looks, one with long hair, and measures ten draws with readback after four warmups at 1600 × 900. Laptop runs previous first with 0.75 FSR2, Medium revised first with 0.80. Times include software rasterization and readback.

| Preset | Previous median ms | Revised median ms | Draw calls | Previous primitives | Revised primitives |
|---|---:|---:|---:|---:|---:|
| Laptop | 844.7 | 814.7 | 15 | 789,510 | 787,974 |
| Medium | 1,189.1 | 1,083.8 | 25 | 1,315,850 | 1,313,290 |

All 128 submitted on both presets. The shared template uses the same 100 long-hair vertices and four fewer triangles per instance. The filtered lock shading costs extra fragment work on visible long cuts. Both timing ranges overlap. M2, MacBook Neo and comparable Linux laptop GPUs remain untested.

Both [minute traces](#complete-walk-intervals) passed the 100 ms wall limit. The Laptop walk had 8,645 frames, 37 visible at peak, p99 9.111 ms and maximum 65.762 ms. World processing took 34.195 ms and people 11.567 ms on that frame. Stress submitted 128 every frame for 8,629 frames. Its maximum of 46.249 ms included 33.478 ms in crowd buffering. The scheduler reported 50 ms of CPU steal around that frame, which cannot be assigned to any individual call. The 255.7 ms stall remains unresolved.

## Crowd backlighting · 2026-12-28

[Five-metre comparisons](docs/reports/crowd-cheek-light.md) against 492955e. The crowd material now uses the skin weight already computed by the shared shader. Backlighting adds work per light. The instance data, population, mesh, shadows and CPU simulation are unchanged. No screen-space subsurface scattering was enabled.

Run crowd_face_preview.gd chin at 800 × 450 with the render loop disabled. Skylight alone gives a mean cheek level of 53.8 and 31.0 under the chin. With a low rear sun at −14° pitch and 150° yaw, the cheek facing the light used to change by 0.0 and now gains 9.1 levels. The opposite cheek still changes by 0.0. This check failed on the original material. The eyes, collars, chin, glasses, curls and 22/22 walking frames passed with the revision. At 22 m, 185 pixels in the full frame changed by at least six luma levels.

Linux x86-64 EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2 software Vulkan on llvmpipe. The [128-person probe](#crowd-nose-and-lips--2026-12-28) uses 1600 × 900, FSR2 at 0.75 on Laptop and 0.80 on Medium. Each configuration measures ten draws with image readback after four warmups, previous first on Laptop and revised first on Medium.

Repeat in reverse order. Times are medians in milliseconds. Every draw submitted all 128 people.

| Preset | Previous | Revised | Previous in repeat | Revised in repeat | Draws | Primitives |
|---|---:|---:|---:|---:|---:|---:|
| Laptop | 755 | 809 | 852 | 782 | 15 | 789,510 |
| Medium | 1,027 | 1,034 | 1,109 | 1,162 | 25 | 1,315,850 |

Laptop reversed direction. Medium was 0.7% and 4.7% slower with the new material. Timing ranges overlapped in all four pairs. This small software sample cannot establish the GPU cost on M2, MacBook Neo or an equivalent Linux laptop. The street replay ended with an ObjectDB shutdown warning after all six views were saved. The preceding [minute traces](#crowd-necklines--2026-12-28) cover the unchanged simulation path. The 255.7 ms stall remains unresolved.

## Crowd necklines · 2026-12-28

[Five-metre comparisons and a rejected trial](docs/reports/crowd-collars.md) against 67c2738. A shader uniform and a local variable shared the name collar. Renaming alone restored curvature but left the template picking the neckline. The material now supplies the base of the neck and each instance already carries the cut. Repositioning four rows reduced the largest vertical step across the neck from 77.0 to 55.8 mm. Trunk builds still have 336, 336, 350 and 364 vertices including the head and ears. Outerwear moves 14 vertices per body. The shader adds a local edge treatment without more textures, per-frame CPU work or extra instance data.

Run test_crowd_collar_ring for the four templates. The old mesh had no row in the interval above neck height used by the vertex shader. All four now have one row with room below the jaw. In crowd_face_preview.gd collars mode at 800 × 450 with the render loop disabled, the old blue fabric began at row 219 across the neck on six closed tops. The centre now falls 12 px below the sides for tees, 21 for shirts and 8 for knits, hoodies and vests. Inspect both open layers visually because the lining is too pale for the dye check. A separate up-angle test catches shirt dye under the chin. All 13 focused headless checks passed.

Linux x86-64 EPYC 9V74 VM, four CPUs of quota, Godot 4.5.2 and Vulkan llvmpipe. The large images use a 1600 × 900 viewport and FSR2 at 0.75 on Laptop and 0.80 on Medium. The [128-person render probe](#crowd-nose-and-lips--2026-12-28) repeats the camera movement and order from the previous pass. Times below include software rasterization and image readback, with four warmups followed by ten measured draws each.

| Preset | Previous median (range), ms | Revised median (range), ms | Draws in both | Primitives in both |
|---|---:|---:|---:|---:|
| Laptop | 931 (793–1,234) | 822 (701–1,018) | 15 | 789,510 |
| Medium | 1,103 (975–1,310) | 1,204 (1,017–1,407) | 25 | 1,315,850 |

The medians moved in opposite directions and both ranges overlap. Hardware GPU cost, M2 and MacBook Neo remain unverified. In crowd_face_preview.gd the eyes, chin, glasses and curls checks passed and the walk retained readable nose and lip shadows on 22/22 frames. The detailed Medium front control was byte-identical. At 22 m, 552 pixels changed by at least six luma levels in the full image.

Both [one-minute headless traces](#complete-walk-intervals) passed. Laptop reached 37 visible in 8,636 frames with p99 9.225 ms. Frame 1,380 took 69.634 ms, including 25.333 ms physics and 2.114 ms people processing. The scheduler sample recorded 13.074 ms runnable wait. Stress submitted all 128 every frame for 8,605 frames. The 51.778 ms maximum included 34.531 ms of people physics, of which 11.909 ms went into body writes. These checks do not explain or resolve the earlier 255.7 ms hitch.

## Crowd nose and lips · 2026-12-28

[Matched five-metre renders and rejected trials](docs/reports/crowd-relief.md) against 5a64f9f. Four body templates keep the same geometry budget, instance layout and draw batches. Only the central vertex in one ring moves. The shared shader confines nostril and lip work to small patches on resolved crowd faces. There are no new textures or per-frame CPU operations.

Run test_facial_structure and compare the forward-most centre vertex between 0.26 and 0.46 head heights above the chin on corresponding detailed and crowd heads. All four previously failed. The largest depth error fell from 6.65 to 0.04 mm, and the largest vertical error fell from 10.90 to 0.23 mm. The two templates in crowd_face_preview.gd eyes mode failed the new separation check before the patch. At 180 pixels per head height the brightness ratio under the tip at the centre exceeded the brighter wing by −0.02 and 0.00 before, then 0.11 and 0.18. The walking check uses its original thresholds.

Linux x86-64 EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2. Five-metre renders use Vulkan llvmpipe at 1600 × 900, FSR2 at 0.80 on Medium and 0.75 on Laptop. Hardware GPU cost, M2 and MacBook Neo remain unverified.

The frontal 9 m walk in crowd_face_preview.gd (front, 800 × 450, disabled render loop) saw distinct nose and lip shadows on 22/22 frames before. A trial that faded the crease using horizontal UV derivatives passed the enlarged check but failed the walk at 16/22. Keeping a broad lip tint and reducing the hollow under the lower lip restored 22/22. The chin, curls and glasses render checks and 61 focused headless tests passed. The geometry test and the two-head rendering check both failed on the old code as intended.

A separate software render probe placed 128 posed walkers in eight rows at 7–17.5 m and moved the camera 14 cm with a 42° vertical field of view. With the render loop disabled, force a draw and read the 1600 × 900 image back each time. After four warmups, ten draws per configuration gave the following medians in ms. Laptop ran previous then revised, Medium ran in reverse order.

| Preset | Previous | Revised | Draws in both | Primitives in both |
|---|---:|---:|---:|---:|
| Laptop | 911 | 773 | 15 | 789,510 |
| Medium | 1,097 | 1,087 | 25 | 1,315,850 |

Timing ranges overlapped, with a 4,545 ms outlier in the first Laptop run. The software rasterizer, shader warmup, readback and shared VM preclude inferring a speedup or laptop frame rate. The detailed Medium front control was byte-identical. At 22 m only 25 pixels in the full frame changed by six or more brightness levels.

Both one-minute [headless checks](#complete-walk-intervals) passed. The Laptop walk peaked at 37 visible over 8,672 frames. The 99th percentile was 9.527 ms and the maximum was 44.819 ms. The stress test submitted all 128 on each of 8,630 frames. The longest frame measured 50.374 ms, including 47.980 ms for people. Its sampling window recorded 40 ms of CPU steal. These runs do not isolate or resolve the earlier 255.7 ms hitch.

## Crowd eyes · 2026-12-28

[Matched five-metre glances](docs/reports/crowd-lids.md) against 369a869. The crowd shader shades the brow only on the upper face and the iris inside the small eye opening. Existing UVs, gaze bits, instance buffer, draw and vertex counts stay in place. The additional fragment arithmetic fades with distance. No texture reads were added. The detailed Medium front capture matched the previous revision byte for byte.

Run crowd_face_preview.gd with the eyes option at 800 × 450 with the render loop disabled. At 180 pixels per head height it measures the change in 4 × 4 patches either side of the iris across gaze extremes. In units of cheek brightness the four eyes went from 0.15–0.20 to 0.29–0.47. The previous code failed this guard. The revision passed along with the glasses, chin, curls and 63 focused headless checks.

Linux EPYC 9V74 VM with four CPUs of quota and Godot 4.5.2. Five-metre renders use Vulkan llvmpipe at 1600 × 900 with FSR2 at 0.80 for Medium and 0.75 for Laptop. Hardware GPU cost, M2 and MacBook Neo remain unverified.

Run the two one-minute commands under [Complete walk intervals](#complete-walk-intervals) twice, Laptop first. The first headless walk failed the 100 ms limit on frame 848 at 109.587 ms. People took 30.763 ms, environment updates 19.445 ms and walk bookkeeping 21.747 ms. There were no received frames, chunk uploads or cgroup throttles on that sample. The sampling window included 30 ms of CPU steal. The walk reached 37 visible over 8,660 frames with p99 of 9.324 ms. The first stress run submitted 128 on all 8,659 frames and peaked at 40.321 ms. One pose spanned 34.313 ms in a window with 40 ms of CPU steal. The counters span more than the individual operation and cannot explain it conclusively.

The unchanged repeat passed both limits. Laptop reached 37 visible over 8,686 frames with p99 of 8.871 ms and maximum of 39.134 ms. Stress again submitted 128 on all 8,659 frames with a maximum of 41.224 ms. These timings exercise the CPU without the shader. The earlier 255.7 ms hitch remains unresolved.

## Crowd curls · 2026-12-28

[Street and cast comparisons](docs/reports/crowd-hairline.md) against d5788a2. The curl offsets and normal changes are computed once on the four 113-vertex caps. No new vertices, textures, draws or instance words. The shader adds a procedural noise sample and a sine on resolved, non-silver cap pixels. The new appearance and geometry tests failed on the previous code. All 169 focused tests passed here, along with the scalp and chin renders. The Medium front hold reproduced the chosen variant byte for byte.

Run the 800 × 450 crowd_face_preview.gd curls check with the render loop disabled. At 180 pixels per head height, dye-isolated widths above the temples were 128.8 px for both cuts before, then 127.8 short and 150.3 curly. An earlier version exposed 225 pixels of sky inside the two silhouettes. Anchoring the first two rows over the ears closed all sampled gaps.

Linux EPYC 9V74 VM, four CPUs of quota, Godot 4.5.2. Laptop and Medium captures use Vulkan llvmpipe and FSR2 at 0.75 and 0.80 of 1600 × 900 respectively. No hardware GPU measurements, M2 or MacBook Neo tests.

At 026fd95 run python3 tools/trace_walk_linux.py --minute, then repeat with --crowd. The first headless Laptop walk FAILED the opt-in 100 ms limit. Over 8,650 frames with up to 37 people visible, p99 was 9.126 ms. Frame 58 reached 143.469 ms, including 54.216 ms in people processing and 78.567 ms across four physics steps. Of the latter, 29.558 ms was in people physics. The main thread recorded 142.967 ms running, no runnable wait and no cgroup throttling. The simulation client took 0.141 ms in process. This spread across callbacks does not isolate one cause.

The first stress walk passed. It submitted 128 walkers on each of 8,634 frames. The longest frame took 76.616 ms with 3.073 ms in people processing and a 21.459 ms sampler gap.

Unchanged repeats passed. Laptop reached 37 visible over 8,693 frames with p99 9.144 ms and peak 25.987 ms. The 128-person repeat preserved every submission for 8,592 frames and peaked at 93.616 ms. Visibility took 78.245 ms. The single sampled CPU registered 80 ms of steal in a 96.74 ms window. These overlapping counters cannot be added or subtracted to infer game cost. The earlier 255.7 ms hitch remains unresolved.

## Crowd skull · 2026-12-28

[Paired five-metre renders and outline measurements](docs/reports/crowd-crown.md) against 7258f56. Only two template rows change height. The near meshes, vertex counts, shader and 20-float instance stride remain unchanged. The new profile regression failed on the previous mesh and passed here. The hair, facial structure and people detail groups passed 162 tests. The scalp and chin renders passed. The Medium front hold matched the selected prototype byte for byte.

Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2, native bridge on ec6b38b. Captures use Vulkan llvmpipe at 1600 × 900 with FSR2 at 0.75 on Laptop and 0.80 on Medium. M2 and MacBook Neo performance and hardware GPU cost remain unverified.

Run python3 tools/trace_walk_linux.py --minute and repeat with --crowd. In the headless Laptop walk, 8,689 measured frames reached 37 visible people, p99 9.103 ms and maximum 40.963 ms. The simulation client took 37.405 ms on that frame, including 18.591 ms sending a tick and 18.088 ms receiving. The external sample gap was 39.510 ms, too wide to establish the cause.

The stress walk submitted all 128 people on each of 8,587 measured frames. The maximum was 71.809 ms, including 17.948 ms in crowd poses and 15.981 ms in people physics. Both minute traces passed the unchanged 100 ms wall check. The historical 255.7 ms hitch remains unresolved.

## Crowd eyewear · 2026-12-28

[Street replay and paired casts](docs/reports/crowd-eyewear.md) against efebaa2. The crowd shader adds signed appearance decoding and evaluates the frame only on a wearer's head. No added vertices, draws, textures or per-frame pose work. The buffer stays at 20 floats. The 5 m and 22 m captures used Vulkan llvmpipe with Laptop at 0.75 or Medium at 0.80, both with FSR2. Hardware GPU cost and Mac performance are unverified.

Run the unattended 800 × 450 res://devtools/crowd_face_preview.gd with --fixed-fps 60 --disable-render-loop, a scratch output directory and glasses. Mean absolute luma differences at 180 pixels per head height were 4.76 between dark and brass and 9.37 between square and round. Arm differences against no glasses were 13.62 dark and 9.57 brass. All iris, cheek and rear checks read 0.00. The inspection view uses the dark round frame. The third adult in the five-person cast uses round brass. The original model failed the new image and slot reuse checks. All 173 focused tests and the scalp and chin probes passed here.

The preceding jaw revision passed all 610 Godot tests on the complete rerun after two initial local timing failures. IPC and native people peaks were 61.056 and 75.771 ms on that first run, then 17.919 and 52.286 ms on the unchanged rerun. The first native peak included 44.035 ms of pose and 29.174 ms of rig work. Neither passing a retry nor staying below the 100 ms walk limit resolves the historical 255.7 ms hitch.

On Linux x86-64, EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2 headless, native bridge at eedb14e, run python3 tools/trace_walk_linux.py --minute and repeat with --crowd. Laptop had 8,687 frames, up to 37 visible people, p99 9.363 ms and maximum 36.479 ms. Of that maximum, 34.421 ms fell in the receive loop outside the native call. The call took 0.038 ms and no frames arrived. The Linux sampler recorded 30 ms of CPU steal on the same virtual CPU during the window. Those counters are coarse and cannot assign the entire delay to one cause.

The crowd test submitted all 128 residents in each of 8,613 measured frames. Its 70.250 ms peak included 20.863 ms in near poses, 14.661 ms applying those poses and 10.245 ms driving crowd movement. Both traces passed the existing 100 ms wall limit. These peaks vary between runs and do not establish a speedup.

## Crowd chin · 2026-12-28

[Matched street views and feedback](docs/reports/crowd-jaw.md) against ae120ae. The four templates keep their existing vertex counts and 20 floats per person. The two lowest head rows carry the shadow, with an additional tint on exposed crowd neck skin. No new draw, texture or per-frame pose work. The chin and scalp probes passed with the new shader. Shirt dye changed neck luma by 0.00. The three focused test groups passed 161 checks.

On bc37fc2 run python3 tools/trace_walk_linux.py --minute, then repeat with --crowd. Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2 headless, native bridge. The Laptop route recorded 8,685 frames, 37 visible residents at peak, p99 8.957 ms and maximum 50.225 ms. Of that frame 39.569 ms fell inside people physics, with zero time recorded in body writes, acquisitions or releases. The external sampler went 37.54 ms between samples. This leaves the reason for the delay unresolved.

The crowd test submitted all 128 walkers on each of 8,618 frames. It peaked at 68.455 ms with 24.920 ms in near poses, including 15.931 ms in gait. Both runs passed the unchanged 100 ms wall limit. Neither reproduced the historical 255.7 ms hitch. These two minutes cannot establish a trend. The Laptop and Medium captures used Vulkan llvmpipe at 1600 × 900. Hardware GPU cost and Mac performance remain unverified.

## Crowd heads · 2026-12-28

[Street, lighting and motion comparisons](docs/reports/crowd-head.md) against fd302f8. Linux x86-64, EPYC 9V74 VM, four CPUs of quota, Godot 4.5.2. Laptop and Medium used Vulkan llvmpipe at 1600 × 900 with FSR2 at 0.75 and 0.80. Hardware GPU cost and performance on M2 or MacBook Neo remain unverified.

Each crowd template adds 26 vertices and 36 triangles. The adult template goes from 1,050 to 1,076 vertices. The five near meshes keep their vertex and triangle counts. The instance remains 20 floats. No extra draw, mesh per person, texture or update step. Silver caps use additional filtered fragment arithmetic.

Headless construction probe. In one process, alternate the order of the old and revised HumanMesh.build calls, discarding four warm-up pairs. Across 32 pairs the four canonical crowd templates together took 17.95 → 18.19 ms median at setup. Across 16 pairs the five AGE_CAST near meshes together took 161.1 → 159.2 ms median. Paired differences had wide interquartile ranges of −0.76 to +1.23 ms and −10.8 to +28.2 ms respectively. No reliable speedup. These are CPU construction costs.

Run the windowed unattended res://devtools/people_five_metres.gd with --disable-render-loop, --fixed-fps 60 and a scratch output directory per case. Medium residents check-lid check-rest measured 15.4% median iris contrast and 6.0% minimum. Medium age side check-age measured a 9-level ear-to-nape peak. Laptop residents shade check-socket and both age glance sequences also passed their checks.

Run res://devtools/crowd_face_preview.gd with the same flags and the scalp argument. Changing only hair dye moved the rear scalp by 78.93 luma levels and the crown by 0.07. Changing only shirt dye moved the shirt by 205.06 and the neck by 0.00. Under the same probe the original shader failed with a rear difference of 0.00, and the rejected collar trial failed with a neck difference of 79.63.

On 2a1fa15 run python3 tools/trace_walk_linux.py --minute, then repeat adding --crowd. Both headless native traces passed the unchanged 100 ms maximum. Laptop recorded 8,687 frames with a peak of 37 visible people, p99 of 9.17 ms and a maximum of 26.878 ms. The crowd run submitted all 128 walkers on every one of 8,626 frames. Its peak was 49.768 ms, including 12.443 ms on visibility and 11.226 ms on near poses. A 20.1 ms gap between external samples limits attribution.

During verification of fd302f8, running software captures alongside the local suite gave IPC and Laptop people peaks of 141.0 and 71.6 ms. Repeating the entire suite on that same revision after the capture jobs exited gave 20.0 and 14.9 ms. Each run peaked at 37 visible residents. Keep the timing tests isolated. Neither comparison identifies the cause of the historical 255.7 ms hitch.

## Crowd heel strike · 2026-12-28

[Matched frames and contact measurements](docs/reports/crowd-step.md) against 644c326. Linux x86-64, EPYC 9V74 VM, four CPUs of quota, Godot 4.5.2. The 1600×900 Forward+ captures used Vulkan llvmpipe with Laptop at 0.75 scale and Medium at 0.80, both FSR2. No physical GPU or Apple hardware was measured. There is no tools/perf_gate.sh in this checkout. Medium frame rate remains unverified.

For the pose cost alone, call update_crowd at 60 Hz for 128 simultaneous walkers cycling through the two five-person casts at 0.85–1.85 m/s. Alternate build order, warm up for 120 pairs and time 1,000 pairs. Reverse the initial order on run two. The three baseline medians were 0.696 / 0.723 / 0.741 ms. The change raised them to 0.889 / 0.909 / 0.937 ms. Median paired differences were +0.183 / +0.177 / +0.192 ms for all 128. This excludes instance packing and rendering.

The shader now skips the second segment transform for 915/1,050, 917/1,050, 935/1,064 and 933/1,078 vertices on the four templates, including every shoe vertex. This is a count of redundant calculations by vertex, not a GPU timing. Each instance still uses 20 floats. No ranges, population limits, mesh counts, render scale or pose update cadence changed.

Run python3 tools/trace_walk_linux.py --minute four times on 10537b0. Add --crowd on the middle two runs. All times below are milliseconds for the native bridge, headless.

| Route | Frames | Visible peak or submitted minimum | p99 | Longest |
|---|---:|---:|---:|---:|
| Laptop 1 | 8,689 | 37 peak | 8.461 | 27.160 |
| Crowd 1 | 8,631 | 128 minimum | — | 83.449 |
| Crowd 2 | 8,653 | 128 minimum | — | 46.864 |
| Laptop 2 | 8,693 | 37 peak | 8.788 | 32.836 |

Both crowd runs submitted all 128 walkers on every measured frame. On the first peak, one pose call took 73.636 ms of the 74.777 ms spent posing the crowd. The main thread was runnable on CPU 1 in 33 samples within that resident's update. No queue time, faults or throttles were recorded. The wider 87.6 ms sample window included 80 ms of host CPU steal. The second peak spent 22.637 ms applying rig materials and 16.585 ms on near poses, with 40 ms of steal in the surrounding window. Guest counters can post late. These observations do not explain individual stalls or resolve the historical 255.7 ms frame.
## Crown proportions · 2026-12-28

[Five-metre evidence](docs/reports/crown-proportions.md) against a5ce2e3. Linux x86-64, EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2. Forward+ used llvmpipe Vulkan software rendering at 1600×900, FSR2 scale 0.75 on Laptop and 0.80 on Medium. This cannot establish hardware GPU frame rate or performance on Apple M2 or MacBook Neo.

### Mesh builds

The two detail levels retain their topology and skinning. The builder reuses shared quad endpoints and facial and long-hair terms at each height. It skips zero-weight calls. All 13 array fields were byte-identical to the shape-only build for 60 comparisons (16 identities, four beard variants and ten forced long cuts, each at both detail levels). Against main, array lengths, indices, bones and weights matched. No extra shader or per-frame pose work.

Time `HumanMesh._build()` headless with the previous builder in the same project. After ten warm-up pairs, alternate the order for 100 pairs per group. Run three times, reversing the starting order for run two. Use the same short-haired adult with and without a beard, cycle ten residents with forced long hair, and cycle the 16 crowd identities. All times in milliseconds. The paired column is the median of the within-pair differences, revision minus baseline.

| Group | Baseline median | Revised median | Paired change | Baseline p95 | Revised p95 |
|---|---|---|---|---|---|
| Short | 30.94 / 31.68 / 34.90 | 29.78 / 30.13 / 33.76 | −1.03 / −1.57 / −1.12 | 39.61 / 38.86 / 44.28 | 39.60 / 37.53 / 44.14 |
| Beard | 39.58 / 38.42 / 38.60 | 38.19 / 37.70 / 36.80 | −1.14 / −0.89 / −1.50 | 47.78 / 52.09 / 52.43 | 47.25 / 53.15 / 50.98 |
| Long | 35.06 / 36.99 / 36.84 | 34.83 / 35.48 / 35.76 | −0.44 / −1.67 / −1.00 | 46.21 / 51.64 / 48.47 | 49.30 / 51.94 / 50.42 |
| Crowd | 4.77 / 5.19 / 4.92 | 4.49 / 4.66 / 4.59 | −0.18 / −0.52 / −0.27 | 5.94 / 7.50 / 7.61 | 5.94 / 6.60 / 7.18 |

The shape-only trial raised short-hair p95 in five of six runs. The combined revision improved medians in all groups but long-hair p95 rose on all three runs. These are isolated builds. They do not predict the worst gameplay frame.

### Render and walk checks

All 25 controls and motion sequences plus four dark-hair pans passed. The five-person glance held 23 draws and 199,734 primitives on Laptop and 35 draws and 332,890 primitives on Medium, matching a5ce2e3. All 12 paired street holds kept one near rig and 19 crowd bodies. The separate forced detail comparisons used the production near rig and shared templates, with the same gait state and identity in each pair.

Run `python3 tools/trace_walk_linux.py --minute` four times in sequence, adding `--crowd` on runs two and three. All four headless runs passed the strict 100 ms wall limit. The native Laptop routes each peaked at 37 visible residents, with 8,676 and 8,691 measured frames and p99 of 9.411 and 9.237 ms. The first peak of 50.833 ms included 23.727 ms in building_pump, 11.610 ms in world_pending and 10.093 ms in people. The second peak of 30.371 ms included 23.127 ms after physics, with nine samples in a futex wait during the surrounding window.

The stress runs submitted all 128 people on every one of 8,665 and 8,672 frames. The first peak of 41.952 ms included 10.685 ms for near poses and 10.640 ms on near rigs. The second peak of 38.772 ms included 20.631 ms driving one previously visible resident and 11.629 ms on visibility. The second window had 30 ms of virtual CPU steal, too coarse to attribute either delay. The historical 255.7 ms frame did not recur and remains unexplained.

## Nape and temples · 2026-12-28

[Five-metre captures and method](docs/reports/nape-taper.md) against ae91b4f. Linux x86-64 on a four-CPU quota EPYC 9V74 VM. Godot 4.5.2 Forward+ on llvmpipe software Vulkan, 1600×900 FSR2 output, Laptop at 0.75 and Medium at 0.80. No hardware GPU, Apple M2 or MacBook Neo measurements.

All 25 views or sequences and four dark-hair pans passed. The five-person glance held 23 draws and 199,734 primitives on Laptop and 35 draws and 332,890 primitives on Medium. The 16 street views kept one near rig and 24 crowd bodies throughout the paired launch. The separate camera-order controls each had one near rig and 19 crowd bodies.

The mesh builder reuses neck radii and beard calculations across rows. No new surfaces, shader work or pose updates. For 16 identities and four forced beard variants, all 13 crowd array fields matched. Near meshes kept the same indices, field lengths and bone indices. Weight changes were confined to displaced beard vertices with zero coverage.

Time 100 alternating pairs of headless mesh builds after ten warm-ups. Repeat three times, reversing the initial order for the middle run. For one adult with a beard, the median paired build took 0.485, 0.566 and 0.498 ms less, from baseline medians of 38.0, 38.0 and 37.0 ms. Changes for the same adult without a beard were −0.118, +0.234 and −0.022 ms. Cycling the crowd identities gave +0.010, +0.044 and −0.005 ms. Only the bearded near case showed a consistent saving.

Run `python3 tools/trace_walk_linux.py --minute` four times in sequence with `--crowd` on the middle two. All four strict headless traces passed. The two native Laptop walks peaked at 37 visible people across 8,681 and 8,674 frames. Frame p99 was 9.191 and 9.397 ms. The 51.968 ms first peak included 45.394 ms after physics. The surrounding window showed 20 samples in a futex wait. The second peak of 54.438 ms included 32.915 ms on grass, 12.112 ms on environment and 6.280 ms on people. The camera interpolation warning persists.

The stress tests submitted all 128 residents on every one of 8,639 and 8,627 measured frames. The first peak of 41.741 ms included two physics steps with 17.655 ms in people physics and 15.256 ms in people processing. The second peak of 41.723 ms included only 4.221 ms in people processing. Virtual CPU steal counters rose 30 and 20 ms in the surrounding windows. Neither sample establishes a cause for the historical 255.7 ms pause. It did not recur.

## Short dark hair · 2026-12-28

[Five-metre renders and method](docs/reports/short-dark-locks.md) against f0a787c. Godot 4.5.2, Linux x86-64, AMD EPYC 9V74 VM with four CPUs of quota. Forward+ on llvmpipe software Vulkan, FSR2 at 1600×900 output, Laptop 0.75 and Medium 0.80. Hardware GPU, M2 and MacBook Neo performance remains unmeasured.

All 25 visual checks or sequences and four dark pans passed. The five-person glance kept 23 draws and 199,734 primitives on Laptop, 35 and 332,890 on Medium. Each of the 16 street comparisons held one near rig and 19 crowd bodies. The material adds scalar arithmetic only to the existing non-silver short hair path. No additional texture reads, geometry or animation work.

Run `python3 tools/trace_walk_linux.py --minute` four times, adding `--crowd` for the middle two. All four headless runs passed. The two native Laptop walks peaked at 37 visible residents across 8,684 and 8,685 frames. Frame p99 was 9.566 and 8.984 ms. Peak frames were 36.664 ms including 25.530 ms of test scheduler accounting and 36.868 ms including 31.011 ms in terrain processing.

The 128-person stress tests submitted everyone on all 8,646 and 8,588 measured frames. The 48.703 ms peak included a 26.491 ms visibility scan. The 57.880 ms peak included 40.299 ms updating one already visible resident, split across drive (13.321 ms), pose (20.996 ms), write (5.968 ms) and preparation (0.014 ms). Virtual CPU steal counters rose 20 and 50 ms in the surrounding windows. The samples cannot establish a single cause. The earlier 255.7 ms hitch remains unresolved.

## Eye shadow and cheek colour · 2026-12-28

[Five-metre captures](docs/reports/cheek-colour.md) against c7c720f. Linux x86-64, AMD EPYC 9V74, four CPUs of quota. Godot 4.5.2, Forward+ software Vulkan on llvmpipe, 1600×900 with FSR2. Laptop ran at 0.75 scale, Medium at 0.80. No M2, MacBook Neo or hardware GPU timings. Shader changes reuse the existing traits and texture reads.

All 25 visual checks or sequences passed. The five-person glance used 23 draws and 199,734 primitives on Laptop, 35 and 332,890 on Medium, unchanged. The 16 comparison shots in the suburb held one near rig and 19 crowd bodies. The separate camera cut experiment held the same subject and pose throughout each run.

Rigid head and scalp rows now reuse their bone weights within each build. Every surface array matched byte for byte on both detail levels for the ten capture subjects, five canonical bodies and one short-haired variant. Each run below uses ten warm-up pairs and 100 measured pairs of `_build()` in alternating order with one short-haired adult for near detail and all 16 cycling for crowd. Timing excludes joint setup. Negative paired changes mean less work on the new path.

| Detail | Median before → after (ms) | Paired change (ms) | p95 before → after (ms) |
| --- | ---: | ---: | ---: |
| Near A | 32.822 → 31.847 | -0.686 | 41.750 → 39.593 |
| Crowd A | 4.950 → 4.772 | -0.068 | 6.693 → 6.914 |
| Near B | 32.445 → 31.301 | -0.758 | 40.590 → 40.210 |
| Crowd B | 4.804 → 4.767 | -0.012 | 6.501 → 6.806 |
| Near C | 31.138 → 31.389 | +0.182 | 43.927 → 39.424 |
| Crowd C | 4.640 → 4.649 | +0.038 | 6.623 → 6.607 |

Near p95 fell in all three runs. Paired median time improved in two of three. The smaller crowd builds showed no consistent gain and their p95 rose in two runs. These build measurements do not establish a frame-rate improvement.

Four one-minute headless traces passed. The native walks reached 37 visible people. Frame p99 was 9.566 and 10.032 ms, peaks 55.835 and 35.095 ms. The longer frame included 50.121 ms in the test's route and camera update, 1.210 ms in people processing and 0.135 ms in the simulation client. The second peak included 20.587 ms in world processing.

The stress runs submitted all 128 people on all 8,667 and 8,618 frames. Peaks were 30.587 and 53.248 ms. The slower peak included 21.895 ms in crowd buffer preparation with a 16.537 ms maximum write. Steal counters rose by 30 and 40 ms respectively in the surrounding windows. They cannot isolate a cause. The historical 255.7 ms frame remains unresolved.

## Curved stubble · 2026-12-28

[Five-metre game captures](docs/reports/curved-stubble.md) against 84cf732 on x86-64 Linux, EPYC 9V74 with four CPUs of quota. Godot 4.5.2, Forward+ software Vulkan via llvmpipe, FSR2 at 1600×900, Laptop 0.75 and Medium 0.80. No Mac or hardware GPU timings. The near shader skips the old stubble calculation when absent. Stubbled faces add a quadratic falloff with no new samples. No frame-time gain established.

All 25 visual checks or sequences passed. The five-person glance held at 23 draws and 199,734 primitives on Laptop and 35 draws and 332,890 on Medium. The first replay lost its virtual display during shutdown. A separate clean run supplied all 16 suburb captures, each with one near rig and 19 crowd bodies.

Four one-minute headless traces passed. Two native walks reached 37 visible people and p99 frame times of 8.389 and 8.510 ms, peaking at 82.279 and 25.649 ms. The longer frame included three physics steps spanning 21.609 ms, 23.752 ms of people processing including 9.712 ms in visibility, and 0.499 ms of simulation client processing. A 19.067 ms sampler gap overlapped visibility. No steal increment, major faults or throttling were recorded for this window. The slowdown affected several systems and remains unattributed.

Both load tests submitted all 128 people on every one of 8,673 and 8,690 frames. Peaks of 43.824 and 29.516 ms included 38.321 ms in crowd buffer preparation and 20.036 ms in leg poses respectively. The per-CPU steal counters rose by 40 and 30 ms within the surrounding windows, too coarse to isolate a cause. The historical 255.7 ms hitch did not recur.

## Dark hair reflections · 2026-12-28

[Game captures and method](docs/reports/dark-hair-reflections.md) against face6a4 on Linux x86-64 EPYC 9V74 with four CPUs of quota. Godot 4.5.2 used Forward+ software Vulkan on llvmpipe at 1600×900 with FSR2, Laptop 0.75 and Medium 0.80. The common shader adds a hair material check and linear colour arithmetic on both meshes without new texture reads. No hardware GPU or Mac timings.

Repeating the [paired mesh build](#forehead-and-temple-transition--2026-12-28), all arrays matched across 16 bodies and both levels. Median paired savings from reusing rear neck weights and facial landmark scales were 0.342, 0.180 and 0.401 ms per detailed build. Crowd differences of +53, −8 and −1 μs were inconclusive. Near p95 rose twice, crowd p95 fell three times. This is a small construction saving with no demonstrated frame-time gain.

All 25 standard views or sequences and four extra black hair pans passed across the two presets. The five-person glance stayed at 23 draws and 199,734 primitives on Laptop and 35 draws and 332,890 primitives on Medium. All 16 suburb captures kept one near rig and 19 crowd bodies.

All four Linux headless minutes passed. The two native walks peaked at 37 people visible. P99 times were 8.566 and 8.665 ms, maxima 28.532 and 16.862 ms. Full load submitted all 128 people on every one of 8,657 and 8,688 frames. The 59.616 ms peak included 55.484 ms in near poses, of which 28.220 ms was gait and 26.610 ms was validation. The host steal counter advanced by 60 ms across the enclosing 61.438 ms window. This is a coarse per-CPU measure and attribution remains uncertain. The second peak was 21.959 ms with 7.999 ms for crowd poses. The historical 255.7 ms hitch did not recur and remains unresolved.

## Forehead and temple transition · 2026-12-28

[Five-metre comparisons](docs/reports/forehead-and-temple-transition.md) against 7d6ddb2 on Linux x86-64 EPYC 9V74 with four CPUs of quota. Godot 4.5.2 Forward+ used software Vulkan on llvmpipe at 1600×900 with FSR2, Laptop 0.75 and Medium 0.80. The short cut still has 7,118 vertices and 13,907 triangles. No additional shader work. These runs cannot predict hardware GPU or Apple laptop performance.

For each level, 10 warm-up pairs then 100 timed pairs alternating which build ran first. Time HumanMesh._build with joints ready, using the 61-year-old short cut for near and rotating through 16 bodies for crowd. Hold the new fringe fixed and vary only torso weight reuse. Every mesh array matched byte for byte on 16 bodies at both levels. Across three runs, median paired savings were 1.433, 1.363 and 1.610 ms for near and 0.165, 0.209 and 0.228 ms for crowd. The 95th percentile rose in two of three runs at each level. These are construction costs. They do not explain the historical 255.7 ms hitch.

The five-person glance held at 23 draws and 199,734 primitives on Laptop, 35 and 332,890 on Medium. The 16 paused street images held one detailed rig and 19 crowd bodies. All 25 controlled captures or sequences completed, plus four additional dark hair pans.

All four Linux headless minutes passed. The two native walks peaked at 37 people visible, with p99 of 7.973 and 8.285 ms and maxima of 60.585 and 46.464 ms. In frame 79 of the first walk, people took 25.292 ms and the client 17.973 ms, including 16.895 ms receiving. One external sample gap lasted 21.016 ms. In frame 42 of the second walk, one crowd pose took 32.979 ms. Its 34.044 ms sample window showed 14 running states and no faults or quota throttles, but recorded 45.184 ms thread runtime and 40 ms of steal time. The counters overshoot the interval. Host contention may contribute, but exact attribution is unresolved.

At full load all 128 people were submitted on every one of 8,678 and 8,675 frames. The first peak of 39.064 ms included 23.686 ms scanning visibility. The second peak of 44.421 ms included 30.675 ms posing nearby people. The 255.7 ms hitch did not recur.

## Silver hair and glances · 2026-12-28

[Matched renders and measurements](docs/reports/silver-hair-and-glances.md) against 1cda034 on Linux x86-64 EPYC 9V74 with four CPUs of quota. Godot 4.5.2 Forward+ used software Vulkan on llvmpipe at 1600×900 with FSR2, Laptop 0.75 and Medium 0.80. Two shader coefficients changed. There are no new texture reads, operations, materials or vertices. In the two-second five-person replay, Laptop retained 23 draws and 199,734 primitives, Medium 35 and 332,890. All 25 controlled views or sequences and 14 suburb street captures completed. Repeating the oblique pans with the tighter 0.65 alignment limit reproduced all 18 images byte for byte. These timings do not predict hardware GPU or Mac performance.

All four supplemental Linux headless minutes passed. The native walks peaked at 37 people visible. Their p99 times were 8.462 and 8.733 ms and their maxima were 43.193 and 20.368 ms. The first peak had 41.278 ms between callbacks, only 0.389 ms processing people and a 58.740 ms gap in the external samples. There is insufficient timing resolution to assign the gap.

The two stress runs submitted all 128 people on every one of 8,652 and 8,671 frames. Peaks were 38.537 and 34.923 ms. The first included 16.383 ms of people physics and 13.436 ms of crowd poses. The second included 18.014 ms of ranking and 12.563 ms of visibility work. The counter window around visibility reported 16.718 ms of thread execution in 15.528 ms. Counter deltas cannot be treated as exact attribution. The 255.7 ms frame remains unexplained.

## Mouth corners and limb weights · 2026-12-28

[Five-metre comparisons](docs/reports/mouth-and-limb-weights.md) against 5e3f9bd on Linux x86-64 EPYC 9V74 with four CPUs of quota. Godot 4.5.2 Forward+ used llvmpipe software Vulkan at 1600×900 with FSR2. The revised mouth reuses the corner and speech masks without extra texture reads. Draws and primitives were unchanged at 11 and 72,722 for Laptop shade (0.75 scale), 35 and 363,610 for Medium sun (0.80). Hardware GPU and Mac performance remain unverified.

Arms, palms, legs and shoes now compute joint weights once per ring. Compared the serialized bytes of every mesh array for 16 bodies at both detail levels, including five canonical shapes, two casts and the short-haired older walker. All 32 pairs were identical. For each of three headless launches, alternate build order with ten warm-up pairs and 100 measured pairs. Time only mesh generation with joints prepared. Use the older walker for near detail and rotate through the cohort for crowd detail.

Median paired savings per build were 1.399, 1.356 and 1.803 ms near the camera, and 0.214, 0.220 and 0.278 ms for crowd meshes. Near p95 changed from 49.531 to 46.373, 42.249 to 43.403 and 50.753 to 44.487 ms. Crowd p95 fell in all three runs. These are one-time construction costs and exclude scheduling, animation and rendering.

Four supplemental Linux headless minutes passed. The two native walks peaked at 37 visible residents with p99 of 9.276 and 9.138 ms and maxima of 27.051 and 29.839 ms. At full load all 128 people were submitted on every one of 8,633 and 8,675 frames. Peaks were 49.495 and 33.964 ms. The first included 16.289 ms driving the crowd. The second included 28.113 ms in visibility checks. The enclosing 30.001 ms counter interval reported 27.864 ms of thread execution and 30 ms of CPU steal, too coarse to attribute the delay. The historical 255.7 ms stall remains unresolved.

## Cheek and lower lid · 2026-12-27

[Game renders and procedure](docs/reports/cheek-and-lower-lid.md) against 0d7892e on Linux x86-64 EPYC 9V74 with four CPUs of quota. Godot 4.5.2 Forward+ used llvmpipe software Vulkan and FSR2 at 1600×900. The silver walker retained 7,118 vertices and 13,907 triangles. The lid change uses existing shader inputs with extra arithmetic inside the eye area. The light band and socket edge share a single falloff. No added texture reads. Laptop 0.75 shade retained 11 draws and 72,722 primitives. Medium 0.80 sun retained 35 and 363,610. Hardware GPU and M2 or MacBook Neo performance remain unverified.

In the previous 69.760 ms stress peak, the 40.884 ms bracket around a 38.720 ms resident update contained 40 ms of CPU steal. The task counter advanced 41.865 ms over the same bracket. Coarse or deferred accounting can exceed elapsed time. The Linux trace tool now reports each counter interval relative to the frame start after capture. It omits CPU deltas across migrations, retains valid task deltas and adds no live reads. A tick recorded during an update cannot identify its cause.

On the first, deeper trial, three launches each alternated 100 paired builds after ten warm-up pairs. Measured only the mesh builder on the main thread with prepared joints. For the 61-year-old in the short cut, the new near mesh cost a median paired 331, 80 and 465 µs more per build. The original median build times ranged from 36.7 to 38.6 ms. Near p95 fell in two runs and rose in one. Crowd template differences ranged from −137 to +77 µs. The 11 sample identities matched in vertex and index counts, with identical arrays for the crowd and for near meshes through age 36. This measures one-time generation cost, excluding graphics and scheduling.

On that trial, in four supplemental headless minutes, the full crowd passed both times with 128 submitted on every one of 8,634 and 8,536 frames. Peaks were 66.894 and 95.889 ms. Both native walks peaked at 37 visible residents. The first **failed** the 100 ms check at 103.741 ms on frame 5,541. The second passed at 25.049 ms. The p99 times were 8.876 and 9.247 ms.

The failed frame spent 0.254 ms processing people and 92.522 ms in building updates. That included 37.430 ms in the pump, 24.213 ms in room lights and 13.827 ms in passages. The 107.21 ms sample window on CPU 2 had no faults or cgroup throttles. It recorded 90 ms of steal across eight intervals. One 2.2 ms interval recorded 20 ms of steal and 25.2 ms of running time. These counters cannot be subtracted from the wall time.

For a repeat with the same sampler, original, revised, revised and original native walks peaked at 87.307, 24.270, 27.845 and 46.836 ms respectively. All four passed with 37 visible at peak. The first failure did not repeat. This small sample establishes neither a speedup nor a fix for the historical 255.7 ms hitch.

After reducing cheek depth to clear the normal test, all four additional minutes passed. The two walks peaked at 55.997 and 16.922 ms with p99 of 9.393 and 7.972 ms and up to 37 visible. At full density the two stress runs submitted 128 on every one of 8,673 and 8,682 frames. Peaks were 37.645 and 26.917 ms. The second peak included a 14.344 ms visibility pass with five interior observations. The enclosing 16.299 ms bracket recorded 10 ms of CPU steal. The shorter 50-person stages peaked at 9.960 and 7.562 ms.

Repeating the three paired builder runs with the shallower contour gave median changes of +138, −175 and +793 µs for the near mesh and +32, +24 and −62 µs for crowd templates. The 11 identity controls still matched. No consistent change in build speed.

## Hair behind the ear · 2026-12-27

[Controlled views and street replay](docs/reports/ear-and-sideburn.md) against 309c44f on Linux x86-64 EPYC 9V74 with a four-CPU quota. Godot 4.5.2 Forward+ used llvmpipe software Vulkan and FSR2 at 1600×900. Laptop 0.75 shade retained 11 draws and 72,722 primitives. Medium 0.80 sun retained 35 and 363,610. The silver walker kept 7,118 vertices and 13,907 triangles. These are mesh build changes. No new shader work. Hardware GPU, M2 and MacBook Neo performance remains unverified.

Rig assignment can stop after filling the slots and visiting every previous holder. Ranking and drawing still cover the full population. In three headless launches, each of eight workloads used 60 warm-up and 480 timed pairs with alternating order and cached mesh stand-ins. Rank order, tier, ownership, free list and cache order matched. At 128 walkers the median paired ranking savings were 9, 8 and 17 µs. Slot assignment alone fell from 15 to 6 µs at the median in all three. When the whole group flipped every tick, ranking cost 5 µs more in all three launches. This excludes mesh generation and rendering.

All four supplemental headless minutes passed the 100 ms check. Two native walks peaked at 37 visible residents with p99 frame times of 8.514 and 8.302 ms and maxima of 44.485 and 33.431 ms. The two stress minutes submitted all 128 people throughout 8,627 and 8,658 frames. Their slowest frames took 51.387 and 69.760 ms. Ranking took 0.791 and 0.191 ms and visibility took 0.859 and 0.374 ms there. The second spent 39.216 ms driving the crowd, including 38.606 ms on one resident. The enclosing sample reported 60 ms of CPU steal, which does not establish the cause. The shorter 50-person stages peaked at 80.677 and 10.163 ms. The first had no interior observation during 16.718 ms of visibility work. The 255.7 ms hitch remains unresolved.

## Hood, temple and nape · 2026-12-27

[Paired game renders](docs/reports/temple-and-shoulder.md) against f91b2d9 on Linux x86-64 EPYC 9V74 with four CPUs of quota, Godot 4.5.2 Forward+, llvmpipe software Vulkan and FSR2 at 1600×900. Laptop 0.75 shade still used 11 draws / 72,722 primitives. Medium 0.80 sun still used 35 / 363,610. The silver walker retained 7,118 vertices and 13,907 triangles. The new hoodie vertex arithmetic uses existing inputs and no extra texture reads. Hardware GPU cost, M2 and MacBook Neo remain unverified.

Three headless launches each used 60 warm-up pairs and 300 alternating pairs for each activity with 118 crowd slots. Skipping the head delay calculation when the eye hold is zero saved median paired times of 31, 29 and −2 µs per walking group. In mixed groups the savings were 13, 26 and 10 µs. Two of twelve median differences were negative and six p95 times rose. Compared roots, gaze, timers, gait, knee and hip outputs, arm, load and activity weights matched. A similar near-rig trial showed little consistent benefit and was excluded.

The 40.826 ms visibility interval in the previous stress trace lacked its own timestamp. Its enclosing 55.42 ms observation window recorded 50 ms of CPU steal on one virtual CPU. Do not subtract that from the frame. We now record the start of a single visibility pass when tracing and bracket it with the Linux sampler. Repeated scans in a frame have no single duration and start pair. An interval shorter than a sampling gap may have no interior observation.

Minute traces with no concurrent game renders, using `python3 -B tools/trace_walk_linux.py --minute` and adding `--crowd` for stress. The supplemental limit is 100 ms per frame.

| Scene | Frames | p99 ms | Longest frame ms | People on that frame ms | Limit |
|---|---:|---:|---:|---:|---|
| Walk | 8,692 | 8.880 | 31.157 | 6.294 | PASS |
| Stress | 8,660 | — | 65.372 | 59.633 | PASS |
| Stress repeat | 8,656 | — | 46.027 | 44.804 | PASS |
| Walk repeat | 8,679 | 8.805 | 46.614 | 6.207 | PASS |

Both walks peaked at 37 visible. Both stress runs kept 128 residents on every frame. All 21 retained records had valid visibility intervals. The first stress peak included 13.603 ms of visibility with two interior samples and 14.156 ms of ranking. The repeat peak included 0.250 ms of visibility without an interior sample and 17.062 ms of ranking. Near poses took 10.718 and 12.860 ms respectively. The historical 255.7 ms stall remains unresolved.

## Short crown at five metres · 2026-12-27

[Paired renders and replay order](docs/reports/short-crown-profile.md) against 66a7966 on Linux x86-64 EPYC 9V74, four CPUs of quota. Godot 4.5.2 Forward+, llvmpipe software Vulkan, 1600×900 FSR2. Laptop 0.75 shade held 11 draws / 72,722 primitives. Medium 0.80 sun held 35 / 363,610. The near walker retained 7,118 vertices and 13,907 triangles. The formula changes only at mesh build. These counts cannot establish GPU performance on an M2 or MacBook Neo.

Separate headless checks used `python3 -B tools/trace_walk_linux.py --minute`, then `--crowd` twice, then the walk again. No concurrent game renders. The supplemental test requires every frame below 100 ms.

| Scene | Frames | p99 ms | Longest frame ms | People on that frame ms | Limit |
|---|---:|---:|---:|---:|---|
| Walk | 8,684 | 8.201 | 35.129 | 5.384 | PASS |
| Stress | 8,683 | — | 26.874 | 25.839 | PASS |
| Stress repeat | 8,675 | — | 50.450 | 46.519 | PASS |
| Walk repeat | 8,693 | 8.422 | 22.116 | 0.260 | PASS |

Both walks peaked at 37 visible. Both stress runs submitted all 128 people throughout. On the 50.450 ms frame the visibility interval was 40.826 ms and crowd poses took 3.372 ms. There were no mesh jobs. Timing varied across runs on the previous revision too. The historical 255.7 ms hitch is unresolved.

## Receding fringe and profile eye · 2026-12-27

[Game comparisons](docs/reports/fringe-and-profile.md) against fab1044. Godot 4.5.2 Forward+ at 1600×900 with FSR2. Linux x86-64 EPYC 9V74, four CPUs of quota and llvmpipe software Vulkan. Laptop 0.75 in shade still took 11 draws and 72,722 primitives. Medium 0.80 in sun still took 35 draws and 363,610 primitives. The silver walker stayed at 7,118 vertices and 13,907 triangles. The shader adds arithmetic without new texture reads. Hardware GPU time, M2 and MacBook Neo remain unverified.

Small steps reuse the existing gait distance. Within 1 mm of the 12 cm minimum or above, keep the double-precision check against the speed-dependent limit. Three paired headless runs of 118 poses, 60 warm-ups then 300 alternating pairs each, saved a median 33, 23 and 30 µs per walking group. Mixed groups saved 26, 26 and 51 µs. Roots, gait phase, knees, hip angles, arm swing, load, yaw and gaze matched in walking, mixed, running and correction cases. Four of twelve p95 values rose. This is a small CPU saving and does not explain the historical 255.7 ms frame.

Supplemental 60 s checks on Linux, no simultaneous renders. Use `python3 -B tools/trace_walk_linux.py --minute` for the native Laptop walk and add `--crowd` for the stress scene. The limit is 100 ms for every frame. Both walks peaked at 37 visible. Both stress runs submitted all 128 residents on every frame.

| Scene | Frames | p99 ms | Longest frame ms | People on that frame ms | Limit |
|---|---:|---:|---:|---:|---|
| Walk | 8,580 | 11.197 | 143.804 | 74.029 | FAIL |
| Stress | 8,497 | — | 104.670 | 95.301 | FAIL |
| Stress repeat | 8,541 | — | 80.125 | 77.275 | PASS |
| Walk repeat | 8,671 | 10.468 | 52.078 | 0.210 | PASS |

The first walk also failed the 60 ms people limit. Near pose and rig work took 26.710 and 17.340 ms. Physics consumed 47.781 ms over six ticks. The slowest crowd member contributed only 5.255 ms. The sampler started a read partway through that update. It now distinguishes that case from a whole resident update within a read or between two reads.

In the first stress peak, 53.970 ms went to near poses and the external sampler had a 76.96 ms gap. In the repeat, a single crowd pose took 38.542 ms. Fourteen samples landed in the resident update. Across their 41.01 ms bracket the main thread logged 38.79 ms running and zero queued. The same virtual CPU recorded 40 ms of steal time. That counter covers the CPU and cannot establish how much time this resident lost. Crowd-only p99 was 5.806 and 6.052 ms. The hitch remains open.

## Silver temples and eye corners · 2026-12-27

[Paused and moving views](docs/reports/temple-and-lash.md) against cca97c2. Godot 4.5.2 Forward+, Linux x86-64 EPYC 9V74 with four CPUs of quota, llvmpipe software Vulkan. FSR2 at 1600×900, Laptop 0.75 and Medium 0.80. The shaded Laptop cast stayed at 11 draws and 72,722 primitives. The sunlit Medium cast stayed at 35 draws and 363,610 primitives. The shader adds arithmetic. Hardware GPU cost, M2 and MacBook Neo performance remain unverified.

In the new oblique pan, align the 18×14 temple patch at (787 − frame,450) between neighbouring frames. Luma RMS fell from 0.99 to 0.90 levels on Laptop and 0.89 to 0.86 on Medium. Peak absolute steps fell from 8.5 to 6.2 and 8.1 to 5.9. In the 12×8 eye patch at (805 − frame,466), RMS went from 1.19 to 1.18 and 1.00 to 0.91.

**Viewer update.** Reuse one local viewer position and add the origin as float64 scalars. The old path made an array and a packed copy every frame. The regression retains an eighth-metre offset at a 268,435,456 m origin. In three isolated Linux launches, alternate the old conversion and new arithmetic with the same stationary viewer and ready client. After 15 warmup pairs use 101 pairs of 2,000 calls each. Median batch times were 2,102 → 1,256, 2,235 → 1,234 and 2,493 → 1,136 µs. Paired savings of 0.44–0.58 µs per update are far too small to explain the [previous 70.301 ms world callback](#chin-and-brow-light--2026-12-27).

**Timing coverage.** In a traced walk retain the peak world callback even if the slow-frame buffer fills. Compare the sampler window with the exact callback interval. The world phases add up to that callback. Queued work includes its own section breakdown. A structural update flushed during client dispatch stays outside the queue. The first short Laptop walk peaked at 8.263 ms in the world callback, including 4.127 ms on stats and 2.543 ms on the horizon with no chunks waiting.

**Supplemental headless traces.** Two pairs at 864be13 with the native bridge. Run `python3 tools/trace_walk_linux.py --minute` and repeat with `--crowd`. No concurrent renders. Both Laptop walks peaked at 37 visible. Every stress frame submitted all 128. Times in ms.

| Run | Walk frames | Walk max | World callback max | Crowd frames | Mean people | Crowd max | People on max frame |
|---|---:|---:|---:|---:|---:|---:|---:|
| First | 8,571 | 68.296 | 12.859 | 8,004 | 5.36 | 76.966 | 61.569 |
| Repeat | 8,548 | 59.585 | 9.099 | 8,202 | 5.05 | 185.150 **FAIL** | 135.553 |

Both world peaks applied one pending chunk. The first spent 6.493 ms on props and 3.697 on meshes, the repeat 4.347 on points and 3.715 on meshes. Neither coincided with the slowest walk frame. The 185.150 ms stress frame spent 59.740 ms on visibility, 19.661 on ranking, 12.937 on near poses and 10.521 on crowd poses. No mesh jobs. The sampler bracket included 21.37 ms queued. A CPU migration prevents assigning a steal delta. The 100 ms limit failed again. Follow visibility sampling and partitioning on the next trace. The original 255.672 ms stall and the previous 70.301 ms world spike have no confirmed cause.

## Chin and brow light · 2026-12-27

[Five-metre captures](docs/reports/chin-and-brow.md) against 80971f1 on Linux x86-64 EPYC 9V74, four CPUs of quota. Godot 4.5.2 Forward+, llvmpipe software Vulkan, 1600×900 with FSR2 at 0.75 Laptop and 0.80 Medium. The shaded Laptop cast still used 11 draws and 72,722 primitives, the sunlit Medium cast 35 and 363,610. The normal fit runs at mesh creation. Both shading changes use arithmetic on the existing face pass. Hardware GPU cost, M2 and MacBook Neo remain unverified.

**Crowd motion.** Three isolated headless launches per workload. Alternate the original and new `update_crowd` on 118 poses per group, 60 warmups then 300 pairs at 1/60 s. The walk uses constant duty and reach up to 2 m/s. Faster strides share one blend. Both hip and knee pairs, arm, load, roots, attention, yaw, phase, stride, speed and walk, sit and lie weights matched exactly. Median paired savings per batch were 31–60 µs walking, 16–40 µs at mixed speeds and 29–35 µs running. All nine group medians fell. Four p95s rose, the largest from 1,036 to 1,629 µs running. This measures the pose loop alone.

**Supplemental one-minute traces.** Run `python3 tools/trace_walk_linux.py --minute` then add `--crowd`. Native bridge, no simultaneous renders. In order, timings in milliseconds. The Laptop walk reached 37 visible and the full crowd submitted 128 on every frame. All six strict 100 ms checks **failed**, including both controls.

| Game | Walk frames | Walk max | Walk people p99 | Crowd frames | Mean people | Crowd max | People on max frame |
|---|---:|---:|---:|---:|---:|---:|---:|
| 76da07f | 8,489 | 107.412 | 4.357 | 6,804 | 6.80 | 163.334 | 124.737 |
| 80971f1 | 8,510 | 105.682 | 5.939 | 7,932 | 5.70 | 121.613 | 29.218 |
| 76da07f again | 8,622 | 103.774 | 3.496 | 8,268 | 5.13 | 101.733 | 91.052 |

The first walk peak at frame 1,251 spent 70.301 ms in `sim_world.proc` and 7.466 ms on people. A concurrent 63.699 ms sampling gap included 45.420 ms reading Linux counters. The 163.334 ms crowd frame spent 89.975 ms on visibility, 6.903 ms on crowd poses and had zero mesh jobs. Its sampling window recorded 80 ms of CPU steal and a counter read took 83.061 ms. These intervals can overlap. The repeat walk peak coincided with 100 ms of steal. The repeat crowd peak spent 68.06 ms on the ten close rigs. The slow phase varies. Neither a sustained frame-time gain nor the cause of the historical 255.672 ms stall is established. Split the world callback and keep measuring the entire crowd.

## Silver hair and shaded eyes · 2026-12-27

[Five-metre comparisons](docs/reports/silver-iris.md) against 32b445b. Linux x86-64 EPYC 9V74 VM, four CPUs of quota, Godot 4.5.2 Forward+ on llvmpipe software Vulkan, 1600×900 with FSR2 at 0.75 Laptop and 0.80 Medium. The shaded cast still took 11 draws and 72,722 primitives, the Medium cast 35 and 363,610. No geometry, tier or density change. At the rear the peak aligned pan step rose from 5 to 9 levels on Laptop and from 5 to 7 on Medium, under the existing limit of 15. The 20×26 patch at (790 − frame,445) gave 0.83 → 0.93 and 0.73 → 0.82 luma RMS between aligned positions. In profile these were 1.00 → 0.94 and 0.84 → 0.85. Watch for shimmer at greater distances. M2, MacBook Neo and hardware GPU frame rates remain unverified.

**Bone writes.** Three separate headless launches, alternating the original and new `apply_pose` in each of 360 paired ticks per case after 60 warmups. Reassign the pooled rigs every 140 ticks. The two sets of rigs used the same poses outside the scene tree. All 43 local bone rotations and positions and the hand, speech, gaze and cloth caches matched. Median µs per group fell from 33–36 to 27–28 for six walkers and 54–55 to 43–44 for ten. With mixed activities, 26–27 to 22 and 42–43 to 34–36. All twelve p95 times improved. This isolates writes, excluding preparation, rendering and scene notifications.

**Supplemental headless checks.** Run `python3 tools/trace_walk_linux.py --minute` then repeat with `--crowd`, using the native bridge. Each pair used the same sampler, with the control game from 32b445b between two runs of 23955a0. No simultaneous renders. Milliseconds below. The walk had a peak 37 visible each time. Each 128-person run submitted all 128 on every frame.

| Game | Walk frames | Walk max | People p99 on walk | Crowd frames | Mean people | Crowd max | People on max frame |
|---|---:|---:|---:|---:|---:|---:|---:|
| Revision | 8,662 | 66.435 | 1.974 | 8,526 | 4.35 | 108.283 FAIL | 89.404 |
| Original | 8,684 | 29.956 | 3.208 | 8,284 | 5.28 | 107.664 FAIL | 85.777 |
| Revision repeat | 8,679 | 72.171 | 2.864 | 8,521 | 4.23 | 93.588 | 83.090 |

The 100 ms wall limit still failed twice. At 108.283 ms, near poses took 29.174 ms and near rig updates 19.198 ms. Six physics ticks peaked at 4.294 ms. The same CPU's steal counter advanced 40 ms across a 108.44 ms bracket. At 107.664 ms, visibility took 46.676 ms and the thread migrated. On the repeat, crowd drive took 14.687 ms, near poses 14.199 ms and ranking 12.164 ms. This does not establish the cause of the historic 255.672 ms pause.

**Sampler.** Record slow reads by stage. Drop states that predate a measured interval while retaining its wall time, completed observations and bracketing counter deltas. On the first crowd peak, the largest gap included 6.95 ms between reads and 10.33 ms reading counters. Of that read, task status took 7.74 ms wall and 7.39 ms of sampler CPU. Neither is a resident cost. The sampler tests include an unsampled resident, a read spanning a boundary and a completion at the exclusive end. Run `python3 -B -m unittest discover -s tools -p 'test_trace_walk_linux.py'`.

## Short hair at the neck · 2026-12-27

[Matched nape and chin renders](docs/reports/nape-and-throat.md) against af891c3. Linux EPYC 9V74 under a four-CPU quota, Godot 4.5.2 Forward+ on llvmpipe software Vulkan. Both presets use FSR2 at 1600×900. The five-resident shade control at Laptop 0.75 held at 11 draws and 72,722 primitives. The sun control at Medium 0.80 held at 35 and 363,610. The silver cut still has 7,118 vertices and 13,907 triangles. No extra texture reads, passes or geometry. The short cut adds a vertex taper and a few fragment operations. The upper throat reuses the vertex shadow with one multiply and a minimum. M2 and MacBook Neo GPU costs remain unmeasured.

**Mesh cache.** On a hit, read the ID once and search packed 64-bit integers. Retain linear search and the original eviction policy. In the same process compare the previous and revised slot loop for 100 alternating pairs of 64 frames after 12 warmups. Hold the meshes stable, then rotate them with one unavailable candidate. Check cache membership, recency order and eviction including pinned rigs, colliding low words and IDs beyond 53 bits. At 24 cached entries and six occupied slots, median paired savings across three runs were 0.406 μs stable and 0.383 μs rotating per frame. At ten slots the gains were 0.656 and 0.625 μs. The revised loop won 954 of 1,200 pairs. Three more runs covered sparse caches including a single entry. Batch p95 worsened in two of three rotating ten-slot trials at both cache sizes. These are microseconds in the slot loop and cannot explain a millisecond hitch.

**Previous failure.** At b8e9b3e the full local suite first failed the native Laptop walk. Frame 2483 took 109.186 ms with 64.021 ms on people against the 60 ms limit. Four near rigs took 44.187 ms, including 21.913 ms of poses and 11.962 ms in the outdoors check. Ranking took 12.827 ms. No mesh jobs ran. The wider 177.52 ms bracket recorded 110 ms of CPU steal, a 67.38 ms sampling gap and zero throttles. The unchanged full rerun passed with 52.774 ms maximum frame time and 10.736 ms peak people time. The counters overlap and do not isolate the cause.

**Walk before the throat shading fix.** The first 60-second native Laptop walk after the dark-cut fix failed the strict 100 ms trace limit at 103.200 ms on frame 492 of 8,609. The peak frame took 75.423 ms in world updates including 23.455 on people, 12.023 on grass, 10.494 on buildings and 8.384 on water. The 105.66 ms sampling bracket included 20 ms of CPU steal. People p99 was 3.015 ms with up to 37 visible. The matching crowd trace passed at 88.457 ms, 71.277 ms on people including 20.36 ms on ten near rigs and 45.03 on the other 118. No mesh jobs ran at that peak. All 8,413 frames kept 128 submitted.

**Rejected band trial.** With the untapered shadow both minute traces failed the 100 ms limit. The 8,559-frame walk peaked at 117.119 ms, with 56.278 on people and 14.057 on the environment. The crowd peak was 175.865 ms in 8,336 frames, with 128 submitted throughout. People took 153.748 ms including 126.78 ms for the 118 crowd residents. The slowest resident (ordinal 89) spent 2.802 ms in drive, 25.761 in pose, 6.418 in preparation and 8.800 in writes. There were no mesh jobs. A 109.08 ms gap in the external sampler, 100.66 ms of it inside a read, covered all four phases. The main thread migrated between CPUs. The 178.81 ms bracket recorded 13.47 ms queued and no throttles or page faults. No per-CPU steal estimate is available across the migration. The sample cannot distinguish game work from host interference.

**Final taper.** The first two minute traces after rebasing returned failure because the class cache lacked the newly merged DamageScore, even though the timing tests themselves reported 76.029 and 85.279 ms maximum. After a headless import the missing-class errors disappeared. The native Laptop walk reached 37 visible in 8,623 frames. People p99 was 2.339 ms. Frame 240 took 125.296 ms. Its 64.272 ms people step failed the 60 ms test. Four near rigs took 54.389 ms, including 27.684 ms of poses and 19.839 ms of rig writes. No mesh jobs ran. A 126.52 ms sample window contained a 29.18 ms gap and 10 ms of CPU steal.

The corresponding crowd test passed with all 128 submitted for 8,535 frames and 4.12 ms average people time. Its 104.694 ms maximum frame still failed the supplemental 100 ms limit. The peak people step took 89.896 ms, including 55.95 ms on ten near rigs and 27.92 on the remaining crowd. The 111.75 ms bracket included 19.12 ms queued. The two traces fail the strict target. Overlapping timing and scheduler measurements cannot establish why the historic 255.672 ms hitch happened. The hitch remains open.

## Forelock and mouth profile · 2026-12-27

[Five-metre front, profile and oblique views](docs/reports/fringe-profile.md) against 3bc69b4 on Linux EPYC 9V74 under a four-CPU quota. Godot 4.5.2 Forward+ on llvmpipe software Vulkan, 1600×900 with FSR2. At scale 0.75 the Laptop shade control kept 11 draws and 72,722 primitives. At 0.80 the Medium sun control kept 35 and 363,610. The silver cut retained 7,118 vertices and 13,907 triangles. No new textures, passes, rig work or changes to population. No hardware GPU or Mac timings.

Reuse the vertical components of the brow, eye, cheek and mouth weights for each facial row. Leave skull samples independent. The headless comparison includes the visual changes on both sides. Within each launch use six warmups and 60 alternating pairs for each mode. Cross all five canonical bodies with six hair styles, reversing order on the second cycle. Check packed data after every pair. All three runs reproduced identical packed arrays on all 66 pairs per mode. For the trunk alone, paired median savings were 0.752, 1.510 and 0.702 ms. Complete near builds saved −1.429, 0.914 and 2.025 ms with p90 changing 49.70 → 54.01, 51.47 → 50.15 and 52.56 → 46.59 ms. Crowd template savings were 0.074, 0.536 and 0.122 ms. Worker timing varied. The cheaper row evaluation does not establish a consistent whole-build or frame gain. A separate strip rewrite gave inconsistent results and was discarded.

Both headless Linux traces passed the 100 ms wall limit. With `python3 tools/trace_walk_linux.py --minute`, 8,680 frames peaked at 37 visible. People p99 was 2.417 ms. Frame 4447 took 37.799 ms, including 20.533 ms in the world process, 6.043 ms on people and 2.990 ms on the client. The 41.08 ms scheduler bracket included 30 ms of CPU steal.

With `--minute --crowd`, all 128 remained submitted in every one of 8,544 frames. People averaged 4.54 ms. The longest frame took 73.703 ms including 29.781 ms on people and three physics steps. The peak people update was on a different frame, 57.730 ms out of 71.109 ms, with 10 detailed and 118 crowd residents, no mesh jobs and 18.797 ms queued in a 73.66 ms scheduler interval. These overlapping measurements cannot attribute the earlier 255.672 ms hitch. It remains unresolved.

## Short cuts and open eyes in a turn · 2026-12-27

[Controlled cameras and street replay](docs/reports/temple-transition.md) against bceab8a on Linux EPYC 9V74 with a four-CPU quota. Godot 4.5.2 Forward+ ran on llvmpipe software Vulkan. At 1600×900 with FSR2 the five residents held 11 draws and 72,722 primitives on Laptop in shade at scale 0.75, and 35 draws and 363,610 primitives on Medium in sun at scale 0.80. The silver cut retained 7,118 vertices and 13,907 triangles. No new texture reads, material passes or per-person updates. GPU cost on M2 and MacBook Neo is unmeasured.

Headless pose preparation now takes one call per resident, including sleep resolution after grounding. In three isolated runs, compare 480 alternating frame pairs after 60 warmups per mode. Check pose inputs, floor queries, ground cache and sleep orientation after each pair. In mixed activities, 37 residents saved a paired median of 8, 7 and 7 μs per group. At 128, savings were 29, 27 and 26 μs. The latter p95s went from 268 to 241, 370 to 334 and 401 to 349 μs. The microbenchmark uses synthetic floors. The original 255.672 ms frame recorded just 1.9 ms of world work with no scheduler or phase breakdown. The cause remains unknown.

Both first supplemental minute traces **failed** the 100 ms wall limit. The Laptop walk peaked at 153.211 ms on frame 2517 of 8,527 with 37 visible at peak. People took 72.073 ms on that frame, including 18.510 ms of near poses, against a 3.053 ms p99. Eight slow frames between 3.56 and 18.33 seconds came about 2.1 seconds apart. Even the four walk measurement and camera steps took 5.16–5.54 ms each on frame 2517. The sampler saw a 23.136 ms gap, CPU migration and zero throttles. The cadence ended before the walk finished.

The crowd maximum was 125.792 ms across 8,528 frames with 128 submitted throughout. People averaged 4.37 ms and took 88.890 ms on the peak frame. The slowest crowd resident took 17.096 ms with one interior scheduler observation. The longest of six physics ticks lasted 22.253 ms including 3.360 ms writing 128 targets. Its 23.788 ms sampling interval recorded 10 ms of CPU steal. The full frame spanned CPUs and its enclosing interval recorded 25.05 ms queued and zero throttles. These counters overlap and cannot establish the cause.

Unchanged repeats **failed** at 113.837 ms on the walk (10.594 ms in people, 2.806 ms p99) and 126.586 ms with 128 submitted throughout (5.458 ms in people updates). In the latter frame a single physics callback took 117.060 ms with only 0.243 ms in body writes. The 120.596 ms bracket around it recorded 120 ms of CPU steal, zero queue time and zero throttles. Separately, the peak people update was 101.468 ms on a 123.096 ms frame. Host contention is plausible. These are still wall-time failures.

Finally, run the same command on the saved bceab8a game and then the revised game, with identical native libraries and no other renders. With `python3 tools/trace_walk_linux.py --minute`, maximum wall time went from 116.706 ms (fail) to 49.432 ms (pass), both peaking at 37 visible. People p99 rose from 2.985 to 4.318 ms. With `--minute --crowd`, maxima were 82.633 and 34.998 ms (both pass). All 128 residents were submitted in every frame, 8,241 and 8,598 frames respectively. Average people update time was 5.03 and 4.35 ms. These variable results do not demonstrate a sustained speedup or a hitch fix.

## Silver crown and lower lid margin · 2026-12-27

[Five-metre cameras and controls](docs/reports/crown-margin.md) against 014e26b. Linux EPYC 9V74 VM, quota of four CPUs. Godot 4.5.2 Forward+ with software Vulkan on llvmpipe. At 1600×900 the five residents held 11 draws and 72,722 primitives on Laptop in shade and 35 draws and 363,610 primitives on Medium in sun. Both used FSR2 with scales 0.75 and 0.80 respectively. Thirteen controlled runs, five gaze poses and the four-angle street replay. The crown and eye changes add arithmetic without texture fetches. GPU cost on integrated hardware remains unverified.

In an isolated headless comparison, reuse of hair column weights, head dimensions and sweep direction preserved byte-identical near and crowd mesh arrays across 20 pairs. Three passes with 100 alternating pairs after 20 warmups, five seeds and 986 vertices in each short shell gave median paired savings of 224, 377 and 252 μs. The p95 was higher in two runs.

With the visual change included, the same three runs saved 190, 97 and 195 μs at the paired median. Separate before and after medians were 5.04 to 4.86 ms, 5.54 to 5.41 ms and 5.59 to 5.38 ms. The p95 went from 5.89 to 6.20 ms, 7.89 to 8.93 ms and 8.00 to 7.27 ms. These are build costs, with no demonstrated reduction in worst-case latency. All 20 crowd array comparisons still matched. Near vertex and index counts, bones and weights held.

The separate native Laptop walk with `python3 tools/trace_walk_linux.py --minute` passed. Across 8,673 frames with 37 residents visible at peak, people p99 was 2.796 ms and max 25.189 ms. The longest frame took 51.150 ms with 10.091 ms in people, 2.771 ms in physics and 13.878 ms of walk bookkeeping including 7.649 ms reading schedstat.

The first `python3 tools/trace_walk_linux.py --minute --crowd` **failed** the 100 ms wall limit. All 8,310 frames submitted 128 people. The 172.885 ms maximum included 38.010 ms in the people process and 85.804 ms in people physics across four ticks. That leaves 49.071 ms outside both. Of 512 capsule targets, 384 were reused. Even assigning all 20.178 ms of writes to the longest tick leaves at least 61.724 of its 81.902 ms outside the writes. The 174.158 ms sampling interval saw zero throttles, 0.06 ms queued and 60 ms of CPU steal on the sampled CPU. A 68.799 ms sampling gap included 62.338 ms inside a sampler read. These counters overlap. Do not subtract them from the frame or assign the gap to a particular tick. An unchanged repeat passed with all 128 in 8,530 frames and a 55.318 ms maximum.

The crowd trace now records the longest people physics tick's start relative to the frame, writes and reuse. The sampler reports the overlap with the frame's largest sampling gap even if no observations fell inside the tick. A new minute **failed** at 178.960 ms with 128 people in each of 8,530 frames. All eight people physics callbacks combined took 3.477 ms. The longest started 175.086 ms in, took 2.231 ms and reused all 128 targets with zero writes. The 90.052 ms sampling gap missed it entirely. People update time reached 171.238 ms and the independent heartbeat was late by 158.556 ms. The enclosing 180.252 ms interval on CPU 4 recorded 170 ms of steal and no cgroup throttling. This is consistent with host contention. Guest schedstat and steal accounting overlap, so the raw result remains a failure.

An unchanged repeat with the new instrumentation passed with 128 in all 8,549 frames. At the 59.289 ms maximum, the longest people physics tick was 0.460 ms with 0.145 ms writing targets and no reuse. No scheduler observation occurred within that tick. The historical 255.7 ms hitch still lacks a confirmed cause or fix. Neither M2 nor MacBook Neo has been tested here.

## Short roots and nose shading · 2026-12-27

[Matched views and test settings](docs/reports/root-tip.md) from ce03fba, Linux EPYC 9V74 with four CPUs of quota. Godot 4.5.2 Forward+ on llvmpipe. At 1600×900 FSR2 the five residents held 35 draws / 363,610 primitives on Medium in sun and 11 / 72,722 on Laptop in shade. In the five short-cut controls the corresponding side and shade counts held at 19 / 144,198 and 11 / 72,097. All 20 paired meshes retained identical crowd arrays, near vertex and index counts, bones and weights.

The new roots added work at build time. Across three headless runs of the 986-vertex short shell with five silver seeds, 20 warmups then 100 alternating pairs, the median paired increases were 176, 242 and 201 μs. Median times went from 4.86–5.24 to 4.99–5.48 ms. The second and third p95 increased. Repeated per-column calculations are a target for the next pass.

After the captures, `python3 tools/trace_walk_linux.py --minute` passed on native Laptop. Over 8,681 frames with 37 visible at peak, people p99 was 2.66 ms and max 16.96 ms. Frame 694 took 40.973 ms including 16.988 ms between process and physics, 17.048 ms in physics and 0.532 ms in the people process. The next frame took 30.343 ms including 10.337 ms of walk bookkeeping. The new breakdown gave 7.157 ms capturing counters and peak data, 1.015 ms reading schedstat, 0.792 ms advancing the viewer and 1.373 ms recording. Those times remain in the wall check. Use `process_ms` for comparisons across revisions since the sampled process phase now excludes the four separately shown steps. For the three frames over 30 ms, no building substep exceeded 1.43 ms. Building process p99 was 0.357 ms overall.

The separate 60 s `--minute --crowd` run passed. All 8,611 frames submitted 128 residents. The main-thread update averaged 3.90 ms and peaked at 53.50 ms on the longest frame of 60.60 ms, with 10 near, 118 crowd and zero mesh jobs. The 255.7 ms pause has no established cause or verified fix. Software rendering and headless CPU times cannot predict integrated GPU frame rate. M2 and MacBook Neo remain untested.

## Nape light and resting lips · 2026-12-27

[Profile and expression comparisons](docs/reports/nape-rest.md) from 32db525 on the four-CPU Linux EPYC 9V74 VM. Godot 4.5.2 with Forward+ software Vulkan and FSR2 at 1600×900. The five residents kept 35 draws and 363,610 primitives on Medium in sun, 11 and 72,722 on Laptop in shade, and 23 and 218,166 in the Laptop pan. In 20 comparisons over ten fixtures, including a short-cut override, the crowd arrays were identical and near models matched outside UVs. Only the existing hair coordinate carries the new shelter. Mouth shading uses the existing expression controls. Neither change adds texture samples, passes or frame-by-frame rig updates. Laptop GPU timings, M2 and MacBook Neo hardware remain unverified.

For short silver hair, time the same 986-vertex shell across five seeds in the headless engine. Alternate the original and revised build within each pair, with 100 measured pairs after 20 warmups. Median times per launch were 5,640 → 5,450, 4,606 → 4,533 and 5,041 → 5,179 µs. Median paired differences were −149, −123 and −56 µs. The first p95 increased from 8,205 to 9,528 µs. The results vary too much to claim a speedup.

In `tools/trace_walk_linux.py --minute`, the first Laptop walk passed the game test but **failed** the extra 100 ms wall limit. Frame 132 lasted 139.003 ms. Its 131.757 ms process phase contained 45.097 ms of prior walk bookkeeping, 78.623 ms in world process callbacks (36.869 ms buildings and 12.727 ms people) and 8.037 ms outside those measurements. The first 128-person peak also spread time over visibility (28.404 ms), ranking (15.887 ms) and pose. The separate Linux sampler itself spent 65.10 ms reading during the surrounding window. Multiple threads slowed down around the same time. This does not prove a host cause. Keep all wall times and distinguish this from the historical 255.7 ms event, which lacks a phase trace.

| 60 s headless run | Frames | Residents | Longest frame | Peak people | People p99 |
| --- | ---: | --- | ---: | ---: | ---: |
| Laptop | 8,608 | 37 visible max | 139.00 ms | 16.32 ms | 2.51 ms |
| Laptop repeat | 8,671 | 37 visible max | 59.50 ms | 12.44 ms | 2.05 ms |
| Stress | 8,564 | 128 submitted min | 96.15 ms | 80.49 ms | — |
| Stress repeat | 8,470 | 128 submitted min | 82.92 ms | 74.86 ms | — |

All repeats used the same code and strict limits. Both stress runs (`--minute --crowd`) drew on the full 128-person simulation. Headless main-thread updates averaged 4.27 and 4.68 ms. The long tail is unresolved.

## Forelock and lower eyelids · 2026-12-27

[Five-metre comparisons](docs/reports/forelock-lids.md) from 9e47995 on a Linux EPYC 9V74 VM with four CPUs of quota. Godot 4.5.2 Forward+ Vulkan, llvmpipe software rendering, 1600×900 with FSR2. The shaded Laptop cast stayed at 11 draws and 72,722 primitives, sunlit Medium at 35 and 363,610. Ten crowd mesh arrays matched the originals exactly. The near models kept the same vertex and index counts, bone indices and weights. The lower lid adds arithmetic in the existing eye area. No new texture lookups or draw passes. GPU cost on M2 and MacBook Neo remains unverified.

For the short hair mesh, alternate original and revised shells in one headless process. Cycle five seeds of the same 61-year-old with the short cut. Measure 100 pairs after 20 warmups per launch. Median times in µs went from 4,753 to 4,801, 4,836 to 4,648 and 4,812 to 4,717. Median paired differences were +24, −70 and −42 µs. No clear change. This work happens at mesh build time.

Move visibility sampling to the resident to reduce repeated object lookups and share one render timestamp. Keep sampling hidden people. In a separate headless comparison, 128 residents matched for 96 frames including position, activity, visibility, candidate order, holds, missing identities, camera changes, purpose and origin shifts. The scan comparison below excludes mesh work, pose, draw and physics. Use 36 paired batches of 20 ticks after four warmup batches, alternating order, with matching all-visible scenes. Entries are the medians of three process medians in µs per scan. The ratio ranges use paired times within each process.

| Residents | Walking | Before | After | After / before |
| ---: | ---: | ---: | ---: | ---: |
| 37 | 0% | 53.30 | 34.20 | 0.63–0.68 |
| 37 | 50% | 62.22 | 46.40 | 0.70–0.76 |
| 37 | 100% | 71.38 | 54.05 | 0.74–0.76 |
| 128 | 0% | 191.90 | 120.60 | 0.62–0.64 |
| 128 | 50% | 223.15 | 154.12 | 0.69–0.72 |
| 128 | 100% | 269.98 | 182.50 | 0.67–0.71 |

Run `python3 tools/trace_walk_linux.py --minute` with headless Godot, then add `--crowd` for the stress test. All captures had finished. Keep raw wall time. The first Laptop walk **failed** the separate 60 ms people limit. Frame 2,958 took 64.19 ms, with 60.50 ms in people and 48.05 ms in gait. The 67.19 ms sampling window recorded 60 ms of steal on CPU 1. The unchanged repeat passed. The 128-person peak included 39.67 ms in one crowd pose and 0.49 ms in visibility. The host counters are coarse and cover more than the frame. They do not establish the cause or resolution of the older 255.7 ms hitch.

| 60 s run | Frames | Population measure | Longest frame | Peak people | People p99 | Steal in peak window |
| --- | ---: | --- | ---: | ---: | ---: | ---: |
| Laptop, first | 8,668 | 37 visible max | 64.19 ms | 60.50 ms | 2.48 ms | 60 ms |
| Laptop, repeat | 8,688 | 37 visible max | 39.83 ms | 33.92 ms | 2.17 ms | 30 ms |
| Stress | 8,608 | 128 submitted min | 51.57 ms | 47.39 ms | — | 40 ms |

## Short hair highlights · 2026-12-27

[Short hair comparisons](docs/reports/short-highlights.md). Linux VM, four CPUs of quota on EPYC 9V74, Godot 4.5.2 Forward+ Vulkan, llvmpipe software rendering, 1600×900. No M2 or MacBook Neo measurements. The following counts held across matched frames before and after.

| Five-metre fixture | Medium draws / primitives | Laptop draws / primitives |
| --- | ---: | ---: |
| Age, diffuse front | 11 / 66,578 | 11 / 66,578 |
| Age, side | 19 / 133,160 | 18 / 133,158 |
| Residents, front on Medium and shade on Laptop | 35 / 363,610 | 11 / 72,722 |

Use the existing hair colour parameter to select shorter highlights for near short cuts. This changes one noise coordinate with the same sample count. The shader still evaluates the original fine fibres. Crowd shading, mesh layout and pose updates are unchanged.

Time appearance assignment on the CPU in a headless scratch copy. Compare the previous and revised rig in one process. Cycle the five age and five resident fixtures 20 times with alternating indoor and outdoor settings. Include the parameter switch and `apply_look` on each of the 200 calls. Alternate the order of the rigs, drop ten warmup pairs and measure 80 pairs per launch. Median batch times went from 460 to 457, 433 to 411 and 455 to 443 µs. Paired median changes were −17, −21 and −22 µs. The last launch had a higher p95 (676 to 706 µs). These runs shared the VM with unrelated tests. They rule out a large steady cost in this sample but cannot establish a speedup or predict GPU time.

## Brows and short hair · 2026-12-27

[Five-metre comparisons](docs/reports/brow-fringe.md) on a Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2, Forward+ Vulkan and llvmpipe at 1600×900. From d73bf55 to 70ef87c the five-person glance kept 35 draws and 332,890 primitives on Medium and 23 draws and 199,734 primitives on Laptop. The brow adds shader arithmetic inside the existing face region. No new render passes, textures or per-frame material writes. GPU cost on M2 or MacBook Neo remains unverified.

For all five age fixtures, compare the generated meshes headless in the same process. Crowd arrays matched exactly. Near meshes kept vertex and index counts, bone assignments and weights. For the third fixture alternate original and revised short hair construction across seeds 51, 52, 43 and 119. Time only `_hair_shell(20)` after assigning the skeleton and parameters, 20 warmup pairs then 100 measured per launch. Both models build 986 vertices. Median construction times across three launches went from 5389 to 5253, 4635 to 4541 and 4742 to 4474 µs. Within-pair median changes were −143, −95 and −89 µs. Tail times rose in all three launches (p95 of 7621 → 8127, 7570 → 8348 and 9204 → 9686 µs). This noisy one-time cost warrants more samples.

We also tried moving capsule checks into a typed resident helper. Alternate 48 physics ticks per model, discarding four warmup pairs and measuring 60 pairs. With 128 visible residents, median paired regressions across three launches were 4.89%, 8.01% and 3.10% at rest, and 5.03%, 4.75% and 10.71% with moving targets. We kept the existing loop and added regression checks for range, lying, seated turns and rebasing between display frames.

Run `python3 tools/trace_walk_linux.py --minute` and repeat with `--crowd` on 70ef87c. These strict headless runs include scheduling delays.

- Native Laptop PASS. 8,663 frames with up to 37 people visible. People p99 3.035 ms, peak 28.456 ms. The longest frame took 49.615 ms with 0.781 ms in people updates.
- Crowd PASS. All 8,561 frames submitted 128 people. Average update 4.28 ms. The longest frame took 84.716 ms including 69.637 ms of people updates. Ten near updates took 18.21 ms and 118 crowd updates took 24.49 ms. Batch setup, between and tail together took 6.811 ms. No mesh jobs ran at the peak. The sampler saw 10 ms of steal in an 87.30 ms window. No adjustment.

Neither trace reproduced the 255.672 ms hitch. Its cause is still open.

## Ear shading and people update timings · 2026-12-27

[Before and after at five metres](docs/reports/ear-bowl.md). Linux EPYC 9V74 VM with four CPUs of quota. Godot 4.5.2 Vulkan Forward+ on llvmpipe, 1600×900 output. The five-walker fixture kept 35 draws and 332,890 primitives on Medium, 23 and 199,734 on Laptop. No hardware GPU or Mac timing.

For each launch compare 3b0cdda and 57fb625 headless in one process. Cycle the five age fixtures. Time a pair of `_ear` calls per build after assigning the body parameters and skeleton joints. Alternate the order, discard 50 warmup pairs and measure 500 pairs. Median times in three launches went from 207 to 206, 207 to 207 and 204 to 204 µs. Within-pair median changes were −1, 0 and 0 µs. Each ear still uses 61 vertices and 108 triangles. All five near meshes kept their vertex counts, indices, bone assignments and weights. The crowd arrays matched exactly.

The earlier 93.135 ms batch remainder now has three counters. Setup ends at loop entry. Between includes iteration and per-resident bookkeeping outside the timed updates. Tail covers the probe accounting after the loop. Two extra clock reads per batch run only during profiling. The walk checks that the three values are nonnegative and sum to the original total.

Strict Linux headless traces on a3b477b. Build the native bridge and run `python3 tools/trace_walk_linux.py --minute` and the same command with `--crowd`.

- Native Laptop PASS. 8,685 frames, up to 37 people visible, people p99 1.849 ms. Longest frame 44.511 ms. The people peak was 15.008 ms on frame 626. Setup 810 µs, between 19 µs and tail 69 µs accounted for 898 µs of batch overhead there.
- Crowd FAIL. All 8,606 measured frames submitted 128 people. Average update 4.13 ms, peak 59.15 ms. The 108.562 ms longest frame exceeded 100 ms. It included 42.910 ms of people updates (5, 854 and 984 µs of batch overhead respectively) and 50.402 ms across three people physics ticks. Capsule writes took 10.716 ms. The other 256 of 384 targets were reused. The sampler observed 11.85 ms queued in a 110.47 ms window across two CPUs. No time was subtracted.
- Crowd unchanged repeat PASS. All 8,629 measured frames submitted 128 people. Average update 4.10 ms. The longest frame took 64.988 ms, people 61.577 ms and visibility alone 56.604 ms. The three batch counters totalled 118 µs. The sampler recorded 60 ms of steal in a 67.73 ms bracket.

The long frames landed in different places. Neither trace reproduced the 255.672 ms hitch. Its cause and any improvement on Apple hardware remain unverified.

## Eye and hair detail · 2026-12-27

Linux x86-64 EPYC 9V74 VM with four CPUs of quota. Godot 4.5.2, ec5f6b6 and 1518a81. [Five-metre comparisons](docs/reports/shaded-eyes.md) on Laptop and Medium use Vulkan Forward+ on llvmpipe. This software renderer cannot measure Apple GPU cost.

Headless paired builds of the receding hair shell using the age cast (61, 62, 64). Set the skeleton joints, then time only `_hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)` in microseconds. Alternate old and new order for 30 warmup pairs and 150 measured pairs per launch. Median times in three launches went from 1671 to 1691, 1758 to 1749 and 1641 to 1648 µs. Median within-pair increases were 8, 6 and 4 µs per build. Each shell still uses 352 vertices. All five residents kept identical crowd mesh arrays, near indices and near vertex counts. Shader work is outside these timings.

Run `python3 tools/trace_walk_linux.py --minute` after building the bridge, then repeat with `--crowd`.

- Native Laptop FAIL. 8,636 frames, up to 37 visible, people p99 2.040 ms. Frame 7481 took 113.032 ms and people took 109.997 ms, exceeding both limits. Of this, 93.135 ms fell between the per-resident timers, including batch setup and accounting. Two near updates took 15.068 ms, seven crowd updates 0.144 ms and there were no mesh jobs. The sampler saw 46 runnable observations on CPU 3 and 110 ms of steal in a 117.43 ms bracket. These overlapping counters do not identify the cause and no time was subtracted.
- Crowd PASS. All 8,433 frames submitted 128 people. Mean people update 4.39 ms, longest frame 99.529 ms. On a separate 91.999 ms frame the people peak was 87.594 ms. The 66th crowd instance spent 62.498 ms in its drive phase. All 26 interior samples saw the thread runnable on CPUs 0 and 3. The sampler cannot assign steal time across that migration.
- Native Laptop unchanged repeat PASS. 8,671 frames, up to 37 visible, people p99 3.762 ms and peak 19.586 ms. The longest frame took 48.022 ms with 4.625 ms in people.

The historical 255.672 ms hitch remains unresolved. The next trace should distinguish time between residents from setup and final probe accounting. Apple hardware and hardware GPU frame cost remain unverified.

## Five-metre variation · 2026-12-26

[Walking glances and lip colour](docs/reports/glance-cheeks.md), Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2 and llvmpipe Vulkan at 1600×900. The five-walker fixtures held at 35 draws / 332,890 primitives on Medium and 23 / 199,734 on Laptop. Before the final rim adjustment, all 15 Laptop frames were byte-identical before and after repacking the shader inputs. This adds near-face arithmetic. No hardware GPU or M2 / MacBook Neo timing.

Ten walkers (age and residents fixtures), 900 steps each at 60 Hz, 1.28 m/s straight ahead. Of 31 spontaneous looks above 0.05 absolute target, 21 moved a cheek. Two walkers stayed neutral. No jaw or speech activation. Counting dirty material parameters from consecutive poses predicts 702 additional uploads for sending the cheek with speech, 10 for sending it with the pupils and moving gaze weight to speech. This excludes assignment, stops and conversations.

Strict headless Linux traces on 3d04a61 with `python3 tools/trace_walk_linux.py --minute` and the same command with `--crowd`.

- Native Laptop FAIL on the first run. 8,594 frames, up to 37 visible, people p99 2.451 ms. Frame 1614 took 120.133 ms with 60.076 ms on people, exceeding the 100 ms trace and 60 ms people limits. Among three near updates, pose took 21.580 ms and rig work 8.040 ms. The client took 8.537 ms, environment 4.858 ms and seven physics steps 6.511 ms. There were no mesh jobs. All 30 interior samples were runnable. The 130.01 ms bracket spanned virtual CPUs 0 and 4 with 4.37 ms queued and no cgroup throttle. A single-CPU steal delta is unavailable.
- Crowd PASS. All 8,638 frames submitted 128 people. People updates averaged 4.03 ms and peaked at 49.289 ms. The longest frame took 52.343 ms with 47.021 ms on people.
- Native Laptop repeat PASS with unchanged code and limits. 8,691 frames, up to 37 visible, people p99 2.476 ms and maximum 10.596 ms. The longest frame was 47.733 ms with 0.115 ms on people. Its sampling bracket included 27.923 ms queued. These runs do not establish a cause or a fix for the historical 255.672 ms frame.

[Older nasal bridge and eye corners](docs/reports/nasal-bridge.md), Godot 4.5.2 on a shared Linux EPYC 9V74 VM, four CPUs of quota. Vulkan Forward+ used llvmpipe at 1600×900. On both presets the diffuse front retained 11 draws and 66,578 primitives. Medium side stayed at 19 / 133,160, Medium daylight at 35 / 332,890, Laptop daylight at 23 / 199,734. The near shader adds arithmetic and reuses the wall and age calculations. The five controlled walkers remained visible. No M2, MacBook Neo or equivalent GPU timing.

For each of three headless launches, alternate the original and revised mesh builder over all five identities. Time `_trunk(52)` after setting up the joints, with 30 warm-up pairs and 150 measured pairs. Reusing the nasal profile for each row while adding depth saved 0.926, 0.254 and 0.701 ms in median paired time. The 95th percentile went up in two runs (31.65 → 34.04 and 28.95 → 35.44 ms) and down in one (36.82 → 32.91 ms). This runs at construction. All five crowd arrays matched byte for byte. Near indices and vertex counts matched too.

Strict headless traces on 74412d5 with `python3 tools/trace_walk_linux.py --minute`:

- Native Laptop PASS. 8,678 frames, up to 37 visible, people p99 1.819 ms and maximum 19.668 ms. The longest frame at 4215 took 43.408 ms with 0.931 ms on people. In the 36.184 ms after physics callbacks, 15 of 16 samples found the main thread in `__futex_wait`. No throttling or steal was recorded in the bracket. The samples cannot identify the lock holder. The second longest frame (42.898 ms) instead included the peak people time.
- Stress with `--crowd` PASS. All 8,606 frames submitted 128 people. People updates averaged 4.35 ms and peaked at 50.710 ms. The 84.888 ms frame maximum included 44.395 ms of people work. Its sampling bracket included 15.922 ms queued and a 20.374 ms gap split between reads (5.88 ms) and inside a read (14.49 ms). The historic 255.672 ms hitch remains unresolved.

[Receding temples and older cheeks](docs/reports/ageing-temples.md), Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2, Vulkan llvmpipe, 1600×900. All five controlled walkers stayed in frame. Draws / primitives stayed at 19 / 133,160 on Medium side, 35 / 332,890 on Medium daylight, 11 / 66,578 on Medium skylight, 18 / 133,158 on Laptop side and 23 / 199,734 on Laptop front. The face shader adds an ellipse and simple shading on older near cheeks. No physical Mac or equivalent laptop GPU timing.

An isolated headless harness compared 150 pairs after 30 warm-ups, alternating build order for three receding cuts across three launches. Each near shell has 352 vertices. Skipping the ordinary crown rise and fade on these cuts saved 41 µs per build in a paired trial with identical near arrays across all five appearances. The final shell still cost a median 79–144 µs extra per build versus the original over three runs. This is mesh creation work. All five crowd mesh arrays matched the baseline exactly.

On the 61-year-old's 18×26 temple and nape patch, motion-compensated luma RMS changed from 0.977 to 0.902 on Medium and 1.067 to 0.933 on Laptop. The white-haired walker's 10×9 outer edge at (556,303) worsened on Medium from 1.181 to 1.352, with the peak rising from 15 to 24. On Laptop that patch went from 1.318 to 1.337 at the same peak of 7.

Strict 60 s traces of 447d310 with `tools/trace_walk_linux.py --minute`:

- Native Laptop PASS, 8,582 frames, 37 visible at peak, p99 people 2.449 ms. The early slow frames returned at frames 242, 537, 828, 1121, 1409 and 1703, gaps of 288–295 frames. World work ranged from 52.46 to 66.30 ms on those frames. The 96.839 ms peak at 1703 included 16.707 ms of people updates. Its longest sampling gap comprised 6.18 ms between reads and 5.81 ms within the read.
- Stress with `--crowd` FAIL. 8,564 frames all submitted 128, 4.22 ms average. The 179.071 ms peak included 107.727 ms for people, with 30.457 ms in crowd drive and 24.425 ms in crowd poses. Seven physics callbacks spent 50.627 ms in the people system, including 14.607 ms of body writes. The two jobs were outstanding. Mesh collection took 0.086 ms. The longest sampler gap included 5.87 ms between and 13.49 ms inside reads. The bracket recorded 10 ms coarse steal and no throttling. No single phase explains the pause.
- Stress repeat PASS, 8,633 frames all submitted 128, 4.15 ms average, frame maximum 59.729 ms, people maximum 51.853 ms. The 255.672 ms hitch remains unresolved.

[Stubbled profile in motion](docs/reports/profile-lips.md). Godot 4.5.2 Forward+ at 1600×900 on Linux EPYC 9V74, four CPUs of quota, Vulkan llvmpipe. Side-lit curls kept 19 draws and 141,474 primitives on Medium, 18 and 141,472 on Laptop. The resident side view kept 19 and 145,448 on Medium. The stubble adjustment adds fragment arithmetic to the near face shader, no texture reads, pose updates or geometry. The crowd uses zero stubble. No physical M2, Neo or comparable laptop GPU was available to measure shader time.

Among 20 prior native Laptop minutes, 33 frames above 40 ms had a similar neighbour 287–297 frames away. All 33 had at least 22.8 ms of world work. The historic 255.672 ms frame had only 1.9 ms. Spacing alone does not explain that hitch. The Linux sampler now splits its longest observation gap into the wall time reading counters and the interval between reads. Overlap fields clip each part to the measured frame or resident. Either part can include descheduling. Frame timing and limits are unchanged.

Strict 60 s traces ran using `python3 tools/trace_walk_linux.py --minute` and `--minute --crowd` on 8a3c7f2.

- Native Laptop FAIL. 8,643 frames, peak 37 visible, p99 people 2.569 ms. Frame 397 took 134.741 ms, including 1.476 ms in people updates. Process was 2.393 ms, between phases 100.086 ms, physics 32.201 ms and after physics 0.061 ms. The largest sampler gap was 4.12 ms (2.11 between reads, 2.01 inside). On frame 2185 a 24.74 ms gap instead included 21.88 ms inside a read. The 137.15 ms bracket of frame 397 recorded 130 ms of coarse vCPU steal, 105.46 ms of task running and 0.05 ms of queue time. These counters can overlap. No time was subtracted.
- Stress PASS. All 8,587 frames submitted 128 people, averaging 4.37 ms per update. The longest frame took 66.126 ms including 53.138 ms for people, with ten near rigs and 118 crowd walkers. No mesh jobs on that frame.
- Native Laptop repeat PASS. 8,662 frames, peak 37 visible, p99 people 2.861 ms. Frame 7892 took 57.574 ms including 0.772 ms for people. The 255.672 ms hitch remains unresolved.

[Curly temples and ear light](docs/reports/curly-temple.md), f27fa1b to 263a699. Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2 Forward+, Vulkan llvmpipe, 1600×900. Unchanged draws / primitives on Laptop sun 23 / 218,166, shade 11 / 72,722 and Medium sun 35 / 363,610, side 19 / 145,448. The cut repositions 24 of 986 near hair vertices in the five sampled curly styles. Ear light uses existing vertex data. No extra shader samples, resolution or crowd changes. Physical M2, Neo and comparable laptop GPU performance remain unverified.

A headless harness alternated old and new submission order across two identically driven renderers. Three launches per case, each with 60 warm-up and 360 measured pairs of 128 walkers. Pose state, per-template counts and buffer bytes matched throughout. The median of the three submission medians fell from 233 to 171 µs for steady walking, and 235 to 194 µs for mixed distances, room changes, reordering and identity swaps. Median paired savings ranged from 42 to 45 and 33 to 37 µs respectively. This excludes pose updates and GPU work. The standard short 128-person CPU test averaged 4.66 ms per people update.

Looking back at 19 retained Laptop minutes, 33 sampled frames over 40 ms had another such frame 287–297 frames away in the same run. This exploratory window was chosen after noticing the spacing on the 250.374 ms run. None of those 33 showed a cgroup throttle. The external sampler had a median maximum gap of 18.26 ms during them. Timings vary by callback. The spacing alone does not identify a cause for the historical 255.672 ms pause.

The strict 60 s native Laptop walk passed over 8,647 frames with 37 visible at peak. People p99 was 3.554 ms and maximum 18.945 ms. Frame 7924 took 81.974 ms including 4.760 ms of people updates. Process took 7.138 ms, between phases 16.453, physics 32.359 and after physics 26.024. The single people physics scan took 20.891 ms with no timed body changes. Sampling crossed two CPUs and reported 26.44 ms queued across the 84.42 ms bracket. Only frames 1380 and 7924 exceeded 40 ms. The previous spacing did not recur.

The strict 128-person minute also passed. All 8,570 frames submitted 128 people, averaging 4.28 ms per update. The 94.261 ms peak included 84.814 ms of people work. Ten near walkers took 11.13 ms and 118 crowd walkers took 42.61 ms, with zero mesh jobs. The slowest crowd resident on that frame took 5.401 ms of drive, 1.911 ms of pose, 0.110 ms of preparation and 4.078 ms of submission. The isolated submission savings do not eliminate long frames. Neither run reproduced 255.672 ms.

[Jaw shadow and resident scans](docs/reports/jaw-shadow.md), 44d9a5c to 26e36a4. Linux EPYC 9V74 VM, four CPUs of quota, Godot 4.5.2, Vulkan llvmpipe at 1600×900. Same draw / primitive counts for Laptop sun (23 / 218,166), shade (11 / 72,722), Medium sun (35 / 363,610) and side light (19 / 145,448). The near shader adds arithmetic below the cheek without texture reads. No physical laptop GPU or Mac measurement.

The 68.458 ms people physics callback recorded under 7594232 had no measured capsule actions. The three highest people physics totals in 139 retained Laptop samples with subsystem timings from the last 17 local iterations all had zero measured writes, acquisitions or releases. Their sampling windows showed 80, 40 and 40 ms of coarse VM steal accounting. This selected sample cannot establish cause. The code now defers space lookup until the first acquisition, skips pruning when the full set returned and reuses an arrival-ordered array instead of looking up each resident by ID every frame.

A headless A/B harness called the old and new physics scan on the same people with tracing off, alternating order for 60 pairs of 48 calls after four warm-up pairs. With 128 stationary walkers the medians were 79.7 → 63.3 µs per call, p90 95.9 → 96.5. Moving every target by 2 cm on alternate calls gave 150.3 → 128.9 µs including target edits, p90 195.5 → 168.5. With 37 stationary walkers the medians were 22.1 → 18.6 µs. These savings are in microseconds. The 255.672 ms hitch remains unexplained.

The strict native Laptop minute **failed** over 8,539 frames with 37 walkers visible at peak and people p99 3.017 ms. Frame 191 at 1.56 s took 250.374 ms. People updates hit 60.113 ms against the 60 ms limit and wall time exceeded 100 ms. Slow clusters at 1.56, 3.60, 5.84, 8.07 and 10.20 s warrant checking the cadence in another trace. This run has a different breakdown from the 255.672 ms event where world work was only 1.9 ms.

- Process 68.001 ms including people 60.113 (near 39.500, crowd 14.985, zero mesh jobs). Then 16.702 ms between process and physics.
- Physics 164.534 ms across five steps. Callbacks took 20.681, 15.795, 43.937, 18.733 and 0.255 ms. Gaps took 13.819, 26.478, 19.348 and 5.488 ms. The people callback accounted for 45.659 ms in total with no timed body changes. After physics took 1.137 ms.
- The Linux sample window spanned 252.97 ms with 243.81 ms scheduled, 4.60 queued, 20 ms of separately reported vCPU steal, no quota throttle, and a 63.216 ms gap in observation. There was one sampled futex wait. Heartbeat lateness reported zero. These overlapping counters cannot apportion blame. Check host scheduling alongside game phases before attributing this to a single slow pose or collision.

The strict 128-walker minute also **failed**, retaining everyone through 8,515 frames. The peak was 169.816 ms, including 161.012 ms of people work against a 4.63 ms average. On this frame 10 near residents took 141.92 ms, 118 crowd walkers took 13.53 ms and no meshes were being built. The near timings included 77.557 ms of pose work, 38.889 ms of rig work and 20.376 ms of pose drive. There were eight physics steps, with at most 1.906 ms in people physics per step. The two failures have different timings. Preserve both when comparing later runs. Neither is evidence of sustained performance on a laptop GPU.

[Lower eyelids](docs/reports/lower-lid-light.md), 3412f64 to 99c1b50, Godot 4.5.2 on a Linux EPYC 9V74 VM with four CPUs of quota. FSR2 at 1600×900 on llvmpipe retained 23 draws / 218,166 primitives for Laptop sun, 11 / 72,722 for shade, 35 / 363,610 for Medium sun and 19 / 145,448 in side light. The near-eye correction reuses two existing filtered values. It adds arithmetic without texture lookups or changes to the distant mesh, animation, population or resolution. Physical laptop and Mac GPU cost is unverified.

The optional minute traces now include completed heartbeat delays on retained peaks even after the first 128 slow frames. Both the longest crowd frame and the frame with most time in people updates report their own values. A synthetic late sleep overlapping the longest frame, but ending after it, reports 64 ms. The 14 ms peak outside this sleep reports zero. This is a diagnostic. Wall limits and the live stall decision are unchanged.

Both opt-in minutes passed the 100 ms wall limit. The native Laptop walk recorded 8,635 frames, 2.764 ms p99 for people updates and a longest frame of 85.838 ms. In that frame a single physics step spent 68.458 ms inside the people callback, all in scan and other, with no measured acquire, write or release. The regular update took 2.174 ms. All 24 Linux samples from the callbacks saw a runnable thread. The 87.03 ms bracket recorded 79.48 ms of scheduled time, 0.01 ms queued and 80 ms of VM steal on the sampled CPU. These counters overlap and have different precision. Zero heartbeat delay does not rule out vCPU contention. Separate setup from the resident scan next.

The stress test kept all 128 walkers in all 8,456 frames. People updates averaged 4.84 ms. The 93.176 ms frame was also the people peak (72.637 ms, zero mesh jobs) with five physics steps. Both peak records and all five retained Laptop peaks had zero recorded heartbeat lateness. The earlier 255.672 ms frame remains unexplained.

[Temple light and strip cost](docs/reports/temple-light.md) on Linux, Godot 4.5.2, EPYC 9V74 VM with four CPUs of quota, llvmpipe. Both presets retained the same draw and primitive counts at 1600×900. Laptop sun 23 / 218,166, shade 11 / 72,722, Medium sun 35 / 363,610, side 19 / 145,448. No physical laptop GPU or Mac measurements.

Headless a888535 to 401d3ed. Build paired meshes for the five fixed residents, five warmup pairs then 50 measured pairs. Alternate the order each pair. Reserving strip indices and winding both triangles inline reduced median time for the 43 head strips from 1.774 to 1.148 ms. The isolated paired median gain was 0.581 ms. Complete near builds with ponytails took 46.258 → 41.998 ms and 40.719 → 39.172 ms in two serial runs, paired median gains 1.651 and 1.049 ms. P90 went from 62.760 to 57.530 and 51.344 to 48.789 ms. Under concurrent software rendering the paired change ranged from a 4.46 ms gain to a 0.44 ms loss. All 20 mesh comparisons passed byte for byte, covering each native nearby and distant body, then nearby tied hair and glasses with beard.

Against df9e06e before the new ponytails, the same two full-build trials gave paired median savings of 2.29 and 1.37 ms including the new locks. P90 rose from 56.55 to 57.14 and 50.58 to 52.68 ms. Batch medians were 42.59 → 39.58 and 40.05 → 40.64 ms. The second run illustrates the difference between comparing pairs and subtracting two independent medians. The optimization reduces typical work but does not ensure a shorter worst frame.

With b43ecb1, the eight-step Laptop pan changed the aligned temple RMSE from 1.931 to 1.919 display levels. Peak change increased from 30 to 31. Hair RMSE remained at 1.504 and beard moved from 1.579 to 1.580. Both eye samples retained at least 49% cheek-relative contrast in Medium side light. The fixed guard in the preview is optional and does not run during gameplay.

Strict Linux minute traces, b43ecb1. Native Laptop passed, 8,682 frames, 37 visible at peak. Worst frame 43.320 ms including 0.346 ms of people work. People p99 2.108 ms. The separate 128-person minute failed the 100 ms wall limit over 8,451 frames. Slowest was 102.254 ms with 88.145 ms in the people update. Ranking alone took 13.7 ms, crowd drive 17.0 ms, near pose and rig 25.4 ms combined. Linux showed 6.2 ms queued in the wider window. The thread moved between two virtual CPUs so per-CPU steal cannot be assigned. A different frame peaked at 88.757 ms of people work in 101.203 ms with no mesh jobs. The crowd averaged 4.78 ms for the complete update. All 128 were submitted on every frame. The historical 255.672 ms hitch remains open.

The unchanged repeat of the 128-person minute passed at 61.748 ms over 8,606 frames, minimum 128 submitted. People averaged 4.40 ms, peak 55.687 ms. The first failure still counts.

[Tied hair](docs/reports/tied-hair-flow.md), df9e06e → b83a35b. Linux EPYC 9V74 VM, four CPUs of quota, Godot 4.5.2 software Vulkan. Same five residents at 1600×900. Laptop sun held 23 draws with 217,926 → 218,166 primitives, shade 11 with 72,642 → 72,722. Medium sun held 35 with 363,210 → 363,610, side 19 with 145,288 → 145,448. No density, distance, resolution or update changes.

Two headless runs cycled five residents with tied hair. Alternate which version builds first, discard five pairs, time 50 pairs per run. Original and revised near mesh median build times were 42.19 → 43.51 ms and 44.32 → 45.94 ms. Paired median costs increased 1.77 and 1.36 ms. Revised p90 increased from 51.44 to 56.17 and 54.10 to 61.95 ms. This measures complete mesh construction, separate from animation or draw time. GPU cost on laptop hardware and Macs remains unverified.

Both strict Linux minute traces passed. Native Laptop peaked at 56.024 ms over 8,642 frames with 37 visible at peak. The slowest included 39.061 ms for people, 20.633 of that in visibility, with zero mesh jobs. People p99 was 4.120 ms. The synthetic minute submitted all 128 every frame for 8,499 frames. Worst wall time reached 98.439 ms against a 100 ms limit. Two physics steps included 45.645 ms in people physics work and the process update used 8.617 ms. Average people update was 4.60 ms, maximum 64.458 ms on a different frame. The historical 255.672 ms hitch remains unexplained.

[Cheek lighting and pose cost](docs/reports/cheek-light-falloff.md), 986249e to 39e677e. Linux EPYC 9V74 VM with four CPUs of quota, Godot 4.5.2, software Vulkan llvmpipe. At 1600×900 with FSR2, Laptop kept 23 draws / 217,926 primitives in sun and 11 / 72,642 in shade. Medium kept 35 / 363,210 in sun and 19 / 145,288 in side light. Over eight one-pixel camera steps, tracking the 10×10 cheek sample, successive-frame greyscale RMSE went from 0.815 to 0.724 levels, peak 3 to 2. Mean steepest fall over all nine images went from 29.1% to 16.6%. Temple RMSE ticked up from 1.92 to 1.93 and the crown held at 1.504. No hardware GPU or Apple measurements.

The pose solver calculates age scaling, breath period and strap reach at construction. In a headless A/B harness, 21 identities × 168 ticks gave 3,528 byte-identical samples of pose state, rotations, root, hands, look and speech across activities and transitions. Time 16 poses × 40 calls per batch, two warmup pairs then 101 pairs with order alternating, using the same tracers on both versions. Median upper target time per call went from 5.119 to 4.563 µs walking and 5.766 to 5.266 µs across mixed poses. Median complete upper body cost went from 14.81 to 13.68 and 14.39 to 13.47 µs respectively. These isolated savings do not explain the earlier 40 ms target spike.

The original 255.672 ms pause occurred in the 25-second native Laptop walk on suburb seed 7. Measured world work accounted for 1.9 ms and the log did not retain the frame breakdown. Use fresh 25-second walks with and without Linux sampling alongside the strict minute runs. The 128-person stress scene excludes world streaming. The historic cause remains open.

[Tied roots](docs/reports/tied-roots.md), 49439f6 to 0843d39, Linux EPYC VM with four CPUs of quota, Godot 4.5.2, software Vulkan llvmpipe. Both builds at 1600×900 and FSR2 gave Laptop 23 draws / 217,926 primitives in sun, 11 / 72,642 in shade. Medium gave 35 / 363,210 in sun, 19 / 145,288 in side light. No physical GPU or Mac timing. The new work occurs during mesh generation. In the eight-step pan, whole-cast crown RMSE rose from 1.443 to 1.504 luma levels. The 40×26 patch at (559,304) on the tied resident, aligned one pixel per step, moved from 2.200 to 2.194 with peak 28 in both. Temple RMSE held at 1.92 and gaze contrast at 16.9% in sun, 17.9% in shade.

The headless 128-person minute **failed** the 100 ms limit at 125.352 ms, preserving all 128 across 8,418 frames. Average people time was 4.87 ms and the peak 110.244 ms with zero mesh jobs. Crowd pose took 26.948 ms, ranking 19.883 ms and drive 19.632 ms. The surrounding 128.73 ms bracket included 6.69 ms queued and a CPU migration, so virtual CPU steal is unknown. The 50-person segment peaked at 144.378 ms. Similar stalls appeared before this mesh change. See the pull request for the repeat at the same limits. The 255.7 ms hitch remains open.

[Gaze](docs/reports/gaze-contrast.md), 677806d to f5b9d3d on Linux EPYC VM, four CPUs of quota, Godot 4.5.2. Vulkan llvmpipe, 1600×900, FSR2. Both versions reported 23 draws / 217,926 primitives in Laptop sun, 11 / 72,642 in shade, 35 / 353,675 in Medium sun and 19 / 141,474 in side light and the turn. Extra fragment arithmetic in the eyes. Laptop pan luma RMSE stayed at 1.44 for hair, 1.92 at the temple and 1.58 on the beard, rounded to two decimals. No physical GPU or Mac timing.

Reused the pose and distance in the existing crowd loop, storing accumulated time only when needed. Alternating the old and new loops on the same 128 simulated walkers, with 60 warmup and 360 measured pairs per case, gave median paired savings of 38 / 64 / 53 µs for walking and 50 / 64 / 40 µs for mixed activity across three trials. Pose state, pending time and packed instance bytes agreed in all 2,520 pairs. These are isolated gait, preparation and packing costs, excluding drive and GPU upload. Mixed p95 rose from 1.712 to 1.763 ms on trial three. Other p95 values fell. The separate short headless test averaged 4.77 ms for 128 people, max 11.41 ms. The 50-person peak reached 48.92 ms with 28.702 ms in visibility.

On 8a767aa the headless Laptop minute peaked at 37.411 ms on frame 2166. Of 31.783 ms for people, the slowest crowd resident took 27.261 ms. At least 23.253 ms of that was drive, since pose plus pack for the whole crowd took 4.008 ms. No mesh jobs. A surrounding 39.51 ms bracket included 40 ms of coarse virtual CPU steal accounting. This cannot identify the cause. The adjacent 50-person short run hit 134.711 ms (80.394 process, 36.421 physics, 17.896 elsewhere). The 128-person minute kept all 128 in every one of 8,446 frames with 4.87 ms average people time. Its longest frame reached 94.671 ms after a CPU migration. One resident took 16.506 ms with just one interior sample. On the separate 79.130 ms people peak, visibility alone took 33.709 ms.

The walk previously dropped the slowest resident's phase breakdown. Both the frame peaks and the people peak now carry it in trace mode. Linux reports resident and callback samples separately. The former are nested inside the latter. The probes use the same timings and the score still uses the entire frame.

With the split retained, the next Laptop minute covered 8,646 frames with up to 37 visible residents and 2.379 ms people p99. Frame 4383 recorded 26.765 ms driving one resident, 26 µs in pose, 3 µs in preparation and 28 µs writing. All 11 interior samples were runnable during drive. The 28.928 ms bracket included 20 ms of virtual CPU steal accounting, no faults and no throttles. Frame 3910 was longer at 86.688 ms, including 16.509 ms sending a simulation tick, 66.214 ms after physics and 1.154 ms on people. CPU steal advanced 80 ms in the wider 87.142 ms bracket. These overlapping intervals cannot be added or subtracted from the full frame. Inspect cold building floor lookups inside drive on a future trace.

The 128-person minute **failed** the 100 ms wall limit at 134.699 ms with 8,491 full-density frames. People averaged 4.66 ms but reached 123.132 ms, including 54.697 ms near pose, 13.410 ms near rig and 19.677 ms crowd drive. No mesh jobs. The slowest crowd resident accounted for 10.181 ms. Seven physics ticks ran, the longest 3.750 ms. The 137.241 ms sampling bracket saw a CPU migration, 10.729 ms queued and no throttles. Steal cannot be inferred across a migration. The adjacent short 50-person run peaked at 105.736 ms. These samples do not isolate a single cause.

An unchanged repeat passed over 8,637 frames with all 128 submitted, 4.19 ms average people time, 36.753 ms peak people and 45.086 ms longest full frame. Its 50-person segment peaked at 9.408 ms. Both repeat walks used the existing [minute limits](#complete-walk-intervals). The variation rules out claiming a stable frame budget.

Two full-suite runs before the previous merge (6db3377) exceeded the 60 ms people limit on native High (65.718 ms) and Laptop (64.763 ms). Three isolated High retries and a full run with Linux sampling passed on that revision. No mesh jobs on either peak. The 255.7 ms hitch remains unresolved.

[Lip crease](docs/reports/lip-crease.md), f4cb67f to a233750 on Linux EPYC VM, four CPUs of quota, Godot 4.5.2. Vulkan llvmpipe at 1600×900 held 23 draws / 217,926 primitives in Laptop sun, 11 / 72,642 in shade, 35 / 353,675 in Medium sun, 19 / 141,474 in side light and the turn. The near face does additional shading. The four eye widths stayed at 3, 3, 3 and 5 pixels. Laptop pan luma RMSE after alignment held at 1.44 for the hair and 1.92 at the temple, but increased from 1.52 to 1.58 on the beard with peak difference 18 → 19. No physical GPU or Mac timing.

Run the [complete walk commands](#complete-walk-intervals). The crowd trace now reports the ordinal within the frame and the start, drive, pose, preparation and write times of the same slowest resident, using existing timestamps. Linux brackets that interval separately when there are interior samples. All limits still use full frames. Check the sampler with `python3 -B -m unittest discover -s tools -p test_trace_walk_linux.py`.

Headless a233750, one minute each. Laptop peaked at 44.127 ms in 8,679 frames with up to 37 visible. People p99 was 2.793 ms. The crowd submitted all 128 for 8,445 frames, averaging 4.68 ms per update. The longest frame took 88.566 ms including 34.081 ms of people physics and 26.448 ms of people updates. The slowest crowd resident spent 0.003 ms on drive, 4.838 on pose, 0.265 on preparation and 1.449 writing. No scheduler sample landed inside those 6.555 ms. The largest people update fell in another frame at 79.654 ms including 74.073 in near poses, of which 47.790 went to legs and 24.480 to the upper body. Its 85.7 ms window recorded 70 ms of virtual CPU steal and a 43.5 ms sampling gap. The counters can arrive late. We cannot attribute that whole interval to the animation code.

A second crowd minute held all 128 on 8,560 frames with a 4.77 ms mean update and a 55.374 ms longest frame. In the 48.165 ms peak update, the slowest distant resident took 9.570 ms, 9.536 ms of that in pose. Four Linux samples during pose found the thread runnable. Its 11.49 ms bracket recorded 10 ms of CPU steal, no task queue delay, faults or cgroup throttles. All three runs met the optional 100 ms wall limit. The 255.7 ms hitch remains unexplained.

[Pale hair and ear light](docs/reports/nape-light.md), e996d9d to 72fdfa6, Linux EPYC VM with four CPUs of quota, Godot 4.5.2. In a local headless harness, alternate the original and new _drive_pose on 128 residents for 60 warmup and 480 timed frames. Mix walking, seated, still, indoor and outdoor samples and make every thirteenth ID return a floor miss. All 69,120 pairs per trial agreed on pose inputs and floor cache state with 32,548 queries on each side. Median microseconds for the batch in three trials were 226 → 168, 365 → 257 and 252 → 176. The 95th percentiles were 499 → 329, 510 → 354 and 736 → 413. This isolates pose preparation.

At 1600×900 Vulkan llvmpipe kept Laptop at 23 draws / 217,926 primitives in sun and 11 / 72,642 in shade. Medium held 35 / 353,675 in daylight and 19 / 141,474 in side light and the turn. Eye widths held at 3, 3, 3 and 5 pixels during the turn. Motion-compensated Laptop pan luma RMSE rounded to 1.44 in hair, 1.92 at the temple and 1.52 in the beard on both versions. The near shader does extra arithmetic. No Mac or hardware GPU timing.

Headless 72fdfa6, one minute each with the [complete walk commands](#complete-walk-intervals). Laptop showed up to 37 people across 8,657 frames. Its 65.523 ms frame included 47.181 ms in audio and 2.002 ms in people. People p99 was 3.470 ms. The crowd run submitted 128 on all 8,219 frames, averaging 5.38 ms per people update. The longest frame took 99.517 ms including 84.274 ms in people and zero mesh jobs. Crowd drive took 65.713 ms and the slowest resident took 65.403 ms. Both traces met the optional 100 ms limit. Linux reported 60 and 90 ms of virtual CPU steal in the respective 69.55 and 101.85 ms windows. These counters can arrive late and cannot attribute the stalls to one process. The historical 255.7 ms hitch remains unresolved.

[Light between curls](docs/reports/curl-light.md), d2ccdad to c5caac8, Linux EPYC VM, four CPUs of quota, Godot 4.5.2. Compare the builder alone at 13d2be0 by alternating HumanMesh.build on seeds 301–366 with six warmups. Surface arrays remained byte-identical for 66 near and 15 crowd builds. Three runs of 60 near pairs gave medians of 40.34 → 39.55, 41.08 → 39.62 and 38.43 → 37.58 ms. The 95th percentiles were mixed at 51.95 → 50.15, 57.94 → 60.47 and 51.56 → 45.03 ms. These samples precede the intentional curl normal changes.

At 1600×900 under Vulkan llvmpipe, the five-metre preview retained 23 draws / 217,926 primitives on Laptop in sunlight and 11 / 72,642 in shade. Medium held 35 / 353,675 front and 19 / 141,474 during the turn. The four eye widths stayed at 3, 3, 3 and 5 pixels. Motion-compensated Laptop pan luma RMSE changed from 1.58 to 1.44 in hair, 1.93 to 1.92 at the temple and stayed at 1.52 in the beard. No Mac or hardware GPU measurements.

Headless c5caac8, one minute each with the [complete walk commands](#complete-walk-intervals). Laptop peaked at 98.229 ms in 8,661 frames with up to 37 people visible. That frame included 34.096 ms in people, 19.692 in grass and 17.255 in environment. Near pose took 3.877 ms including 0.012 in hair. The separate 40.128 ms people peak included 13.281 ms in near pose and 16.326 ms in rig updates. People p99 was 2.295 ms. The 128-person run submitted everyone on all 8,617 frames. Mean update was 4.23 ms. The 71.533 ms frame included 55.620 ms in people with zero mesh jobs. Both runs met the optional 100 ms check. The historical 255.7 ms frame remains unexplained.

[Cheek lighting](docs/reports/cheek-light.md), 31bd349 to 5cee40c. Godot 4.5.2 on Linux x86-64 with four CPUs of quota. At 1600×900 on llvmpipe, Laptop stayed at 23 draws / 217,926 primitives in sun and 11 / 72,642 in shade. Medium stayed at 35 / 353,675 frontal and 19 / 141,474 during the turn. Aligned Laptop pan luma RMSE was 1.93 → 1.93 at the temple, 1.58 → 1.58 in hair and 1.51 → 1.52 in the beard. Eye width during the Medium turn stayed at 3, 3, 3 and 5 pixels. Hardware GPU and Mac timing remain unverified.

In the [strict minute runs](#complete-walk-intervals) the first pair missed the optional 100 ms ceiling. Laptop peaked at 130.574 ms over 8,622 frames. Five physics steps took 51.55 ms. People updates took 51.936 ms including 5.799 ms in four near poses. New timers measured 0.393 ms preparing and 0.290 ms validating those poses, leaving 1.210 ms outside the named sections. The 128-person run peaked at 119.186 ms over 8,559 frames, including 107.241 ms in visibility. On that frame the bracketing 121 ms sample included 110 ms of CPU steal. The Laptop sample spanned two CPUs, so no comparable steal value. Neither observation proves a cause. Laptop repeated at 53.527 ms over 8,657 frames. The second crowd run reached 96.112 ms over 8,540 frames. Both crowd runs submitted 128 people every frame and averaged 4.47 and 4.81 ms in people. The historical 255.7 ms frame remains unexplained.

[Satchel stride](docs/reports/satchel-arm.md), b392cfb. Linux x86-64, Godot 4.5.2, four CPUs of quota. The strict Laptop minute covered 8,634 frames with up to 37 people visible. People p99 was 2.587 ms. The longest frame took 73.938 ms, including 19.848 ms in people. A different 42.739 ms frame spent 29.523 ms in near poses, 29.202 ms outside named phases and 0.002 ms in webbing. The enclosing 45.143 ms sample included 40 ms CPU steal. Attribution is open.

The [strict crowd minute](#complete-walk-intervals) submitted 128 people on all 8,594 frames. People averaged 4.20 ms. The peak frame took 73.751 ms with 65.861 ms in people, 44.78 ms for 10 near and 17.69 ms for 118 crowd, zero mesh jobs. Neither trace reproduced 255.7 ms. Render checks used llvmpipe at 1600×900 on Laptop and Medium. No hardware GPU or Mac timing.

[Crown silhouette and mouth landmarks](docs/reports/crown-silhouette.md), 0ce7f76 to 0c7f89b. Godot 4.5.2 on Linux x86-64 with four CPUs of quota. At 1600×900 llvmpipe kept Laptop at 23 draws / 217,926 primitives in daylight and 11 / 72,642 in shade. Medium retained 35 / 353,675 and 19 / 141,474 in the turn. Aligned Laptop hair luma RMSE rose from 1.52 to 1.58. The peak beard step rose from 12 to 18 levels despite RMSE falling from 1.53 to 1.51. No hardware GPU or Mac timing.

Use the alternating build procedure below with the same five bodies and hair indices. Reusing bone weights on the rigid part of the skull (4075829) matched all 66 pairs byte for byte, including six warm-ups. Across three trials its median build times fell from 48.47 / 43.87 / 41.40 to 45.47 / 41.84 / 39.08 ms. With all changes the medians went from 42.85 / 44.98 / 46.29 to 41.33 / 42.18 / 45.03 ms. The respective p95s went from 111.08 / 63.77 / 65.01 to 76.46 / 66.36 / 143.85 ms. Long builds still occur. Near vertex counts and the 15 default crowd arrays matched.

[Strict minute traces](#complete-walk-intervals) on 0c7f89b. Laptop passed on 8,628 frames, 37 visible at peak, people p99 3.133 ms. Its 90.629 ms maximum had 0.338 ms in people, with 90 ms CPU steal on CPU 1 over the enclosing 92.28 ms.

| 128 submitted every frame | Frames | Mean people ms | Worst frame ms | People on worst frame ms | 100 ms limit |
| --- | ---: | ---: | ---: | ---: | --- |
| 1 | 8,444 | 4.76 | 100.705 | 74.282 | FAIL |
| 2 | 8,513 | 4.61 | 57.731 | 56.055 | PASS |
| 3 | 8,639 | 4.42 | 39.332 | 37.853 | PASS |

The first maximum included 35.899 ms in crowd drive, 20.242 ms in pose and five physics steps. No mesh jobs ran at the people peak. CPU 2 showed 40 ms of steal in the enclosing 102.64 ms with a 22.20 ms sampling gap and no quota throttles. Those observations cannot explain the entire delay. The optional target and the earlier 255.7 ms hitch remain open.

[Eye lighting and temple curls](docs/reports/eye-lighting.md), 5be34ed to dedd0a5, Linux x86-64, Godot 4.5.2, four CPUs of quota. At 1600×900 llvmpipe retained Laptop daylight 23 draws / 217,926 primitives and shade 11 / 72,642. Medium retained 35 / 353,675 and 19 / 141,474 in side light. Aligned Laptop pan luma RMSE went from 1.54 to 1.52 across the hair and 1.88 to 1.93 at the temple, peak 30 on both. No hardware GPU or Mac timing.

Each of three offline headless trials alternated 60 build pairs after six warm-ups with the portrait body types, seeds 301–366 and hair indices 0,2,5,4,3. Mesh strip reuse alone (0348253) retained byte-identical arrays. The median of trial medians fell from 40.72 to 39.79 ms. With the new hair, medians went from 40.99 / 39.95 / 44.43 to 40.33 / 39.12 / 46.03 ms. The respective p95s went from 70.60 / 50.44 / 61.97 to 75.13 / 51.30 / 64.31 ms. No consistent speedup overall. All near vertex counts matched. Fifteen crowd templates with default hair (seeds 301–315) retained byte-identical arrays.

[Strict Linux minutes](#complete-walk-intervals) on dedd0a5 with the native bridge. Laptop passed over 8,644 frames, 37 visible at peak and 2.584 ms p99 people time. Its 76.815 ms maximum included 1.154 ms in people and 67.902 ms after physics callbacks, with a 67.53 ms sampling gap.

| 128 submitted every frame | Frames | Mean people ms | Worst frame ms | People on worst frame ms | 100 ms limit |
| --- | ---: | ---: | ---: | ---: | --- |
| 1 | 8,565 | 4.39 | 126.256 | 121.460 | FAIL |
| 2 | 8,647 | 4.17 | 51.784 | 40.939 | PASS |
| 3 | 8,598 | 4.52 | 82.516 | 9.688 | PASS |

On the failed frame, 56 samples saw the main thread runnable on CPU 1 with no quota throttles. That CPU accumulated 120 ms of steal in the 127.27 ms bracket. Crowd pose alone spanned 63.213 ms and drive 32.568 ms. Timings include interruptions. The bracket suggests host contention without proving the cause of this frame or the historical 255.7 ms pause. The optional 100 ms target remains open.

[Curly hair and first detailed pose](docs/reports/curly-fringe.md), 42f9b1a to ec156de, Godot 4.5.2 on Linux x86-64 with four CPUs of quota. Software Vulkan at 1600×900 retained Laptop daylight 23 draws / 217,926 primitives and shade 11 / 72,642. With all five cuts set to curly for the Medium comparison both builds gave 35 / 353,675 and 19 / 141,474 during the turn. M2, MacBook Neo and hardware GPU timings remain unverified.

Three headless trials each alternated 60 pairs after six warm-ups, five walk body types, seeds 301–366 and curly hair. Median near mesh build times in ms were 38.00 / 40.01 / 39.70 before and 38.18 / 41.02 / 40.30 after. The added cost merits watching. All near vertex counts matched. Fifteen crowd pairs using default hair with seeds 301–315 retained byte-identical mesh arrays.

Both [strict Linux minutes](#complete-walk-intervals) passed on ec156de. Laptop recorded 8,670 frames with 37 visible at peak, people p99 2.602 ms. Its 57.986 ms maximum included a single leg pair at 53.795 ms. Linux reported 60 ms of steal on CPU 1 over the enclosing 60.99 ms window. The crowd run submitted 128 in every one of 8,507 frames and averaged 4.80 ms per update. Its 91.792 ms maximum included 81.631 ms in people with two mesh jobs, 28.667 ms in near pose, 20.181 ms in near rig and 18.98 ms in crowd. Five physics steps reused 512 of 640 targets. No steal or throttling was recorded in that sample, but the sampling gap reached 30.68 ms. The historical 255.7 ms hitch remains unresolved.

[Authored brow and cheek relief](docs/reports/authored-orbit.md), 1258ae2 to 831aa5b, Godot 4.5.2 Linux x86-64, four CPUs of quota. Software Vulkan (llvmpipe) at 1600×900 retained 23 draws / 217,926 primitives for Laptop daylight, 11 / 72,642 in shade, 35 / 368,875 on Medium and 19 / 147,554 during the Medium turn. No hardware GPU timing or Mac measurements.

In three headless trials alternating the two builders, each with six warm-up and 60 timed pairs, median near mesh construction took 42.25 / 38.76 / 40.97 ms before and 39.87 / 40.50 / 41.74 ms after. Individual builds remain costly. Use the five portrait body types, seeds 301–366 and repeating hair indices 0,2,5,4,3. All pairs retained the same vertex count. Fifteen separate crowd builds with the default hairstyles and seeds 301–315 retained byte-identical surface arrays.

Both [strict Linux minutes](#complete-walk-intervals) passed on 831aa5b. Laptop recorded 8,664 frames with 37 visible at peak, people p99 2.378 ms. The longest frame took 77.578 ms with 0.636 ms in people and 1.99 ms in measured world systems. Its 82.16 ms sampling window on CPU 4 included 70 ms of reported steal. Stress submitted all 128 in each of 8,571 frames, averaging 4.40 ms per update. Its 92.994 ms peak included an 83.351 ms update, 39.308 ms in crowd drive and 23.350 ms in crowd pose. Five physics steps totalled 4.734 ms and reused 512 of 640 body targets. The 31.48 ms sampling gap and 30 ms of reported steal prevent attributing the spike precisely. The old 255.7 ms hitch remains unresolved.

[Shaded eyes and loose hair](docs/reports/lid-shadows.md), 5efbd2b to 5973222. Godot 4.5.2 on Linux with four CPUs of quota and software Vulkan (llvmpipe). Laptop at 1600×900 retained 11 draws and 72,642 primitives in shade and 23 and 217,926 in daylight. Medium retained 35 and 368,875 in daylight and 19 and 147,554 on the turn. Temple luma RMSE during the pan moved from 1.900 to 1.901, peak 30 both times. The new shading uses existing surfaces and no additional textures. GPU time on M2 and MacBook Neo is unverified.

Before the physics change, `python3 tools/trace_walk_linux.py --minute` peaked at 97.436 ms in 8,609 Laptop frames. Adding `--crowd` **failed** at 145.053 ms in 8,504 frames. All 128 were submitted. People physics totalled 80.454 ms, with only 10.329 ms timed in transform writes. The people process callback took 52.087 ms. The 148.5 ms sampling window included 22.3 ms queued and a CPU migration. This trace cannot separate the original physics steps or explain the whole delay.

4179766 preserves collision checks on every tick. It caches the standing offset and avoids resending exactly equal targets on live bodies. In a headless microbenchmark with 128 capsules, each iteration advanced every root by 1 cm then repeated the physics callback seven times. After 15 warm-ups, the median of three run medians over 150 iterations each fell from 133 to 99 µs for the moving call and from 146 to 74 µs per repeat. A rejected cache-only trial took 152 µs on the moving call. These are isolated callback times. The full step also includes engine physics.

Both one-minute retests passed the strict 100 ms interval check. Laptop peaked at 44.658 ms across 8,690 frames with 37 visible at peak. The stress run retained 128 people in every one of 8,470 frames. Its longest interval was 92.705 ms. The five PeopleSystem physics callbacks in that frame totalled 4.763 ms, the longest 3.741 ms. Of 640 targets, 512 were identical repeats. The main people update still reached 82.211 ms, up from 64.830 ms before. This includes 17.081 ms in ranking, 15.149 ms in visibility and 14.716 ms in near poses. The historical 255.7 ms stall remains unexplained. Two runs on a shared host cannot establish a stable frame rate or a causal improvement in maximum frame time.

[Hair contact](docs/reports/temple-contact.md), f436b89 to 8d593f6. On Linux with a four-CPU quota and Godot 4.5.2 Forward+ via llvmpipe, 1600×900 Laptop retained 23 draws and 217,926 primitives. Medium retained 35 and 368,875 in daylight and 19 and 147,554 in the side view. No added textures, passes or topology. Across eight one-pixel Laptop camera steps, motion-compensated luma RMSE fell from 1.714 to 1.528 on the jaw (peak 13 → 12) and 2.003 to 1.900 at the temples (31 → 30). The crown stayed at 1.620.

The isolated 128-person update averaged 3.75 ms with a peak of 8.73 ms. A headless Laptop minute covered 8,654 frames, with 37 visible at peak, a longest interval of 63.003 ms and 2.341 ms p99 for the people system. These are CPU observations on a shared Linux host. GPU time and performance on Apple hardware remain unverified.

[Temple follow-up](docs/reports/temples.md), f772c54 to 55855da. On Linux with a four-CPU quota and Godot 4.5.2, 60 alternating mesh build pairs after six warm-ups measured 7.66 → 6.12 ms median and 12.86 → 9.29 ms p95 for crowd templates. Every returned crowd array matched. Near builds went from 39.99 to 40.61 ms median and 61.17 to 55.88 ms p95. These are construction times. The separate headless `tools/trace_walk_linux.py --crowd` run kept 128 walkers, averaging 3.93 ms and peaking at 7.74 ms for the update. The 50-person pass averaged 2.89 ms and peaked at 15.65 ms. At 1600×900 llvmpipe retained 23 draws and 217,926 primitives on Laptop, 35 and 368,875 on Medium. Physical GPU and Mac timings remain unknown.

[Resident portraits](docs/reports/resident-portraits.md), 3dfc056 to b5ac54d. Godot 4.5.2 on Linux with a four-CPU quota and llvmpipe. At 1600×900, FSR2 Laptop 75% retained 23 draws and 217,926 primitives. Medium 80% retained 35 and 368,875. No Mac or physical GPU measurements.

After six warm-ups, 60 alternating pairs of near builds took 43.52 → 38.84 ms median and 59.17 → 62.38 ms p95. The tail regressed in this sample. With only radius and angle reuse toggled on the final models, median fell from 42.58 to 39.46 ms near and 7.40 to 6.95 ms for crowd templates. All returned arrays matched in the reuse comparison. The 52-column head needs 1,188 direct radii instead of 2,288. Timings cover worker construction, separate from frame time.

An isolated headless `python3 tools/trace_walk_linux.py --crowd` run averaged 2.40 ms for 50 walkers and 3.97 ms for 128. The latter peaked at 42.055 ms in a 48.638 ms frame with 10 near, 118 crowd and no mesh jobs. The older 255.7 ms hitch remains unresolved.

[Face and hair follow-up](docs/reports/five-metres-faces.md) on Linux, Godot 4.5.2, four-CPU quota and llvmpipe. Before and after, Laptop FSR2 at 75% used 23 draws and 217,926 primitives. Medium FSR2 at 80% used 35 and 368,875. The headless people profile compared 1,100 pairs per case after 100 warmups. Median distance ranking time in µs changed from 179 to 49 for 128 candidates, 52 to 19 for 50 and 13 to 7 for 18. The symmetric 128-person case with ties kept the previous sort at 161 to 160 µs. Every order matched. These are isolated CPU times.

The headless walk profiler now classifies label names on first use. A local 13,000-frame replay retained 56,034 history samples byte for byte and the same summaries. The original 255.7 ms frame logged only 1.9 ms of measured world work. The 11.578 ms people peak occurred on a different frame. Neither the ranking improvement nor lower profiling overhead explains the stall. The extra fragment work on Apple GPUs and the cause of the historical 255.7 ms stall remain unverified.

[Posture follow-up](docs/reports/five-metres-posture.md), bb8185f to 0d54c93. Linux Godot 4.5.2, software Vulkan on llvmpipe. The five residents on Laptop at 75% with FSR2 kept 23 draws and 217,926 primitives. The five walkers on Medium at 80% with FSR2 kept 35 draws and 368,875 primitives. The casts and presets differ between rows, so compare within each pair. The Linux VM has a four-CPU quota. No physical M2 or Neo GPU timing is inferred.

A contended Linux run during the Go suite (`python3 tools/trace_walk_linux.py --crowd`) submitted all 128 residents every measured frame. The update averaged 8.42 ms and peaked at 96.06 ms. The enclosing 105.36 ms frame had a 106.80 ms sampling window with 74.78 ms running, 30.30 ms queued and one cgroup throttle. The concurrent Laptop route (`ULTRAREAL_WALK_S=25 python3 tools/trace_walk_linux.py`) passed 3,412 frames, reached 37 visible residents, recorded 7.08 ms p99 people processing and a 116.18 ms worst frame. These loaded timings cannot isolate model cost or explain the historical 255.7 ms hitch.

With the Go tests finished, three repeats of the 128-walker trace averaged 4.30, 4.90 and 3.95 ms, peaking at 38.46, 102.10 and 12.98 ms. All walkers stayed present. The 102.10 ms update included 31 ms visibility, 20 ms near posing and 16 ms rig updates. The surrounding 127.74 ms sampling window recorded 0.007 ms queued and no quota throttle. A 25 s Laptop repeat saw 37 visible residents, 3.38 ms p99 people processing and a 77.2 ms worst frame in 3,590 frames. In the complete test run at 8ad20ae the 128-walker update averaged 3.91 ms with a peak of 7.94 ms. The Laptop route saw 37 residents, 2.05 ms p99 people processing and a 28.05 ms worst frame over 3,619 frames. Keep the outlier investigation open.

Godot 4.5.2 Linux llvmpipe, High, 1600×900. Both [paired casts](docs/reports/five-metre-variation.md) retained 35 draws. Rendered primitives rose from 367,000 to 368,875 for the original five and from 361,710 to 363,210 for residents. Each near non-bald head adds 105 vertices and 75 triangles. Crowd scalp vertices stay at 113, with 20 floats per person. No changes to population, detail distances or resolution. The separate crowd dye render changed skin byte 127 to 128 with the same trousers. Mean blue went from 121.10 to 128.96 before the decoder fix and stayed 121.10 afterwards.

Headless canonical male mesh builds, two warmups then 24 builds per process, in ABBA order. Medians at 1f9b094 were 46.22 and 45.56 ms, versus 39.94 and 43.71 ms after. In a separate comparison on the new models, reusing triangle normals and simplifying skin weights reduced 44.76 and 46.55 ms to 41.61 and 41.63 ms. Serialised arrays matched byte for byte for 24 identities in both tiers. Both paused images had zero changed pixels across the optimisation. These are background construction costs. M2 and MacBook Neo CPU and GPU times remain unverified.

Headless 128-walker test averaged 5.12 ms, with an 80.81 ms peak including 30.48 ms visibility, 30.79 ms gait and 15.43 ms crowd posing. All 128 submitted every measured frame. Five isolated repeats with `python3 tools/trace_walk_linux.py --crowd` averaged 3.82–5.39 ms and peaked at 20.61, 16.87, 6.69, 13.91 and 7.91 ms. The new task scheduling counters bracket each peak frame and can update late. They cannot establish the cause of the earlier spike. All five sampler unit tests passed.

Two 25 s native headless Laptop walks via `ULTRAREAL_WALK_S=25 python3 tools/trace_walk_linux.py` passed across 3,618 and 3,620 frames. Both reached 37 visible residents. People process p99 was 1.908 and 2.016 ms. The longest full frames were 23.842 and 20.429 ms. The 255.7 ms hitch did not recur and remains unresolved.

## Five-metre models · 2026-12-26

Godot 4.5.2 Linux llvmpipe, 1600×900. The [matched five-person frames](docs/reports/five-metres.md) retained 35 draws and 367,000 rendered primitives across all iterations. Two headless runs per version in ABBA order, each timing 24 canonical male builds after two warmups, yielded median build costs of 50.49 and 56.52 ms before and 49.95 and 51.53 ms after. Ranges overlap. No speedup inferred. Headless 128-person updates averaged 4.60 ms with an 11.61 ms peak. Population, tier distances and mesh counts unchanged. Extra face fragment work remains unmeasured on M2 and MacBook Neo.

## Walking gaze and client ticks · 2026-12-26

Godot 4.5.2 on Linux. The 38 [matched frames](docs/reports/crowd-eyes.md) used 22–24 draws and 30,300 primitives each with llvmpipe, retaining 20 floats per resident. No changes to population, LOD thresholds or resolution. Physical M2 and MacBook Neo untested.

The client now updates just the double in a private tick buffer. Six alternating batches of 50,000 encodes each with a one-byte read gave median batch means of 2.834 µs for a fresh writer and 0.215 µs for reuse. This saves a few microseconds per tick. The earlier 86.808 ms client sample lacked separate send and encode timings and cannot be attributed retrospectively.

Three 90 s headless Laptop walks via `ULTRAREAL_WALK_S=90 python3 tools/trace_walk_linux.py` kept the same 60 ms people limit.

- Initial instrumented run overlapped software rendering. FAIL, 114.285 ms people across several phases including 40.38 ms visibility and 66.213 ms near updates.
- Isolated run after tick reuse. FAIL, 81.297 ms people on frame 11042, including 62.731 ms crowd packing with only 0.057 ms buffer writes. The 97.164 ms frame overlapped 100 ms of virtual CPU steal accounting, which cannot establish causation. The separate client peak on frame 11192 was 8.007 ms including 7.879 ms native poll, 0.005 ms encoding and 0.024 ms sending.

- Final isolated run with cached body scaling. PASS, 13,030 frames, 37 visible at peak. Frame p99 9.311 ms, max 43.243 ms. People p99 2.221 ms, max 12.873 ms. On frame 6550 the client took 22.124 ms including **22.047 ms sending the tick** and 0.002 ms encoding. The frame lasted 24.398 ms with 3.418 ms thread CPU. Nine external samples showed __futex_wait. This is evidence of blocking during a send, below the 30 ms slow-frame cutoff. Distinguish native runtime waits from engine input locking next. The exact lock and historical 255.7 ms stall remain unresolved.

The 128-person test averaged 4.14 ms, peak 6.87 ms. All 38 images were byte-identical before and after caching body scale. The variation across walks prevents attributing a peak reduction to the cache.

## Crowd shoulders · 2026-12-26

Godot 4.5.2 Linux llvmpipe. All 50 [paired frames](docs/reports/crowd-follow.md) matched draw counts (27–30) and primitives (30,310). No CPU pose or population changes. Extra vertex arithmetic remains unmeasured on M2 and MacBook Neo. Headless 128-person update averaged 4.66 ms and peaked at 21.42 ms.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,676 frames with 37 visible at peak. Frame p99 8.775 ms. Four frames exceeded 30 ms. People p99 1.752 ms, peak 31.753 ms on frame 1659 with only 0.156 ms in near pose. Frame 8085 at 55.92 s took 95.905 ms including 93.406 ms thread CPU, 0.652 ms people process, 6.723 ms physics and 86.808 ms sim_client.proc. Of that client time 86.729 ms fell outside measured update, receive, inbox and dispatch. Next split tick send from pump overhead. The historical 255.7 ms hitch remains unresolved.

## Crowd glances · 2026-12-26

Linux Godot 4.5.2, llvmpipe. All [50 matched pairs](docs/reports/crowd-glance.md) retained 27–30 draws and 30,310 primitives. Each instance still uses 20 floats. Walkers update glance targets during gait updates and rotate head and hair vertices when turning. Physical M2 and MacBook Neo GPU cost remains unverified. An intermediate 128-person stress run peaked at 42.62 ms including 11.513 ms crowd drive, 13.166 ms crowd pose and 4.118 ms packing. The final people suite retained all walkers and averaged 4.94 ms with an 11.33 ms peak.

Three headless repeats per version of `test_cpu_cost_50_and_128_people` in AB BA AB order gave 128-person means of 4.27, 4.01, 3.99 ms before and 4.30, 4.25, 4.10 ms after. Average increase 0.13 ms. Run ranges overlap. The largest peaks were 11.64 and 9.03 ms respectively. These runs exclude shaders.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,690 frames with 37 visible at peak. People p99 1.693 ms, peak 12.221 ms. The only frame over 30 ms took 41.448 ms with 0.202 ms people process and 2.790 ms physics. The historical 255.7 ms frame remains unexplained.

## Crowd faces · 2026-12-26

Linux Godot 4.5.2, llvmpipe. The [22 close and 8 wide pairs](docs/reports/crowd-face.md) retained 27–30 draws and 30,310 primitives each. The added pixel work includes a screen derivative and up to four ellipse masks on crowd faces. GPU cost on M2 and MacBook Neo remains unverified. Headless `test_cpu_cost_50_and_128_people` kept every walker, averaged 5.21 ms at 128 and peaked at 29.73 ms, including 16.333 ms near leg work. The headless test excludes the shader.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,688 headless frames, 37 visible at peak. People p99 1.897 ms and peak 25.212 ms. Two frames exceeded 30 ms. Frame 531 took 37.640 ms with 30.182 ms physics. Frame 2640 took 44.072 ms with 14.195 ms near and 6.833 ms visibility. The sampling windows registered 30 and 50 ms of virtual CPU steal respectively. This does not isolate a game-side cause for the historical 63.9 ms physics spike or 255.7 ms hitch.

## Crowd transfer · 2026-12-25

Linux Godot 4.5.2. [22 matching llvmpipe pairs](docs/reports/crowd-transfer.md) retained 27–30 draws and 30,310 primitives. Still 20 floats per instance. Unchanged template counts skip redundant visibility calls and empty templates skip uploads. Walking adds one cosine per crowd pose refresh plus vertex arithmetic. Physical M2 and MacBook Neo GPU costs unverified. Headless `test_cpu_cost_50_and_128_people` kept all 128 walkers, averaging 3.81 ms and peaking at 5.48 ms. This excludes GPU work.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed across 8,688 frames, peak 37 visible. People p99 1.961 ms, peak 6.672 ms on frame 4239. New measurements attributed 0.029 ms to batch overhead and 0.005 ms to finishing foot contacts, leaving 0.032 ms outside measured phases. The sole frame over 30 ms took 30.938 ms with 0.818 ms people. The earlier 50 ms gap, 63.9 ms physics spike and 255.7 ms frame did not recur and remain unexplained.

## Beard shadow · 2026-12-25

Linux Godot 4.5.2. All [18 llvmpipe pairs](docs/reports/beard-shadow.md) retained 8–9 draws and 32,410 primitives. The near beard reuses strand noise and now scatters light on the exposed skin. M2 and MacBook Neo GPU costs unverified. Headless `test_cpu_cost_50_and_128_people` kept every walker, averaging 4.32 ms at 128 with a 9.19 ms peak. This test excludes shaders.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,687 frames with 37 visible at peak. People p99 1.801 ms. Frame 394 had the longest receive at 3.731 ms, including 3.717 ms inside native poll with zero frames returned. Two samples in that frame showed futex waits. The prior 31.505 ms receive did not recur.

Only frame 4595 exceeded 30 ms. It took 59.144 ms with 0.053 ms receive and 50.370 ms people process. Collect, visibility, rank, near and crowd together accounted for just 0.347 ms. Check the remaining people update sections on recurrence. The sampling window recorded 60 ms of virtual CPU steal, which cannot be assigned to a specific function. The 63.9 ms physics spike and 255.7 ms hitch remain unresolved.

## Speech teeth · 2026-12-25

Linux Godot 4.5.2. All [18 llvmpipe pairs](docs/reports/speech-teeth.md) retained 8–9 draws and 32,410 primitives. Extra scalar work is confined to open mouth fragments. M2 and MacBook Neo GPU timings unverified. Headless `test_cpu_cost_50_and_128_people` kept all walkers, averaging 3.84 ms at 128 with a 29.88 ms peak. Visibility took 19.774 ms and upper pose 0.373 ms at that peak. The shader does not run headless.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,684 frames with 37 visible at peak. People p99 1.882 ms, peak 21.324 ms including 15.014 ms upper arms with 20 ms virtual CPU steal in the sample window. Two frames exceeded 30 ms. Frame 1080 took 37.077 ms including 34.632 ms between phases with 30 ms CPU steal. Frame 3100 took 33.861 ms including 31.505 ms client receive, 14 of 15 process samples in `__futex_wait` and zero observed steal. Check receive synchronization on recurrence. Neither the historical 63.9 ms physics spike nor the 255.7 ms frame was reproduced.

## Beard edge · 2026-12-25

Linux Godot 4.5.2. The [18 matched llvmpipe pairs](docs/reports/beard-edge.md) kept 8–9 draws and 32,410 primitives per frame. The revised near shader reuses both noise samples. M2 and MacBook Neo GPU costs unverified. Headless `test_cpu_cost_50_and_128_people` kept all walkers and averaged 5.83 ms at 128 people. The 37.17 ms peak included 31.872 ms in upper-body pose with no mesh jobs. This run executes no shader.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,683 frames, 37 visible at peak. People p99 2.545 ms, max 11.559 ms. Three frames exceeded 30 ms. Their virtual CPUs registered 50, 30 and 30 ms of steal time in the sample windows. These counters cover the CPU and cannot be subtracted from individual frame times. Frame 3009 took 52.103 ms including 49.141 ms walk bookkeeping and 0.834 ms people.

After splitting near upper-body timing, the 128-person repeat averaged 5.23 ms and peaked at 23.75 ms with only 0.400 ms upper body. A 25 s walk repeat passed over 3,616 frames. Frame 1184 peaked at 49.510 ms with 40.421 ms people (p99 3.260 ms). Upper body took 0.992 ms including targets 0.058, gaze/spine 0.709, arms 0.021 and hair 0.083 ms. One crowd member took 30.011 ms. The same sample window registered 50 ms CPU steal. Repeat with per-member timings on dedicated hardware before attributing the delay. The 63.9 ms physics and 255.7 ms frame remain unresolved.

## Beard speech · 2026-12-25

Linux Godot 4.5.2. All [18 matched llvmpipe pairs](docs/reports/beard-speech.md) retained 8–9 draws and 32,410 primitives. The near shader extends lip arithmetic to beard vertices. M2 and MacBook Neo GPU cost unverified. Headless `test_cpu_cost_50_and_128_people` kept all 128 walkers, averaging 5.85 ms and peaking at 24.57 ms with 3.096 ms visibility. The shader does not run headless.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,654 frames, peak 37 visible. People p99 3.408 ms, peak 22.738 ms including 9.043 ms near drive. Five frames exceeded 30 ms. Frame 5730 lasted 72.436 ms with 0.252 ms people, 0.221 ms physics callbacks and 65.759 ms after physics. Main thread CPU 2.871 ms, runnable wait 1.021 ms. The external sampler had a 66.806 ms gap and recorded no quota throttles. Check host scheduling alongside engine timing on recurrence. Neither the historical 63.9 ms physics spike nor the 255.7 ms frame is explained.

## Mouth stability · 2026-12-25

Linux Godot 4.5.2. The [18 matched llvmpipe pairs](docs/reports/mouth-stability.md) kept 8–9 draws and 28,890 primitives each. The near face shader adds a screen derivative and scalar arithmetic. M2 and MacBook Neo GPU costs unverified. Headless 128-person updates averaged 6.58 ms and peaked at 92.75 ms, including 35.838 ms visibility, 25.96 ms near and 20.82 ms crowd. No shader execution in the CPU benchmark.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,669 headless frames with 37 visible at peak. People process p99 3.112 ms, peak 30.653 ms with 7.908 ms visibility and 17.157 ms near. Three frames exceeded 30 ms. Frame 7150 took 53.943 ms with 25.287 ms environment, 15.521 ms audio and 0.360 ms people process. The earlier 63.9 ms physics and 255.7 ms frame remain unresolved.

## Speech rounding · 2026-12-25

Godot 4.5.2 Linux. Across 18 [matched llvmpipe pairs](docs/reports/speech-rounding.md), each pair retained 8 or 9 draws and 28,890 primitives. The detailed shader now uses 16 instance uniforms. Active rounding adds a head rotation calculation and a vector upload per near speaker. Headless 128-person updates averaged 4.62 ms with a 23.36 ms peak. Physical M2 and MacBook Neo GPU costs unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,691 frames with 37 visible at peak. People process p99 2.619 ms, maximum 13.234 ms. Longest frame 18.775 ms. This walk does not isolate speaker cost. Neither the historical 63.9 ms physics spike nor the 255.7 ms frame reproduced. Both remain unresolved.

## Lower lip turn · 2026-12-25

Godot 4.5.2 Linux. All 18 [llvmpipe pairs](docs/reports/lower-lip-turn.md) kept 8 draws and 28,890 primitives. Headless 128-person updates averaged 4.48 ms, peak 10.00 ms. Physical M2 and MacBook Neo unverified.

A separate 30 s diagnostic on the starting geometry used `ULTRAREAL_WALK_S=30 strace -qq -ttt -T -e trace=clock_nanosleep,nanosleep -o delays "$GODOT" --headless --path game -s res://tests/run_tests.gd -- frametime_walk_laptop` with isolated saves and walk tracing enabled. Low processor mode was off, max FPS zero, physics 60 Hz. Of 4,449 completed main-thread clock sleeps across the process, maximum requested was 6.714 ms and longest syscall 10.589 ms. In the estimated route window (peak timestamp minus elapsed time, then 30 s), 3,756 sleeps peaked at 5.864 ms requested and 9.832 ms observed. Tracing adds overhead. This does not explain the earlier 106.586 ms gap.

Final `ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,687 frames with 37 visible at peak. People process p99 2.590 ms, maximum 11.006 ms. Only frame 5888 exceeded 30 ms, taking 34.712 ms with 0.200 ms people process, 1.296 ms physics and 0.114 ms between updates. The historical 63.9 ms physics and 255.7 ms frame remain unresolved.

## Chin profile · 2026-12-25

Godot 4.5.2 Linux. All 18 [llvmpipe pairs](docs/reports/chin-profile.md) retained 8 draws and 28,890 primitives. Headless 128-person updates averaged 4.86 ms, peak 8.77 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,668 frames, peak 37 visible, people p99 2.262 ms. Peak people process 25.257 ms on frame 3910 included 0.188 ms visibility and zero measured rig release. Neither prior visibility spike recurred.

Three frames exceeded 30 ms. Frame 5335 took 121.568 ms including 106.586 ms between updates (all 43 samples sleeping in hrtimer_nanosleep), 13.430 ms physics and 0.313 ms people process. Main thread CPU time 3.607 ms. CPU migration precluded steal comparison. The project defaults max_fps to zero and the walk sets no explicit cap. Capture effective engine pacing and requested sleep duration next to distinguish timer oversleep from a long requested delay. Frame 5792 had 49.636 ms physics callbacks overlapping 50 ms virtual CPU steal in a 59.83 ms window. Neither observation establishes the cause of the historical 63.9 ms physics or 255.7 ms frame.

## Ear attachment · 2026-12-25

Godot 4.5.2 Linux. All 18 [llvmpipe pairs](docs/reports/ear-lobe.md) kept 8 draws and 28,890 primitives. Headless 128-person updates averaged 4.68 ms, peak 59.12 ms including 27.8 ms visibility. Physical M2 and MacBook Neo unverified.

Zero seated weight now bypasses hip interpolation. Seven 1,200-update walking runs with FrameProbe enabled gave median total balance time 10.583 ms before and 9.815 ms after. Large variance precludes a speedup claim. Canonical male at 1.25 m/s, 60 Hz, tick 600 elapsed 255.672 ms injected, sit at 1200 and resume at 1350. Over 1,500 updates root transforms and hip positions matched exactly and maximum quaternion difference norm was 2.18e-7.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,673 frames with 37 visible at peak. People process p99 2.782 ms, peak 24.825 ms on frame 8043 including 24.263 ms visibility and 0.028 ms balance. Two frames exceeded 30 ms. Frame 7434 took 90.548 ms including 83.720 ms environment, 0.724 ms people process and 4.672 ms physics. The respective 30.18 and 93.97 ms sample windows overlapped 30 and 90 ms virtual CPU steal. This cannot establish attribution. Compare visibility on dedicated hardware before changing the population path. Historical 63.9 ms physics and 255.7 ms frame remain unresolved.

## Cheek profile · 2026-12-25

Linux Godot 4.5.2. All 18 [matched llvmpipe pairs](docs/reports/cheek-profile.md) retained 8 draws and 28,890 primitives. The filter adds mesh construction work only. The 128-person headless update averaged 5.01 ms and peaked at 11.14 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,689 frames with 37 visible at peak and people process p99 2.067 ms. Only frame 643 exceeded 30 ms. Of 31.499 ms, people took 28.958 ms including 27.763 ms in balance for four nearby poses. Legs took 0.091 ms including 0.066 solves, 0.003 webbing, 0.003 lap, 0.001 bag guidance and 0.018 unassigned. The previous leg gap did not recur. Virtual CPU steal increased 30 ms in the 33.31 ms window. The moving spike warrants a dedicated-host comparison before changing animation. Neither the 63.9 ms physics spike nor the 255.7 ms hitch reproduced. Both remain unresolved.

## Sleeve checks · 2026-12-25

Linux Godot 4.5.2. All 18 [llvmpipe pairs](docs/reports/sleeve-checks.md) retained 8 draws and 28,890 primitives. Near printed sleeves add fragment arithmetic. Physical M2 and MacBook Neo performance remains unverified. Headless 128-person main-thread updates averaged 4.10 ms and peaked at 11.38 ms.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,671 headless frames with 37 visible at peak and people process p99 2.137 ms. Four frames exceeded 30 ms. Longest frame 1562 took 49.957 ms including 7.447 ms physics callbacks, 31.350 ms after physics and 1.205 ms people process. All 14 after-physics samples were runnable. The 52.49 ms sampling window overlapped 40 ms virtual CPU steal accounting.

People process peaked separately on frame 2172 at 21.713 ms. The 0.079 ms near rig interval included 0.023 transform, 0.017 bones, 0.015 materials and 0.008 outdoors. The leg phase took 20.692 ms with just 0.150 ms through both leg solves. Isolate the subsequent lap, satchel and probe work if repeated. The 23.97 ms window overlapped 20 ms steal, which cannot identify a responsible callback. Neither historical 63.9 ms physics nor 255.7 ms frame reproduced. Both remain open.

## Jacket release · 2026-12-25

Godot 4.5.2 Linux. All 18 [matched llvmpipe pairs](docs/reports/jacket-settle.md) retained 8 draws and 28,890 primitives. Near open layers add one vec2 uniform and update it during release. Physical M2 and MacBook Neo costs remain unverified. Headless 128-person update averaged 4.64 ms and peaked at 36.56 ms including 29.256 ms visibility and 0.154 ms rig materials.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,651 frames with 37 visible at peak. People process p99 3.194 ms, peak 54.847 ms. Six frames exceeded 30 ms. Frame 453 took 58.968 ms with 53.862 ms in near rig updates, of which bone writes took 2.197 ms and materials 0.037 ms. Split global transform and outdoor-state timings next. CPU steal rose 60 ms during the 60.208 ms sample window, which cannot be assigned to a specific callback. The historical 255.7 ms hitch remains unresolved.

## Jacket motion · 2026-12-25

Godot 4.5.2 Linux. All 18 [matched llvmpipe pairs](docs/reports/jacket-motion.md) retained 8 draws and 28,890 primitives. Headless 128-person update averaged 4.35 ms and peaked at 9.11 ms. The near vertex shader does extra work. Physical M2 and MacBook Neo GPU costs remain unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,691 frames with 37 visible at peak. People process p99 2.103 ms and peak 17.490 ms. Longest frame 24.351 ms. This run did not reproduce the earlier collision spikes or the 255.7 ms hitch. The variation between prior runs remains unexplained.

## Jacket walk · 2026-12-25

Godot 4.5.2 Linux. All 18 [llvmpipe pairs](docs/reports/jacket-walk.md) retained 8 draws and 28,890 primitives. Physical M2 and MacBook Neo unverified.

Headless 128-person update averaged 5.44 ms with a 34.28 ms peak. Repeating test_cpu_cost_50_and_128_people in ABBA then BAAB order gave baseline means 4.44, 4.25, 4.79, 4.17 ms and revised means 6.25, 5.33, 5.35, 4.10 ms. Worst frames 40.07 and 33.62 ms respectively. Investigate the higher revised average on stable hardware. Alternating mesh builds in a single process for 32 matching male identities after four warmups gave middle samples 46.484 and 45.801 ms. No demonstrated speedup.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,659 frames with 37 visible at peak. People process p99 2.657 ms, peak 27.715 ms. Four frames exceeded 30 ms. Frame 362 took 63.173 ms with 38.747 ms collision scan and other work and 73 µs transform writes. Its sample window recorded 60 ms CPU steal. Frame 2081 took 52.057 ms with 38.923 ms transform writes and just 217 µs scan and other work. CPU migration prevented steal attribution. The 255.7 ms hitch remains unexplained.

## Neckline · 2026-12-25

Godot 4.5.2 Linux. All 18 [matched llvmpipe pairs](docs/reports/neckline.md) retained 8 draws and 28,890 primitives. The new smooth transitions add fragment work. Physical M2 and MacBook Neo GPU costs remain unverified. Headless 128-person update averaged 4.58 ms and peaked at 8.24 ms.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,687 frames with 37 visible at peak. People process p99 2.391 ms and peak 18.634 ms. Only frame 3012 exceeded 30 ms, taking 30.963 ms including 23.904 ms after physics and 0.466 ms people process. The historical 255.7 ms hitch remains unexplained.

## Jaw light · 2026-12-25

Godot 4.5.2 Linux. All 18 [llvmpipe pairs](docs/reports/jaw-light.md) retained 8 draws and 28,890 primitives. Headless 128-person update averaged 3.96 ms and peaked at 6.05 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,676 frames with 37 visible at peak. People process p99 2.582 ms and peak 23.840 ms. New client counters separate update, receive/queue, inbox/decode, dispatch and remaining work. Client totals were 99–186 µs across all three frames above 30 ms. Frame 5857 took 57.242 ms including 10.313 ms visibility, 13.272 ms crowd buffer and a 20.638 ms gap between physics ticks. CPU 4 steal increased 50 ms in a 59.313 ms sample window. This cannot be assigned to a callback. The historical 255.7 ms hitch and 40.185 ms client spike remain unexplained.

## Short crown · 2026-12-25

Godot 4.5.2 Linux. All 18 [llvmpipe pairs](docs/reports/short-crown.md) retained 8 draws and 28,890 primitives. Headless 128-person update averaged 4.73 ms and peaked at 17.19 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,682 frames with 37 visible at peak. People process p99 1.462 ms and peak 6.565 ms. New walk bookkeeping timings were 0.188 and 0.367 ms on the two frames above 30 ms. Frame 7200 took 43.936 ms with 40.185 ms in sim_client.proc and 0.670 ms in people process. The overlapping sample window recorded 40 ms CPU steal, which cannot be attributed to that callback. Split client processing on recurrence. The historical 255.7 ms hitch remains unresolved.

## Short hair · 2026-12-25

Godot 4.5.2 Linux. All 18 [llvmpipe pairs](docs/reports/sideburn.md) retained 8 draws and 28,890 primitives. Headless 128-person update averaged 4.32 ms and peaked at 8.21 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,679 frames with 37 visible at peak. People process p99 1.907 ms, peak 13.185 ms. Both frames above 30 ms had runnable samples and overlapping per-CPU steal readings. Frame 4795 spent 45.088 of 46.071 ms between phases with no physics. Frame 4796 spent 50.913 of 54.398 ms in process. Across its six physics ticks the new collision breakdown measured 24 µs writing transforms, zero acquiring or releasing bodies and 142 µs scanning and other overhead. Investigate process time outside measured systems. The prior 46.053 ms people physics spike and historical 255.7 ms hitch remain unexplained.

## Cheek shading · 2026-12-25

Godot 4.5.2 Linux. All 18 [matched llvmpipe pairs](docs/reports/cheek-seam.md) retained 8 draws and 28,890 primitives. The headless 128-person update averaged 4.90 ms and peaked at 9.95 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed across 8,660 frames, 37 visible at peak, seven frames above 30 ms. People process p99 1.771 ms, peak 32.391 ms at frame 2032 (24.769 ms near rig). Longest frame 5693 took 68.566 ms with 20.356 ms between phases and 46.053 ms inside people physics. All 15 callback samples showed runnable state. CPU 1 steal rose 70 ms over the 70.690 ms sample window, which cannot be assigned to the process or subtracted. No major faults or cgroup throttles in that window. Next split the collision loop into scanning, body acquire/release and transform writes on trace runs. Neither the historic 63.9 ms physics nor 255.7 ms frame spike is explained.

## Shoulder curve · 2026-12-25

Godot 4.5.2 Linux. All 18 [llvmpipe pairs](docs/reports/strap-curve.md) retained 8 draws and 28,890 primitives. Headless 128-person update averaged 5.03 ms and peaked at 8.27 ms during overlapping diagnostics. Physical M2 and MacBook Neo unverified.

Isolated `ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,684 frames with 37 visible at peak. People p99 1.933 ms, peak 16.368 ms (12.751 ms ranking at frame 4100). Two frames exceeded 30 ms. Frame 1486 took 42.487 ms including 19.841 ms after physics, 11.379 ms environment, 9.158 ms sim world and 1.062 ms people. Frame 4079 took 31.819 ms with 30.780 ms process and only 1.299 ms world. Investigate process outside world on recurrence. Per-CPU steal counters rose in both sample windows and cannot attribute a specific delay. The earlier trial during rendering peaked at 54.421 ms. Neither reproduced the 63.9 ms physics or 255.7 ms frame spike.

## Strap rest · 2026-12-25

Godot 4.5.2 Linux. All 18 [matched llvmpipe pairs](docs/reports/strap-rest.md) retained 8 draws and 28,890 submitted primitives per view. The headless 128-person update averaged 4.89 ms and peaked at 26.37 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,687 frames with 37 visible at peak. People p99 2.101 ms and maximum 17.144 ms. The only frame over 30 ms was 1172 at 33.575 ms, including 15.505 ms environment, 2.949 ms buildings, 2.895 ms terrain and 0.967 ms people process. The earlier 198.396 and 255.672 ms spikes did not recur and remain unexplained.

## Turn reach · 2026-12-25

Godot 4.5.2 Linux. All 18 [matched llvmpipe pairs](docs/reports/turn-reach.md) retained 8 draws and 28,890 primitives per view. The headless 128-person update averaged 4.50 ms and peaked at 9.97 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,650 frames, peak visible 37, people p99 2.120 ms and maximum 16.363 ms. Frame 6675 at 46.37 s took **198.396 ms**. World total 174.349 ms including people 0.270 ms. Physics interval 11.530 ms. No cgroup throttles or page faults in the sample. CPU steal advanced 190 ms across CPUs, which cannot be assigned to this thread. The first run only retained individual maxima for a subset of systems. Added per-frame world timings for the longest and sampled slow frames, with a sum check.

Repeat with breakdown passed over 8,662 frames, peak visible 37. Longest frame 7686 took 43.839 ms with 35.728 ms people process in 40.026 ms world work. All five slow samples reconciled. Neither the 198.396 ms spike nor the historical 255.672 ms hitch was explained by the repeat.

## Turn approach · 2026-12-25

Godot 4.5.2 Linux. All 18 [matched llvmpipe pairs](docs/reports/turn-approach.md) retained 9 draws and 41,446 primitives per view. Physical M2 and MacBook Neo unverified.

Headless 128-person update averaged 4.39 ms and peaked at 40.58 ms. Near promotion took 15.861 ms in the peak frame, with two mesh jobs. Gait took 1.304 ms. These wall times include scheduling delays.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,695 frames with 37 visible at peak. People p99 1.657 ms, maximum 7.195 ms. Whole-frame maximum 14.743 ms. The 128-person promotion peak did not recur in this smaller workload. The historical 255.672 ms frame remains unexplained. These are headless CPU measurements.

## Turning heel · 2026-12-24

Godot 4.5.2 Linux. All 18 [llvmpipe frame pairs](docs/reports/turn-contact.md) retained 9 draws and 41,446 primitives per view. Physical M2 and MacBook Neo unverified.

Headless 128-person update averaged 4.42 ms and peaked at 22.28 ms. At that peak, packing took 1.103 ms including 0.960 ms inside the buffer write interval (arguments, crowd.add and counter increment), maximum single write 0.540 ms. Upload is separate. These wall times include scheduling delays.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,681 frames with 37 visible at peak. People p99 2.295 ms. Three slow frames. Frame 3265 peaked at 37.805 ms including 2.145 ms physics. People took 26.139 ms, including 10.893 ms near pose and 6.139 ms visibility. Of 2.588 ms crowd packing, only 0.272 ms covered buffer writes. Investigate transform preparation and scheduling before changing buffer code. Neither the previous 16.787 ms packing peak nor the historical 255.672 ms frame recurred. Cause remains open.

## Heel contact · 2026-12-24

Godot 4.5.2 Linux. All 18 [llvmpipe frame pairs](docs/reports/heel-contact.md) retained 8 draws and 27,634 primitives per view. Physical M2 and MacBook Neo unverified.

Headless 128-person update averaged 4.12 ms and peaked at 33.00 ms. The peak included 20.024 ms in ranking (sorting, mesh requests, rig release and ordering), with two mesh jobs. Rig updates took 1.467 ms including 0.392 ms bones and 0.318 ms material controls. These durations include any scheduling delays.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,674 frames, peak 37 visible. People p99 2.308 ms. Three slow frames, maximum 35.445 ms including 1.481 ms physics. The separate people peak on frame 2018 was 26.810 ms, with 16.787 ms crowd packing and 9.313 ms crowd drive. Ranking took 0.015 ms. Near rigs took 0.036 ms including 0.012 ms bones and 0.009 ms material controls. The differing peaks do not establish a common cause. The previous 50.4 ms rig, 63.9 ms physics and 255.672 ms frame spikes remain unresolved.

## Forefoot release · 2026-12-24

Godot 4.5.2 Linux. Each of 18 [llvmpipe frame pairs](docs/reports/toe-release.md) retained 8 draws and 27,634 submitted primitives in a one-person preview. The headless 128-person update averaged 4.73 ms and peaked at 13.43 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed with 8,661 frames and 37 people visible at peak. People process median 0.495 ms and p99 2.552 ms. Four slow frames. The 91.093 ms maximum (2072) spent 2.231 ms on people, 1.290 ms in physics and 1.213 ms on the slowest leg pair. The 53.429 ms people peak (3631) spent 50.411 ms in near rig updates for two people, 0.039 ms solving both pairs and 0.148 ms on eight crowd members. No mesh jobs. Aggregate CPU steal rose 60 ms across CPUs in this sample, so the rig time cannot be attributed solely to code. Next split rig updates by skeleton and material work. The historical 63.9 ms physics and 255.672 ms frame spikes remain unresolved.

## Trouser hems · 2026-12-24

Godot 4.5.2 Linux. All 18 [matched llvmpipe frames](docs/reports/trouser-cuffs.md) retained 15 draws and 98,826 primitives per view. The change runs at mesh build time. The headless 128-person update averaged 5.46 ms and peaked at 11.46 ms. Physical M2 and MacBook Neo unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,621 frames with 37 people visible at peak. People process median 0.678 ms, p99 3.873 ms. Five slow frames. Frame 1148 took 91.596 ms including 56.780 ms in people, of which 17.127 ms covered leg poses across four steps. Physics took 3.819 ms. All 17 process samples were runnable or running. The maximum sampler gap was 10.016 ms and aggregate CPU steal advanced 80 ms across CPUs. This cannot establish how much time this thread lost. Next isolate leg work within each step. Neither the 63.9 ms physics spike nor the 255.672 ms hitch was reproduced or resolved.

## Footwear · 2026-12-24

Godot 4.5.2 Linux. All 18 [matched llvmpipe pairs](docs/reports/footwear.md) retained 15 draws and 98,826 submitted primitives. The near shoe shader adds arithmetic for panels and lacing. Draw counts do not measure GPU cost. Physical M2 and MacBook Neo unverified.

The 128-person update averaged 5.39 ms with a 12.21 ms peak. `ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed across 8,683 frames, 37 visible at peak. People p99 3.374 ms, maximum 37.730 ms. Whole-frame maximum 43.086 ms. The historical 255.672 ms stall did not recur and remains open.

## Blink trails · 2026-12-24

Godot 4.5.2 Linux. [Render comparison](docs/reports/blink-trails.md) on llvmpipe with FSR2 at 85%. No geometry, density or quality settings changed. Physical Macs unverified. The 128-person headless test averaged 4.57 ms and peaked at 12.73 ms.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,638 frames, 37 visible residents and 83 props at peak. People process p99 2.475 ms, peak 53.305 ms. The 81.704 ms peak frame (3549) spent 72.016 ms in physics, including 71.860 ms in people physics. The sampler had a 74.751 ms gap and the host CPU steal counter advanced 70 ms across the 84.466 ms bracket. Host interruption is plausible. The gap prevents finer attribution. The historical 255.672 ms hitch remains open.

## Lid motion · 2026-12-24

Godot 4.5.2, Linux. All 44 [llvmpipe pairs](docs/reports/lid-motion.md) retained 32,136 submitted primitives and matching 7–8 draws. Extra arithmetic is confined to the near eye shader. Physical M2 and MacBook Neo GPU costs remain unverified.

The headless 128-person update averaged 4.68 ms, peaking at 57.40 ms with 18.03 ms near and 33.83 ms crowd. No population or tier change. `ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,690 frames with 37 visible and 83 props at peak. People p99 1.904 ms, peak 32.520 ms. Only frame 1162 exceeded 30 ms, at 43.221 ms. The host CPU steal counter advanced 40 ms in the enclosing sample window. The 255.672 ms hitch remains unexplained.

## Turn blink · 2026-12-24

Linux, Godot 4.5.2. All 44 [llvmpipe frame pairs](docs/reports/turn-blink.md) retained matching 7–8 draws and 32,136 submitted primitives. The 128-person headless update averaged 4.76 ms and peaked at 11.14 ms. No density, tier or graphics setting changed. Metal shader cost and physical M2 and MacBook Neo performance remain unverified.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` failed the 60 ms people guard on run 1. 8,654 frames, 37 visible residents at peak, people p99 2.702 ms. Frame 8483 took 106.145 ms including 98.836 ms people and 6.138 ms physics. Two near pose steps accounted for 95.751 ms, including 43.954 upper body, 26.937 gait and 13.880 balance. CPU 4 accumulated 100 ms steal in a 107.260 ms bracket. All 47 in-frame samples found the thread runnable with no faults or throttling. Host contention is plausible. These counters cannot assign the cause or waive the failure.

The unchanged repeat passed. 8,655 frames, 37 visible, people p99 3.186 ms, peak 17.743 ms, longest frame 43.418 ms. Neither run reproduced the original 255.672 ms hitch.

## Lip profile · 2026-12-24

Godot 4.5.2 on Linux. The [44 llvmpipe frame pairs](docs/reports/lip-profile.md) retained matching 7–8 draws and 32,136 submitted primitives. The close face shader adds arithmetic. Its cost on Metal and performance on physical M2 and MacBook Neo remain unverified.

Two alternating headless runs per version of `HumanMesh.build`, canonical female long hair seeds 436–451, four warmups and 32 timed builds. Median 56.96/62.39 ms on 1acc21f and 55.64/54.66 ms revised. P95 76.71/86.62 and 80.92/77.17 ms respectively. Revised maximum 157.24 ms versus 120.19 ms before. No reliable speedup established.

The 128-person test averaged 4.48 ms and peaked at 13.66 ms. `ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,688 frames with 37 visible and 83 props at peak. People median 0.530 ms, p99 2.610 ms. Only frame 1858 exceeded 30 ms, at 31.392 ms including 17.269 ms people processing and 0.275 ms physics. The host CPU steal counter advanced 30 ms across the sample window. The earlier 63.882 ms physics interval and 255.672 ms hitch did not recur and remain unexplained.

## Stationary samples · 2026-12-24

Godot 4.5.2 headless Linux. Two alternating runs per version of 128 calls to PeopleSystem._sample_visible per step, camera moving, 5 warmup batches then 50 batches of 100 steps. Histories of 16 identical snapshots at 5 Hz, then 0/64/128 residents interpolating toward a new position. Median µs per step.

| Moving | 8161b4b | Revised |
| --- | --- | --- |
| 0 | 169 / 204 | 141 / 136 |
| 64 | 216 / 221 | 188 / 176 |
| 128 | 218 / 219 | 206 / 203 |

All-moving p95 rose from 288/272 to 297/457 µs. No consistent tail improvement. The 128-person update in `test_people:` averaged 5.62 ms and peaked at 13.42 ms. No population or quality settings changed.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed, 8,650 frames, 37 visible and 83 props at peak. People median 0.697 ms, p99 3.715 ms, peak 26.745 ms including 3.756 ms visibility. Frame 3730 peaked at 61.130 ms with 59.490 ms process time and 1.575 ms people. Frame 3119 included a 40.189 ms physics callback interval. Named systems totalled only 1.006 ms. Heartbeat lateness 37.159 ms, a 56.344 ms sampler gap and 60 ms CPU steal in the bracket suggest host interruption. The cause of the historical 63.882 ms physics interval and 255.672 ms hitch remains open. Physical Macs unverified.

## Shoulder hair · 2026-12-24

Godot 4.5.2 on Linux, physical M2 and MacBook Neo unverified. All 44 [matched frames](docs/reports/shoulder-hair.md) on llvmpipe retained 32,136 submitted primitives and matching 7–8 draws per pair. Across two alternating headless runs of 32 long hair builds after four warmups (seeds 436–451), medians were 62.25/54.49 ms on 8161b4b and 54.43/61.43 ms revised. No reliable speed change.

## Hair ends · 2026-12-24

Godot 4.5.2 on Linux. In all 44 [matched frames](docs/reports/hair-ends.md) llvmpipe submitted 32,136 primitives and the same 7–8 draws per pair. No change to population, settings or animation work. Physical M2 and MacBook Neo unverified.

Two alternating headless runs per version of `HumanMesh.build` with canonical female long hair and seeds 436–451, four warmups then 32 builds. Median times were 61.21/55.21 ms on 856af18 and 56.36/55.14 ms revised. P95 was 90.94/89.74 and 110.81/68.02 ms respectively. No reliable speed change. The 128-person update in `test_people:` averaged 6.00 ms and peaked at 17.55 ms.

`ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed over 8,606 frames, 37 visible residents and 83 props at peak. People median 0.888 ms, p99 4.985 ms. Four frames exceeded 30 ms. The largest recorded physics callback interval in those frames was 4.718 ms including 4.431 ms debris.

Frame 2832 peaked at 65.145 ms with 3.124 ms physics and 58.866 ms people processing (34.176 visibility, 12.901 near promotion, 10.874 near drive, 0.311 pose). The CPU steal counter advanced 60 ms across the sampling window. This suggests host contention but cannot establish cause. Neither the earlier 63.882 ms physics interval nor the 255.672 ms hitch recurred. Both remain unresolved.

## Cheek fall · 2026-12-24

Godot 4.5.2 on Linux. All 44 [before/after pairs](docs/reports/cheek-fall.md) retained matching draws and 32,136 submitted primitives on llvmpipe. No mesh collision solver runs per frame. Physical M2 and MacBook Neo unverified.

**Physics attribution.** The earlier frame 5353 spent 63.882 ms in one callback interval, with 27 runnable samples on CPU 2. No major or minor faults, throttling or runnable wait were recorded. CPU 2 accumulated 60 ms of steal over the 74.414 ms bracket. The recorded 64.616 ms of world work contrasts with only 1.9 ms during the historical 255.672 ms hitch. Neither log names the responsible callback. Do not assume a common cause.

The walk benchmark now differences cumulative FrameProbe physics times for each tick. It verifies nonnegative durations and that measured systems fit within the tick. Untimed work remains outside the breakdown. Probe cost is confined to testing.

**Before prop optimization, FAIL.** `ULTRAREAL_WALK_S=120 python3 tools/trace_walk_linux.py` with the new hair and timing probes, no concurrent render. 16,684 frames and 37 visible at peak. Frame 1989 spent 43.181 ms in prop physics out of 46.876 ms. The separate 138.336 ms peak (1195) broke the people-step guard at 92.107 ms, with 59.943 ms gait and 30.767 ms upper body. Heartbeat lateness 62.309 ms and CPU steal 140 ms over a 146.901 ms sampling window suggest contention. Those host counters do not excuse a failing run.

**Isolated prop cost.** Two alternating headless runs per version, 83 grounded sleeping SimBody props, 5 warmup batches and 100 measured batches of 200 calls to PropSystem._physics_process_body at 1/60 s. Median time per call fell from 14.49/12.01 µs to 0.225/0.220 µs. This measures scripted prop work only. It does not establish a whole-frame speedup.

The 128-person update averaged 5.27 ms and peaked at 11.57 ms. Mesh build medians 62.98/62.09 ms on d877d08 and 57.36/56.49 ms revised under the four-warmup, 32-build method below. No reliable build speedup established.

**After prop optimization, PASS.** Same 120-second walk, 17,170 frames, 37 visible and 98 props at peak in both runs. People p99 5.015 ms, peak 36.290 ms. Among the 26 frames over 30 ms the longest single prop callback was 3.115 ms. The largest physics callback interval was 20.609 ms, including 20.460 ms in people physics. The 110.658 ms peak frame spent 106.878 ms in process and 3.528 ms in physics. Neither run reproduced the historical 255.672 ms hitch. Different host load precludes attributing the change in peaks solely to the patch.

## Cheek contour · 2026-12-24

Linux Godot 4.5.2 llvmpipe retained identical draws and 32,136 primitives in all [44 matched frames](docs/reports/cheek-contour.md). Headless mesh build medians 60.45/54.83 ms on 24dc7e3 vs 62.25/50.73 ms revised (alternating runs, four warmups, 32 builds each, seeds 436–451). No clear change. The 128-person update averaged 5.09 ms and peaked at 19.51 ms. Physical M2 and MacBook Neo unverified.

The 25-second isolated Laptop walk via `python3 tools/trace_walk_linux.py` passed over 3,599 frames, with 37 visible at peak. People p99 was 4.825 ms and the longest frame was 48.013 ms. The historical 255.672 ms pause remains unresolved.

## Jaw locks · 2026-12-24

Linux Godot 4.5.2, llvmpipe. All [44 paired renders](docs/reports/jaw-locks.md) retained identical draw counts and 32,136 primitives. Two alternating 32-build runs per version after four warmups, female long hair seeds 436–451. Median build times 57.59/59.11 ms at cbc4327 versus 60.14/65.59 ms revised. This suggests a possible one-time build cost. The 128-person update averaged 5.93 ms, peak 46.40 ms including 38.47 ms in gait. No density or detail changes. Physical M2 and MacBook Neo unverified.

The original 255.672 ms log gives only 1.9 ms measured world work and no phase data. Baseline `ULTRAREAL_WALK_S=60 python3 tools/trace_walk_linux.py` passed (8,680 frames, 37 residents visible at peak). Frame 2721 peaked at 46.253 ms with 43.535 ms process, 2.270 ms physics and 1.125 ms on people. The revised Linux reporter groups main-thread states and kernel wait sites by individual callback intervals and gaps after the run. Samples are approximate, especially near boundaries. Empty spans give no evidence about thread state.

Revised 25-second Laptop walk via `python3 tools/trace_walk_linux.py` passed, 3,581 frames, peak 37 visible, people p99 5.678 ms. Frame 1206 took 49.050 ms including 44.775 ms in visibility and 0.281 ms in near poses. All 21 process samples showed the main thread runnable, no mesh jobs were active and the sampled virtual CPU recorded 50 ms steal around the frame. Steal is CPU-wide and cannot establish causality.

Revised 60-second repeat passed with 8,635 frames, peak 37 visible, people p99 3.974 ms. Frame 5353 peaked at 72.113 ms. One physics callback interval occupied 63.882 ms with 27 runnable samples, and the people update took 0.279 ms. The surrounding CPU steal counter rose by 60 ms. The original hitch remains unresolved. Three offline sampler tests passed via `python3 -B -m unittest discover -s tools -p test_trace_walk_linux.py`.

## Ear folds · 2026-12-24

Linux Godot 4.5.2 llvmpipe. All [44 render pairs](docs/reports/ear-folds.md) retained identical draw counts and 32,136 primitives. The 128-person CPU test averaged 4.70 ms, peak 9.38 ms. Two alternating 32-build headless runs per version (four warmups, female long hair seeds 436–451) gave medians of 59.36/45.66 ms on fe83988 and 55.93/55.31 ms revised. No clear change. Physical M2 and MacBook Neo unverified.

The isolated Laptop walk via `python3 tools/trace_walk_linux.py` passed with 3,619 frames, 37 visible at peak and 2.949 ms people p99. Longest frame 452 took 29.263 ms. Its two physics callback intervals took 225 and 59 µs with 175 µs between them, matching the full 459 µs span. Intervals run from the physics frame signal through the late test callback. Gaps include engine work and possible scheduling delays. The original 255.672 ms hitch remains unresolved.

## Ear clearance · 2026-12-24

Godot 4.5.2 Linux llvmpipe retained the same draw counts and 32,136 primitives in [44 paired frames](docs/reports/ear-clearance.md). Repeating the headless long-hair build protocol below vs c9cd5bc gave medians 64.87/70.54 ms baseline and 78.73/65.67 ms revised. No clear speed change. Real M2 and MacBook Neo unverified.

FAIL during concurrent software rendering and testing. An initial Laptop walk via `python3 tools/trace_walk_linux.py` hit 267.332 and 331.745 ms. Frames 2472 and 2721 spent 181.380 and 182.789 ms across 5 and 8 physics steps, with 26.383 and 16.582 ms on nearby poses. CPU 0 steal counters advanced 100 and 190 ms in the surrounding 270 and 336 ms windows. The samples cannot identify the cause of the historical 255.672 ms frame. For another occurrence, break down the time between individual physics callbacks and keep the renderer idle during headless timing.

PASS in isolation. The final Laptop walk recorded 3,534 frames, 37 visible at peak, 6.930 ms people p99 and 54.450 ms maximum frame. The separate 128-person test averaged 6.99 ms and peaked at 70.49 ms, including 40.493 ms in crowd packing with no mesh jobs. The historical hitch remains unresolved.

## Forehead and hairline · 2026-12-24

Linux Godot 4.5.2. All 44 [paired frames](docs/reports/fringe.md) on Vulkan llvmpipe retained matching draw counts and 32,136 primitives. Two alternating headless runs per build of 32 long-haired female mesh builds after four warmups, cycling seeds 436–451. Medians 79.04/67.62 ms at 18c5019 vs 70.09/63.99 ms revised. Peaks reached 172.66 ms baseline and 269.37 ms revised. These isolated synchronous builds do not measure frame latency. No reliable speedup established.

The 128-person test averaged 6.36 ms and peaked at 23.48 ms with 14.17 ms in nearby pose updates, including 6.03 ms on legs. No mesh jobs at that peak. Near meshes build on workers and normal collection checks completion first. The headless Laptop walk (`python3 tools/trace_walk_linux.py`) passed over 3,533 frames, 37 visible at peak, people p99 7.062 ms and slowest frame 34.005 ms. Historical 255.672 ms hitch unresolved. Physical M2 and MacBook Neo unverified.

## Temple locks · 2026-12-24

Linux Godot 4.5.2, [44 matched pairs](docs/reports/temple-locks.md) on Vulkan llvmpipe. Identical draws and 32,136 submitted primitives per frame. Repeating the glance release headless rig benchmark below against 4d73dfe gave median 37/38/37 vs revised 37/37/41 µs, p99 168/330/158 vs 162/190/193 µs. No clear change.

`test_cpu_cost_50_and_128_people` at 128 averaged 5.83 ms revised with a 64.57 ms peak (crowd drive 16.04, pose 18.47, pack 6.73 ms). Isolated repeats averaged 5.77 ms baseline and 5.01 ms revised with peaks of 39.72 and 11.33 ms. Variable peaks warrant further tracing.

`python3 tools/trace_walk_linux.py` passed for 3,617 headless Laptop frames, 37 visible at peak. People p99 3.587 ms. Frame 2343 took 42.929 ms including 13.144 ms people and 8.424 ms leg poses. Sampled CPU 3 recorded 40 ms steal over 46.016 ms. Attribution uncertain. No reproduction or fix of the historical 255.672 ms stall. Real M2 and MacBook Neo unverified.

## Glance release · 2026-12-24

Linux Godot 4.5.2. All 44 [matched close-ups](docs/reports/glance-release.md) retained draw and primitive counts on Vulkan llvmpipe. Three alternating headless runs per build with 200 warmups then 6,000 updates and rig applications. Outdoor female 442 tracked (−3, −0.44, 1.9) for 33 of every 90 ticks at 60 Hz. Median costs in µs were 37/36/52 at 74c11a7 and 39/37/38 revised. P99 was 204/199/283 versus 283/189/271. No clear speed change. The 128-person test averaged 5.00 ms, peak 12.13 ms.

The 25 s native Laptop walk via `python3 tools/trace_walk_linux.py` passed over 3,518 frames with 37 visible at peak. People p99 7.527 ms. Frame 2002 peaked at 74.923 ms with 36.613 ms on people, 0.073 ms on upper bodies and 33.940 ms between process and physics. CPU 0 steal advanced 70 ms in the surrounding 77.604 ms window. Attribution remains uncertain. The walk recorded no near gaze checks. The historical 255.672 ms pause remains unresolved. Physical M2 and MacBook Neo unverified.

## Corner glances · 2026-12-24

Linux Godot 4.5.2. All 28 [matched close-ups](docs/reports/corner-glances.md) retained draw and primitive counts on Vulkan llvmpipe. The final single-scan replay exactly matched the first two-scan revision's PNGs.

Two alternating pairs at 3fae206 and revised, six observers at the origin with fixed approaching walkers at (−1, 0, 1.5) and (1.3, 0, 1.93). At 60 Hz discard 300 warmup ticks, then measure 6,000 combined checks. Clear-view p99 was 25/41 µs before and 24/59 µs after. With the nearer walker screened it was 22/85 µs before and 31/52 µs after. Blocked-case median went from 5 to 8 µs. An initial second scan peaked at 23.164 ms, the single scan at 2.064 ms in the blocked case. The baseline also peaked at 10.129 ms, so these maxima do not establish a speedup.

The separate 128-person check averaged 4.98 ms and peaked at 12.07 ms. The 25 s native Laptop walk via `python3 tools/trace_walk_linux.py` passed over 3,622 frames with 37 visible at peak. People p99 3.297 ms, peak 14.805 ms and longest frame 17.761 ms. No near gaze checks were recorded on this route. The camera interpolation warning persists and the historical 255.672 ms hitch remains unresolved. Physical M2 and MacBook Neo unverified.

## Passing sightlines · 2026-12-24

Linux Godot 4.5.2. All 29 [matched pairs](docs/reports/sightlines.md) retained draw and primitive counts on Vulkan llvmpipe. The headless 128-person test averaged 4.53 ms, peak 8.64 ms.

Two alternating pairs at 85daf66 and revised with six outdoor observers checking a fixed approaching walker at (−1, 0, 1.5). At 60 Hz, discard 300 warmup ticks then time the six calls together over 6,000 ticks. Clear view p99 was 21/39 µs before and 67/21 µs after. Blocked view p99 was 22/44 µs before and 63/26 µs after. Over 6,300 ticks including warmup, moving the wall into view reduced blocked tracking from 14,580 observer ticks to nine while existing glances expired. Clear tracking remained at 14,718 observer ticks. The ray checks add work on query frames.

The 25 s native Laptop walk via `python3 tools/trace_walk_linux.py` passed over 3,622 frames with 37 visible at peak. People p99 was 1.606 ms, maximum 13.312 ms. The longest frame took 16.666 ms. The historical 255.672 ms hitch remains unresolved. Physical M2 and MacBook Neo unverified.

## Passing glances · 2026-12-24

[Matched replay](docs/reports/passby.md), Godot 4.5.2 on Linux llvmpipe. The native headless Laptop walk now times traffic and the gaze search. No change to population, render settings or timing gates.

- Two alternating pairs at a12990a and revised. Put 128 cars on one flat 65×65 terrain grid with three models and real collision bodies. After 10 warmups, time 100 tile notifications including the subsequent traffic callback if dirty. For distant tile (4, 6), median work fell from 1,052/1,031 µs to 1/1 µs. On the occupied tile it was 1,089/1,017 µs before and 1,052/1,021 µs after. This measures only the fleet update.
- During development, `ULTRAREAL_WALK_S=100 python3 tools/trace_walk_linux.py` passed over 14,456 frames with 37 residents visible at peak. Of 2,075 updates with gaze checks, p99 was 0.036 ms. Traffic peaked at 3.712 ms in 55 active updates. The longest frame (3576) took 60.770 ms with 54.315 ms in people visibility, zero in gaze search and traffic. CPU 4 steal advanced 50 ms in the 64.350 ms sample window. The overlap cannot establish cause.
- A discarded interpolation cache produced the same position and heading checksum across three alternating pairs of 2,000 updates for 128 walkers at 60 Hz and 5 Hz snapshots. Median visibility sampling shifted from 167–169 µs to 157–167 µs. P99 ranges overlapped and the worst cached sample reached 63.267 ms. No dependable tail improvement.

The final 25 s walk passed over 3,607 frames, peak 37 visible. People p99 2.362 ms, peak 34.087 ms. Frame 1164 took 67.149 ms with 0.980 ms on people and zero on traffic. The interval between the process tail and first physics signal took 62.376 ms, heartbeat lateness was 56.720 ms and the external sampler gap reached 59.705 ms. The standalone 128-person test averaged 5.06 ms with a 22.99 ms peak. Camera interpolation warnings persist. Neither peak establishes the cause of the original 255.672 ms event with only 1.9 ms measured world work. M2 and MacBook Neo unverified.

## Elbow release · 2026-12-24

Linux Godot 4.5.2. All 133 [matched pairs](docs/reports/waiting-variation.md) retained draw and primitive counts on Vulkan llvmpipe. Repeated after image analysis finished with the headless idle 803 method below. Three alternating runs per revision yielded median update and rig application times of 34/33/33 µs for both 2f5d2a8 and revised. P99 was 265/125/139 versus 300/148/133 µs. No clear speedup. The 128-person test averaged 4.51 ms with an 8.80 ms peak.

Laptop walk via `python3 tools/trace_walk_linux.py` passed over 3,623 frames with 37 visible at peak. People p99 2.153 ms, maximum 8.707 ms. Longest frame 533 took 12.927 ms including 0.734 ms on people and 0.055 ms on upper bodies. The camera interpolation warning persists. The 255.7 ms hitch remains unresolved. Physical M2 and MacBook Neo unverified.

## Free arms · 2026-12-24

Linux Godot 4.5.2. All 97 [frame pairs](docs/reports/waiting-arms.md) matched draw and primitive counts on Vulkan llvmpipe. Same headless idle 803 method as below. Three alternating runs per build gave median update and rig application times of 34/34/32 µs at 25330be and 35/34/33 µs revised. P99 was 287/288/151 versus 295/197/162 µs. The independent 128-person test averaged 4.12 ms, peak 26.01 ms including 18.37 ms on nearby residents. This peak exceeded the previous run's 11.26 ms. Shared CPU timing varies across runs.

Laptop walk via `python3 tools/trace_walk_linux.py` passed, 3,621 frames with peak 37 visible. People p99 2.432 ms, max 11.940 ms. Longest frame 744 took 21.469 ms, including 9.289 ms on people and 0.547 ms on upper bodies. Camera interpolation warning persists. The historical 255.7 ms hitch remains unresolved. Physical M2 and MacBook Neo unverified.

## Waiting pedestrians · 2026-12-24

Linux Godot 4.5.2. All 97 [matched frame pairs](docs/reports/idle-stance.md) retained draw and primitive counts on Vulkan llvmpipe. Three alternating headless runs per revision, 200 warmups then 6,000 pose updates and rig applications at 60 Hz for outdoor idle male 803. Median times in µs were 30/31/40 on 1233932 and 32/43/33 revised. P99 was 134/158/78 and 129/82/265 respectively. No clear speed improvement. The 128-person test averaged 3.98 ms and peaked at 11.26 ms.

Laptop walk via `python3 tools/trace_walk_linux.py` passed over 3,613 frames, peak 37 visible. People p99 2.921 ms. Frame 269 peaked at 39.908 ms with 29.508 ms on people including 15.919 ms in pose balance. CPU 1 steal advanced 40 ms in the surrounding 43.467 ms. This correlation cannot isolate the cost of the new shifts or explain the historical 255.7 ms hitch. The walk emitted a camera interpolation warning. Physical M2 and MacBook Neo unverified.

## Residential postboxes · 2026-12-24

[Postbox captures](docs/reports/postboxes.md) on Linux llvmpipe Vulkan. Two alternating pairs of the previous window daylight performance setup at 5a5c222 and revised. The entrance stayed at 187 draws, with 84,112 then 84,172 submitted primitives. Median of 18 process frame intervals was 310.2 ms (219.4–372.0) before and 321.3 ms (224.6–380.2) after. The 3.6% increase is inconclusive in software rendering. Physical M2 and MacBook Neo unverified.

## Window daylight · 2026-12-23

[Matched window captures](docs/reports/window-daylight.md) on Linux llvmpipe Vulkan, Godot 4.5.2. All six pairs retained draw and primitive counts. The front view stayed at 187 draws and 84,112 primitives. Three alternating pairs of front views with three warmup frames followed by nine process frame intervals each. Median over 27 intervals at 5e176e3 was 315.9 ms (range 177.0–370.5), revised 288.3 ms (176.9–346.4). This noisy software-rendered sample does not establish a speedup or predict Metal performance. No new texture reads or scene nodes. M2 and MacBook Neo unverified.

## Satchel timing · 2026-12-23

Linux headless, same repeated sit and stand benchmark below. Three alternating pairs against 069ebb4. Median µs per pose and rig apply 37/38/37 before and 39/38/37 after. P99 µs 143/265/137 before and 181/180/115 after. Maxima 37.824 and 3.415 ms. The 128-person test averaged 4.33 ms with an 8.90 ms peak. Physical M2 and MacBook Neo unverified.

Laptop walk via `python3 tools/trace_walk_linux.py` passed over 3,590 frames with peak 37 visible residents. People p99 2.669 ms, maximum 39.759 ms on frame 61. Longest frame 499 took 91.333 ms, including 1.176 ms on people and 2.416 ms total measured world work. CPU 3 steal advanced 90 ms in the surrounding 94.886 ms. This correlation does not establish the cause of the historical 255.7 ms stall.

## Satchel guide · 2026-12-23

Linux headless, three alternating pairs against a1bae02. Male seed 87, 60 Hz, alternate 60 ticks seated at 44 cm and 60 standing. Time pose and rig application for 6,000 updates after 200 warmups. Run medians in µs 34/39/39 before and 41/40/38 after, p99 140/519/598 before and 449/271/174 after. Maxima 20.022 and 34.161 ms respectively. No phase data for this outlier. The 128-person test averaged 5.66 ms and peaked at 15.96 ms. Physical M2 and MacBook Neo unverified.

Laptop walk via `python3 tools/trace_walk_linux.py` passed, 3,538 frames and peak 37 visible residents. People p99 6.490 ms. Frame 292 took 62.886 ms with 29.459 ms on people, 13.186 ms in upper body and 0.093 ms in the leg phase that includes the new reach. Peak people time 29.975 ms on frame 514 included 12.226 ms on balance. CPU 4 steal advanced 70 and 40 ms in those sampling windows. Shared VM counters cannot attribute these stalls or the historical 255.7 ms hitch.

## Seated satchel · 2026-12-23

Linux headless, three alternating pairs at b22446a and with satchel movement, same seated benchmark as below. Median µs per pose and rig application 32/31/30 before and 32/32/32 after. P99 µs 366/239/232 before and 327/262/208 after. Maxima 32.25 and 28.61 ms respectively. Physical M2 and MacBook Neo unverified.

The Laptop walk during this pass via `python3 tools/trace_walk_linux.py` passed across 3,615 frames, 37 people visible at peak. People p99 2.878 ms, max 13.887 ms. Longest frame 3060 took 62.741 ms with 0.788 ms on people. CPU 0 steal advanced 70 ms during a 63.604 ms sampling window, illustrating the imprecision of VM attribution. The 255.7 ms hitch remains unresolved.

## Seated elbows · 2026-12-23

Linux headless, three alternating pairs using the seated hands benchmark below at 9633748 and with shared elbow twist. Run medians in µs were 29/31/29 before and 29/31/39 after. P99 values were 115/220/98 before and 108/157/161 after. The 128-person test averaged 4.40 ms, peak 15.56 ms. No mesh, population or quality setting changes. Physical M2 and MacBook Neo unverified.

The Laptop walk via `python3 tools/trace_walk_linux.py` passed across 3,609 frames, peak 37 visible people. People p99 3.598 ms, max 9.217 ms. Longest frame 2094 took 56.652 ms with 34.140 ms in physics and 4.044 ms on people. CPU 2 steal advanced 50 ms in the enclosing 58.326 ms. This shared VM observation does not identify the cause of the earlier 255.7 ms hitch.

## Seated hands · 2026-12-23

Linux headless, three alternating pairs at 3e21393 and with lap reach. Male seed 87, seated at 44 cm, 60 Hz, 200 warmups then 6,000 near pose updates including rig application. Per-run median µs 22/22/23 before and 31/31/30 after. P99 µs 133/161/287 before and 255/323/260 after. One 32.318 ms outlier after, no phase trace in the microbenchmark. The 128-person test averaged 5.65 ms, maximum 18.26 ms. M2 and MacBook Neo unverified.

Laptop walk via `python3 tools/trace_walk_linux.py` passed over 3,606 frames with 37 visible at peak. People p99 3.561 ms, max 12.821 ms. Longest frame 1332 lasted 69.950 ms including 65.898 ms between callbacks and 1.372 ms on people. CPU 2 steal advanced 60 ms in the surrounding 71.584 ms, with zero faults and throttles. This is a correlation on a shared VM. The 255.7 ms event remains unattributed.

## Hitch investigation · 2026-12-23

The archived [255.672 ms frame](#hand-motion--2026-12-23) recorded 1.9 ms of measured world work, zero heartbeat lateness and no phase trace. Its attribution remains open. No limits or scheduling settings changed.

Two 90 s native Laptop walks on Linux via `ULTRAREAL_WALK_S=90 python3 tools/trace_walk_linux.py`, each with 37 visible residents at peak. The first at cefcb9f covered 13,012 frames, people p99 2.541 ms. Frame 1573 took 74.941 ms including 72.877 ms between callbacks. The CPU 3 steal counter advanced 70 ms in the enclosing 79.03 ms.

With fabric motion and fault sampling, 12,916 frames, people p99 3.577 ms. All 16 windows over 30 ms had zero main-thread major faults and zero cgroup throttle events. Frame 4620 took 87.943 ms with 4.949 ms on people, no near poses and a 32.32 ms sampler gap. Peak people frame 2572 took 54.035 ms with 49.506 ms on people. Near work took 48.892 ms including 2.796 ms solving poses and 4.598 ms applying rigs. CPU 2 steal advanced 50 ms in the surrounding 57.43 ms. VM counters can be reported late. No time subtracted and no conclusion about the original hitch.

Added timings for near drive and recovery, conversation partner search, contacts and footsteps. A final 25 s walk covered 3,619 frames, longest 28.238 ms, people p99 2.278 ms, maximum 7.126 ms. The unaccounted near intervals on the longest and peak people frames were 0.008 and 0.012 ms. This verifies coverage on those frames only. Capture another long stall before attributing it.

## Fabric motion · 2026-12-23

Linux, Godot 4.5.2. The 49 [paired frames](docs/reports/fabric-motion.md) on llvmpipe Vulkan retained 7,095 vertices, 13,992 triangles and matching per-frame draws. Three alternating headless runs for seed 87, 6,000 timed pose.update and rig.apply_pose calls after 200 warmups each. Median µs before 36, 37, 38 and after 39, 37, 38. Corresponding p99 µs before 125, 159, 286 and after 213, 145, 158. One revised call took 23.127 ms. These are shared VM CPU measurements. No physical M2 or MacBook Neo test.

With 128 people the update averaged 4.53 ms, peaking at 37.06 ms with 26.85 ms in visibility. No density, tier or graphics changes.

## Trouser folds · 2026-12-23

Linux, Godot 4.5.2, llvmpipe Vulkan. [Walker 87](docs/reports/trouser-folds.md) retained 7,095 vertices and 13,992 triangles. All 25 matched frames retained 27,994 submitted primitives and the same eight or nine draws. Two alternating runs of 40 headless HumanMesh.build calls after five warmups each gave medians of 51.81 and 48.10 ms before, 46.69 and 49.97 ms after. Variation exceeds any consistent change.

The headless 128-person test averaged 5.28 ms per people update and peaked at 13.48 ms. Separately, `python3 tools/trace_walk_linux.py` passed with 3,619 frames, 37 visible residents at peak and people p99 2.780 ms. Frame 1895 took 36.942 ms, including 20.137 ms between callbacks, 11.546 ms in physics and 2.012 ms in people updates. CPU 2's steal counter advanced 40 ms in the surrounding 44.39 ms. This cannot explain the historical 255.672 ms hitch. Physical M2 and MacBook Neo performance unverified.

## Thumb web · 2026-12-23

Linux, Godot 4.5.2, llvmpipe Vulkan. Walker 88 changed from 6,995 vertices and 13,822 triangles to 6,981 and 13,812. The 25 [matched frames](docs/reports/thumb-web.md) each kept three draws. Submitted primitives dropped from 27,644 to 27,624.

Headless Linux, unchanged population settings. The 128-person test averaged 4.71 ms per people update and peaked at 29.65 ms, with 24.98 ms in crowd pose and zero mesh jobs. Separately, `python3 tools/trace_walk_linux.py` passed with 3,617 frames and 37 visible residents at peak. People p99 was 3.110 ms and maximum 7.664 ms. Frame 648 took 53.114 ms, including 51.152 ms between callbacks and 0.577 ms updating people. CPU 4's steal counter advanced 60 ms in the surrounding 54.85 ms window. This coarse accounting cannot attribute the frame or explain the earlier 255.672 ms hitch. Physical M2 and MacBook Neo unverified.

## Sleeve edge · 2026-12-23

Linux, Godot 4.5.2, llvmpipe Vulkan. Walker 89 retained 7,079 vertices and 13,946 triangles. All 25 [paired views](docs/reports/sleeve-edge.md) kept three draws and 27,892 submitted primitives.

Headless Linux with unchanged population settings. The 128-person test averaged 4.91 ms per people update, maximum 28.21 ms. At peak the crowd took 22.25 ms, including 7.99 ms in drive and 11.41 ms in pose, with zero mesh jobs. Separately, `python3 tools/trace_walk_linux.py` passed with 3,608 frames, at most 37 visible people, people p99 3.620 ms and maximum 9.201 ms. Longest frame 24.135 ms. These runs do not explain the 255.672 ms hitch or establish performance on physical M2 or MacBook Neo laptops.

## Wrist skin · 2026-12-23

Godot 4.5.2 on Linux, llvmpipe Vulkan. In 25 [paired views](docs/reports/wrist-skin.md), walker 88 changed from 7,003 vertices and 13,878 triangles to 6,995 and 13,822. Each frame kept three draws and submitted primitives fell from 27,756 to 27,644. Walker 89 also saved 56 triangles at the same draw count.

The headless 128-person test averaged 4.57 ms per main-thread people update and peaked at 11.48 ms. Separately, `python3 tools/trace_walk_linux.py` passed with 3,623 frames, 37 residents visible at peak, people p99 2.584 ms and maximum 7.464 ms. Longest frame 12.443 ms. This run cannot explain the historical 255.672 ms hitch or establish performance on physical M2 or MacBook Neo hardware.

## Knuckles · 2026-12-23

Godot 4.5.2 on Linux, llvmpipe Vulkan. Across 25 [paired renders](docs/reports/knuckles.md), walker 88 went from 7,041 vertices and 13,890 triangles to 7,003 and 13,878. Draws stayed at three and submitted primitives dropped from 27,780 to 27,756 per frame.

Headless Linux, unchanged population settings. The 128-person test averaged 4.36 ms per main-thread people update, maximum 9.01 ms. Separately, `python3 tools/trace_walk_linux.py` passed over 3,621 frames with 37 residents visible at peak. People updates took 2.563 ms at p99 and peaked at 11.981 ms. Longest frame 19.658 ms. The 255.672 ms hitch remains unexplained. Physical M2 and MacBook Neo unverified.

## Rounded fingertips · 2026-12-23

Godot 4.5.2, Linux. All 25 [matched views](docs/reports/fingertips.md) on llvmpipe Vulkan kept 3 draws and 27,780 primitives. Alternating headless builds of the canonical female seed 442 mesh (5 warmups then 40 calls to HumanMesh.build per run) gave median times of 50.03 and 50.00 ms before, 49.79 and 49.91 ms after. No meaningful speed change established.

The 128-person test averaged 3.96 ms and peaked at 14.45 ms per people update. Separately, `python3 tools/trace_walk_linux.py` passed over 3,606 frames with up to 37 visible residents and people p99 of 2.586 ms. Frame 1320 took 44.945 ms, including 42.955 ms for people and 0.327 ms for four nearby poses. All 19 in-frame samples were runnable on CPU 2. Its steal counter advanced 40 ms within the surrounding 46.29 ms. This does not establish causation or explain the historical 255.672 ms frame. Physical M2 and MacBook Neo unverified.

## Independent fingers · 2026-12-23

Godot 4.5.2 on Linux. The [walking replay](docs/reports/inner-fingers.md) kept 3 draws and 27,780 primitives in each of 25 matched views on llvmpipe Vulkan. Each near rig adds eight bones and no vertices. Three alternating headless runs of 6,000 pose and rig updates after 200 warmups on the same walker gave medians of 33, 33 and 32 µs before and 37, 38 and 36 µs after. This measures the CPU calls only. M2 and MacBook Neo Metal cost remains unverified.

## Building unload · 2026-12-23

Godot 4.5.2, headless Linux. A dropped building chunk used to wait for its worker before discarding the result. With a deliberately delayed 256 ms worker the main-thread drop took 256.607 ms at 23e88fa and 0.024 ms after. Explicit flush still waited for completion. This isolates the blocking call with a controlled delay.

Separate stress test without injected delays. Pack the first N saved suburb 7 building records from the entrance replay into a detail-1 chunk. Start its normal build, time immediate drop_chunk and flush outside the timed section. Median of seven trials in ms. These are forced unloads with varying workloads, not measured frequencies on a route.

| Buildings | Components | Before | After |
| ---: | ---: | ---: | ---: |
| 1 | 118 | 2.750 | 0.015 |
| 4 | 630 | 10.838 | 0.037 |
| 8 | 1,402 | 25.631 | 0.076 |
| 16 | 2,790 | 53.072 | 0.176 |

The separate 128-person test averaged 4.68 ms per people update with a 32.17 ms maximum. Native Laptop preset, `ULTRAREAL_WALK_S=120 python3 tools/trace_walk_linux.py`. The initial 90 s walk covered 13,021 frames, people p99 2.849 ms, longest frame 32.512 ms. The revised 120 s walk covered 17,350 frames, people p99 2.656 ms, longest frame 51.858 ms. Both peaked at 37 visible residents with the original stall thresholds. The durations and host scheduling differ. The revised walk counted zero building_dropped_busy events.

Frame 10110 took 36.956 ms with 32.917 ms spent updating four poses including 18.866 ms in upper-body work. All 15 main-thread samples inside the frame were runnable on CPU 0. Its steal counter advanced 30 ms within the enclosing 38.19 ms sample window. Coarse VM counters can register late. Frame 4470 was longer but spent zero time on nearby poses. The [original 255.672 ms event](#hand-motion--2026-12-23) remains unattributed. Repeat with a native Instruments trace when physical Mac hardware is available.

## Walking fingers · 2026-12-23

Godot 4.5.2 on shared Linux. [Walking hands](docs/reports/walking-fingers.md) kept 7–8 draws and 27,788 primitives on software Vulkan. Three alternating runs of 6,000 headless updates after 200 warmups on that walker at 60 Hz timed HumanPose.update and HumanRig.apply_pose together. Medians in microseconds were 31/30/31 before and 33/34/34 after. The change costs about 3 µs per nearby free-handed walker in this test. The 128-person main-thread test averaged 5.25 ms and peaked at 19.71 ms. No Metal measurements.

Five 25 s headless runs of `python3 tools/trace_walk_linux.py` with the Laptop preset, up to 37 visible residents, unchanged quality, population and stall gates. Runs 1–3 precede the leg rest cache. Runs 4–5 include it. Times in ms.

| Run | Frames | People p99 | People peak | Pose within people peak | Longest frame | People within longest |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 3604 | 3.324 | 21.596 | 0.771 | 39.657 | 0.721 |
| 2 | 3610 | 2.902 | 16.332 | 15.691 | 35.251 | 0.701 |
| 3 | 3604 | 4.251 | 25.030 | 1.971 | 30.050 | 25.030 |
| 4 | 3599 | 4.082 | 19.694 | 6.751 | 54.488 | 17.656 |
| 5 | 3574 | 5.068 | 22.041 | 5.253 | 103.145 | 4.535 |

Run 2 spent 15.254 ms of its peak people update in leg IK. Cache four fixed inverse bases per pose and skip unused seated and lying targets. Peaks moved between phases, so these runs cannot establish a latency reduction. On run 4, all 18 samples inside frame 2750 found the main thread runnable. The enclosing window overlapped 50 ms of virtual CPU steal. In run 5, frame 1296 took 103.145 ms with 3.199 ms of nearby poses and 10.719 ms total measured world work. All 42 samples in the frame found the main thread runnable on CPU 3. The enclosing 107.374 ms window included 110 ms of virtual CPU steal accounting in 10 ms ticks. These counters can register late and cannot establish exact attribution. No time was deducted. The [31.404 ms pose update](#walking-wrists--2026-12-23) predates these substep timers. The [255.672 ms frame](#hand-motion--2026-12-23) had only 1.9 ms of timed world work. Neither event can be attributed retrospectively. Retain thread states, wait sites, and substeps for the next spike.

## Walking wrists · 2026-12-23

Godot 4.5.2, Linux software Vulkan. All 19 [wrist views](docs/reports/walking-wrist.md) retained their original 7–8 draws and 27,788 primitives. Two scalar states per near pose, no extra bones.

`python3 tools/trace_walk_linux.py` passed on shared Linux (25 seconds, 3,608 headless frames, peak 37 visible, people p99 2.911 ms). Frame 1318 took 38.622 ms. Within 34.959 ms of people work, four near poses took 31.404 ms to update and 2.195 ms for rig writes. Thirty other walkers took 0.434 ms plus 0.036 ms for upload. The 41.24 ms sampling window overlapped 40 ms of CPU steal accounting. These wall times cannot isolate solver cost. Check pose substeps on a less contended host. The 255.7 ms hitch did not recur. M2 and MacBook Neo untested.

## Domestic curtains · 2026-12-23

Godot 4.5.2 on shared Linux, llvmpipe Vulkan. [Matched windows](docs/reports/drapes.md) retained 187 draws and 84,112 primitives frontally and 151 draws and 69,630 primitives obliquely. Nine frontal process-frame intervals after three warmup frames gave medians of 337.48 ms before and 326.08 ms after. Short software runs are noisy. The shader adds arithmetic without additional texture reads. Metal cost on M2 and MacBook Neo remains unverified.

`python3 tools/trace_walk_linux.py` passed with 3,593 frames in 25 seconds and up to 37 visible residents. Crowd p99 was 3.048 ms. Frame 1033 peaked at 56.307 ms with 42.539 ms in people processing. The sampling gap reached 23.43 ms and virtual CPU steal accounting overlapped the frame, so attribution within the crowd update needs finer tracing. The 255.7 ms hitch remains open.

## Street entrances · 2026-12-23

Godot 4.5.2, Linux llvmpipe Vulkan. Across [six isolated entrances](docs/reports/entrances.md), draw calls stayed at 187, 185, 153, 174, 74 and 201 respectively. Summed primitives fell from 473,270 to 465,910 (1.56%). Leaves now use 100, 132 or 164 triangles versus 180. Different layouts can still split batches in multi-building chunks.

`python3 tools/trace_walk_linux.py` passed the native headless Laptop walk (25 s, 3,602 frames, 37 visible residents peak). Crowd p99 was 3.429 ms. Its 26.540 ms peak occurred on frame 520. The longest frame (2268, 63.692 ms) spent 61.252 ms in world updates including 2.524 ms on people. The CPU sample window overlapped 60 ms of virtual CPU steal accounting, which cannot establish attribution. Break down non-crowd world updates next. No reproduction of 255.7 ms. M2 and MacBook Neo untested.

## Backpack pocket · 2026-12-23

Godot 4.5.2 on shared Linux. [Six walking views](docs/reports/pack-pocket.md) used 7–9 draws each on software Vulkan, unchanged per camera. The near wearer went from 8,113 vertices and 15,950 triangles to 8,211 and 16,142. At tick 60 rendered primitives rose from 31,910 to 32,294. Two alternating runs of 40 headless mesh builds after five warmups for female seed 442 gave medians of 54.50 and 48.44 ms before, 56.24 and 55.57 ms after. Both revised medians were higher. There is no new per-frame pose work. The 128-person headless check averaged 4.26 ms with a 34.01 ms peak, including two mesh jobs. Physical M2 and MacBook Neo costs remain unverified.

## Hair and frame tracing · 2026-12-23

[Replay and references](docs/reports/hair-motion.md). Godot 4.5.2 on shared Linux. Both software Vulkan views reported 11 draws and 61,074 primitives. The two near meshes retained 15,526 vertices and 30,532 triangles. Two bones were added per near rig and at most one extra rotation is sent per update. The [pair benchmark](#isolated-cpu-costs) gave median CPU times of 0.080, 0.083 and 0.084 ms before, 0.087, 0.086 and 0.112 ms after. The median of medians rose by 0.004 ms. The isolated 128-person test averaged 5.06 ms and peaked at 40.99 ms. No Metal measurements.

Native Laptop walks, 25 s each, up to 37 visible residents throughout the series. All timings in ms. The first six runs used a development sampler. The last used `python3 tools/trace_walk_linux.py` after import, with GODOT set. No graphics, population or guard thresholds changed.

| Run | Frames | People p99 | People peak | Longest frame | People within that frame |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before 1 | 3574 | 5.027 | 38.118 | 70.766 | 4.907 |
| Before 2 | 3619 | 2.866 | 9.456 | 24.569 | 2.837 |
| Before 3 | 3613 | 3.308 | 10.228 | 34.317 | 0.941 |
| After 1 | 3620 | 2.259 | 6.763 | 29.289 | 1.009 |
| After 2 | 3614 | 3.693 | 15.086 | 46.358 | 0.985 |
| After 3 | 3617 | 2.769 | 21.758 | 39.499 | 1.004 |
| Final sampler | 3604 | 2.740 | 39.490 | 54.566 | 39.490 |

Host scheduling is a plausible contributor to some smaller pauses. During the 46.358 ms frame, all 20 samples placed the runnable main thread on CPU 1. Its steal counter advanced by four 10 ms ticks while the heartbeat reported no delay over 20 ms. The final sampler saw 30 ms of CPU 3 steal around a 31.853 ms frame and zero around a 33.097 ms frame. The longest frame crossed CPUs, preventing attribution. These coarse counters cover the enclosing sample window and can update late. No time was deducted. An empty 25 s headless loop capped at 144 Hz peaked at 22.172 ms. Neither the control nor the walks reproduced the [255.672 ms event](#hand-motion--2026-12-23). That historical frame still lacks enough data to assign a cause.

Use `ULTRAREAL_WALK_TRACE=1 tools/test_godot.sh frametime_walk_laptop` to record the first 128 frames of at least 30 ms and the overall maximum without the Linux sampler. Check phase timings and completed heartbeat sleeps on the same frames before changing simulation budgets.

## Collar clearance · 2026-12-23

Godot 4.5.2, Linux software Vulkan. Both reverse captures reported 10 draws and 63,568 primitives. The near wearer retained 8,113 vertices and 15,950 triangles. With the same alternating 40-build method as below, median build times were 54.49 and 54.48 ms before, 53.21 and 49.64 ms after. No speedup inferred. The headless test_cpu_cost_50_and_128_people check averaged 3.21 ms for 128 people with a 17.06 ms peak. The 50-person case peaked at 54.55 ms including 45.63 ms in near updates. The earlier 255.7 ms route pause remains unresolved.

## Curved straps · 2026-12-23

Godot 4.5.2 on Linux. The near pack adds 48 vertices and 96 triangles, bringing the matched wearer to 8,113 vertices and 15,950 triangles. Two alternating runs of 40 headless HumanMesh.build calls after five warmups for female seed 442 gave medians of 49.96 and 49.83 ms before, 49.09 and 48.82 ms after. This small difference may be noise. The headless test_cpu_cost_50_and_128_people check averaged 3.90 ms per 128-person update, peaking at 10.14 ms. No new per-frame solver or crowd geometry. The earlier 255.7 ms route stall remains open.

## Strap grip and frame timing · 2026-12-23

[Close-up and fit measurements](docs/reports/strap-grip.md). Shared Linux VM, Godot 4.5.2, native headless Laptop walk. Run `ULTRAREAL_NO_SKIP=1 tools/test_godot.sh frametime_walk_laptop`, setting `ULTRAREAL_WALK_S=75` for the extended runs. Each reached 37 visible residents. Timings in milliseconds. The original 250 ms stall threshold and 60 ms people limit remain in force.

| Walk | Frames | World p99 | People median | People p99 | People peak | Frame peak |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 75 s baseline plus phase timers | 10,838 | 4.425 | 0.642 | 2.513 | 50.167 | 61.976 |
| 75 s stationary shortcut and early webbing | 10,781 | 4.405 | 0.587 | 2.169 | 30.157 | 122.982 |
| 25 s final webbing 1 | 3,611 | 5.087 | 0.729 | 2.886 | 18.227 | 58.227 |
| 25 s final webbing 2 | 3,612 | 4.540 | 0.753 | 2.732 | 14.833 | 36.159 |
| 25 s final webbing 3 | 3,613 | 4.562 | 0.722 | 2.739 | 9.095 | 62.800 |
| 25 s after capsule fix | 3,613 | 4.922 | 0.742 | 2.972 | 29.645 | 41.937 |

The earlier [255.672 ms frame](#hand-motion--2026-12-23) has no phase breakdown. In the 123 ms repeat peak, 95.2 ms elapsed between the first and last physics callbacks. The three pre-fix 25 s peaks spent 1.334, 1.216 and 0.527 ms on people respectively. The first peak spent 51.0 ms after the last physics callback. The other two spent 32.9 and 61.0 ms between the last process callback and the next physics signal. These intervals include engine work and scheduling. Linux main-thread schedstat recorded 55.6, 32.1 and 50.5 ms on CPU and under 0.12 ms runnable wait in the three peak frames. These counters cannot distinguish host interruptions inside a VM. We cannot attribute the historical stall to a specific callback.

The [headless pair method](#isolated-cpu-costs) gave medians of 0.082, 0.081, 0.081 ms before and 0.083, 0.082, 0.096 ms with webbing. Median p99 rose from 0.437 to 0.466 ms. The isolated 128-resident test averaged 4.87 ms with a 21.18 ms peak. These numbers do not establish a whole-game speedup or predict Metal performance.

In a separate headless loop, 128 stationary people received one snapshot every 12 updates at 60 Hz with a 240 ms display delay. Across two alternating runs of 2,400 measured updates after 110 warmups, median time fell from 0.159 and 0.093 ms to 0.065 and 0.065 ms with identical position checksums. P99 varied from 0.266–0.323 ms before to 0.259–0.422 ms after. This isolates stationary sampling only.

After the capsule fix, frame 2,011 spent 13.668 ms on visibility and 7.582 ms on near people. The peak moved again. Trace visibility and engine waits on target hardware before attributing a cause.

## Hand motion · 2026-12-23

[Matched views and fit checks](docs/reports/hand-motion.md) compare 3431474 with a2db6de on Linux. Godot 4.5.2 software Vulkan reported 11 draws and 63,058 rendered primitives in all four samples of each close-up. The pair retained 16,052 vertices and 31,524 body triangles. The rig grows from 22 to 32 bones, and the upload skips fingers whose pose is unchanged. The 128-walker replay still returned fingerprint 3404096658 for 120 updates and four byte-identical PNGs.

Under the [headless pair method](#isolated-cpu-costs), three alternating runs of 2,400 timed updates gave median times of 0.077, 0.073 and 0.077 ms before and 0.080, 0.078 and 0.079 ms after. The corresponding p99s were 0.349, 0.217 and 0.335 ms before and 0.314, 0.240 and 0.228 ms after. The 0.002 ms rise in the median of medians is small relative to run variation.

The 128-walker check in `tools/test_godot.sh test_people` averaged 3.91 ms with a 7.90 ms peak. Its crowd loop took 1.523 ms at the median and 4.184 ms at p99. The [previous intermittent spikes](#crowd-and-stance--2026-12-23) remain open.

`ULTRAREAL_NO_SKIP=1 tools/test_godot.sh frametime_walk_laptop` ran the same native 25-second route three times, with up to 37 residents visible. Times in milliseconds.

| Run | Frames | World work p99 | People median | People p99 | People peak | Longest whole frame | Guard |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | 3,578 | 4.342 | 0.656 | 2.195 | 11.578 | 255.672 | FAIL |
| 2 | 3,589 | 5.827 | 0.735 | 2.868 | 44.221 | 67.152 | PASS |
| 3 | 3,608 | 4.590 | 0.672 | 2.179 | 38.034 | 52.340 | PASS |

The first run breached the unchanged 250 ms wall-time guard. Measured world sections accounted for only 1.9 ms of that frame and the heartbeat recorded no delay over 20 ms. The cause remains unknown. Both repeats passed. The people subsystem passed its 12 ms p99 and 60 ms single-update limits in all three runs. A full-frame trace with timestamps for engine, physics and thread scheduling is still needed if the stall recurs. No Metal or physical Mac test was run.

## Crowd and stance · 2026-12-23

Godot 4.5.2, headless, shared Linux VM. [Replay and measurements](docs/reports/crowd-stance.md). The earlier [186.15 ms people update](#dense-crowd-stress-check) included 184.33 ms in the per-person crowd loop, before the MultiMesh upload. This pass caches each resident's scale, each slot's exact basis and clothing, and invariant gait terms. Movement and arm and leg data still update on the original schedule. The cost is two small slot arrays and a scale per resident. No population, tier, shader or graphics setting changed.

### Walking stress test

For a paired profile of b311743 and 6a06e45, use `--headless --path game -s res://tests/run_tests.gd -- test_cpu_cost_50_and_128_people` with private saves and logs. In temporary copies, record each people update, crowd loop, pose and buffer preparation with microsecond ticks. The short runs use eight 128-person samples per build, steps 62–240 of each. For the longer run use [128, 128] in place of [50, 128], 960 frames, reverse z travel after 480, and run old/new/new/old. Retain steps 62–960 of each. All measured frames submitted 128 walkers. Mesh readiness changes the near/crowd split during warmup. Times in ms include probe overhead.

| Profile | Frames | Crowd median | Crowd p99 | People median | People p99 | People peak | People over 16.67 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Short, earlier | 1,432 | 2.152 | 4.893 | 4.282 | 9.143 | 37.865 | 5 |
| Short, revised | 1,432 | 1.911 | 5.152 | 4.160 | 10.051 | 58.799 | 2 |
| Long, earlier | 3,596 | 2.089 | 6.094 | 4.536 | 11.554 | 106.405 | 15 |
| Long, revised | 3,596 | 1.699 | 5.181 | 3.995 | 9.948 | 57.025 | 6 |

In the long runs the crowd pose median fell from 1.088 to 0.958 ms and preparing its instance data fell from 0.398 to 0.205 ms. Restricting to 16 rigs and 112 crowd members gave crowd medians of 2.048 and 1.668 ms over 3,295 and 3,316 updates respectively. The short runs had worse tails. A separate revised test before the extra probes peaked at 78.71 ms including 53.54 ms in the crowd. These results support a reduction in routine cost. They do not establish a bound on rare pauses.

In the 57.025 ms update, the crowd loop used 25.649 ms, including 23.590 ms for one person. Pose took 1.223 ms and preparation took 0.232 ms across **all** crowd members. The main thread's Linux schedstat runtime delta was 55.996 ms with zero run queue delay. A separate monitor sampling /proc/stat observed five 10 ms ticks of steal time on vCPU 3 in the enclosing interval. The thread was on vCPU 3 at both ends. A 60.402 ms baseline update similarly coincided with six ticks on vCPU 4. The coarse counters and unobserved migration between samples prevent exact attribution. No such trace exists for the original 186 ms update.

The checked-in stress test now records the slowest resident, drive and grounding, pose, buffer preparation, separate upload, and heartbeat lateness. It still checks scaling and now verifies full submissions and the sum of the phases. The slowest resident is included in the phase totals.

**Five direct repeats on 00948e4** used the same command and filter as the earlier five runs that caught the 186.15 ms update. All passed. The 128-person people-update peaks were 23.77, 17.83, 27.39, 10.18 and 13.45 ms. The corresponding maximum crowd-loop times across each run were 11.72, 9.95, 6.58, 5.69 and 8.30 ms. The 50-person peaks were 87.96, 13.75, 22.09, 10.73 and 25.46 ms. The worst of these included 49.88 ms in the crowd, 30.16 ms in near rigs and two pending mesh jobs. A separate run in the 35-test people suite peaked at 10.87 ms with 128 walkers. The rare hitch remains open. Next trace a long instance write with a sampling profiler and thread scheduling events on hardware, keeping the full population.

### Conversation and Laptop walk

Using the [headless pair method](#isolated-cpu-costs), three alternating runs of 2,400 timed updates gave pair medians of 0.071, 0.070, 0.066 ms before and 0.082, 0.080, 0.077 ms after. Pair p99s were 0.845, 0.421, 0.375 ms before and 0.814, 0.496, 0.762 ms after. The more active hands and hips add about 0.010 ms at the median of medians.

Run `ULTRAREAL_NO_SKIP=1 tools/test_godot.sh frametime_walk_laptop`. Each run covers 25 seconds of suburb 7. Run 3 includes the final clothing clearance adjustment for near talkers.

| Run | Frames | Peak visible | World work p99 | People median | People p99 | People peak | Crowd at people peak |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 3,520 | 37 | 11.054 | 1.037 | 6.210 | 43.416 | 0.563 |
| 2 | 3,581 | 37 | 6.900 | 0.774 | 3.514 | 38.259 | 1.058 |
| 3 | 3,542 | 37 | 7.835 | 0.857 | 4.357 | 31.748 | 30.741 |

The first peak included 34.471 ms collecting mesh results with the heartbeat 27.33 ms late. The second spent 25.447 ms on visibility. Frame 526 on the third walk recorded 30.523 ms in buffer preparation and 30.454 ms on one of 23 crowd members, with 0.060 ms in pose and 0.039 ms in upload. The heartbeat did not detect a process-wide delay. An individual thread or vCPU pause is still possible. These CPU measurements do not give Metal frame rates. Real M2 and MacBook Neo performance remains unverified.

## Conversation gaze · 2026-12-23

The [matched replay](docs/reports/attention.md) compares 047f441 with the new eye and brow motion. Four reverse-angle samples used 11, 10, 7 and 7 draws on both builds. Geometry stayed at 16,052 vertices and 31,524 triangles for the pair. The shader now handles the brow and eye in smaller regions. This Linux software Vulkan capture cannot measure Metal performance.

With the same Godot 4.5.2 [headless pair method](#isolated-cpu-costs) as below, three alternating runs gave the following CPU milliseconds per update of both speakers. The median of the three medians rose by 0.010 ms. Only a nearby pair uses the new gaze calculation. The distant crowd buffer is unchanged.

| Build | Pair medians | Pair p99s | Highest peak |
|---|---|---|---:|
| 047f441 | 0.059, 0.064, 0.062 | 0.266, 1.090, 0.879 | 50.152 |
| Gaze | 0.072, 0.065, 0.088 | 1.718, 0.761, 0.266 | 40.080 |

The [native Laptop walk](game/tests/test_sim_frametime.gd) includes visibility and rig recycling. Run `ULTRAREAL_NO_SKIP=1 tools/test_godot.sh frametime_walk_laptop`. Each row covers 25 seconds in suburb 7. Peak visibility was 37 residents each time. CPU times in ms on the shared Linux host.

| Build | Frames | World p99 | People p50 | People p99 | People max | Result |
|---|---:|---:|---:|---:|---:|---|
| 047f441 | 3,532 | 7.738 | 0.899 | 4.247 | 97.972 | FAIL |
| 047f441 | 3,529 | 7.060 | 0.908 | 3.506 | 62.253 | FAIL |
| Gaze and rig reuse | 3,596 | 5.798 | 0.839 | 3.572 | 33.134 | PASS |
| Gaze and rig reuse | 3,596 | 6.285 | 0.830 | 3.602 | 15.256 | PASS |

The earlier runs exceeded the 60 ms single-update limit. All four were within the 12 ms people p99 limit. Both revised peaks had zero pending mesh jobs. Visibility and ranking took 22.420 and 2.261 ms in the first. Near processing took 14.700 ms in the second. Peak costs vary too much to attribute the difference to rig reuse. A separate [one-slot test](game/tests/test_people.gd) reproduced an unnecessary second rig when the nearest speaker changed. The revised handoff kept one rig throughout. The camera interpolation warning appeared on both builds.

### Dense crowd stress check

`tools/test_godot.sh test_cpu_cost_50_and_128_people` exercises walkers without conversation. It guards how average cost scales. Its first revised run peaked at 121.49 ms with 128 people. Two separate repeats per build gave 128-person averages of 4.28 and 4.55 ms on 047f441 and 4.90 and 4.61 ms after the changes. Peaks were 44.48 and 8.10 ms earlier, then 62.43 and 50.87 ms revised. The earlier build also hit 103.94 ms at 50 people.

The test now records the substeps of the slowest update. Five instrumented repeats on the revised build using `--headless --path game -s res://tests/run_tests.gd -- test_cpu_cost_50_and_128_people` gave 128-person peaks of 6.49, 15.41, 6.07, 12.17 and **186.15 ms**. The last peak included 184.33 ms across 112 crowd members and 1.00 ms across 16 nearby rigs, with zero pending person mesh jobs. All repeats passed the scaling check. The hitch remains unresolved. Next measure crowd pose and buffer writes separately and compare wall time with thread CPU time to distinguish computation from scheduling delays.

## Conversation · 2026-12-23

[Matched views and street references](docs/reports/conversation.md) compare 6494485 with the articulated faces on shared Linux, Godot 4.5.2. Both versions of the pair have 16,052 vertices and 31,524 triangles. The four reverse-angle samples had 11, 10, 7 and 7 draws in each version with Vulkan llvmpipe. The near rig adds one bone and sends a two-component material parameter only on change. GPU time on Metal remains unmeasured.

### Isolated CPU costs

Run the [capture tool](game/devtools/pedestrian_capture.gd) with `--headless --path game -s res://devtools/pedestrian_capture.gd -- "$OUT" talk_cost` and isolated log and save paths. Each of three runs times 2,400 updates after 480 warmups at a simulated 60 Hz. Alternating builds, the median pair update rose by 3 µs. Tail costs varied substantially. The maximum was 35.390 ms on the first revised run.

| Version | Three pair medians, ms | Three pair p99s, ms | Median combined mesh build, ms |
|---|---|---|---:|
| Earlier | 0.060, 0.056, 0.059 | 0.450, 0.325, 0.300 | 133.0 |
| Speaking | 0.062, 0.067, 0.062 | 1.633, 0.538, 0.439 | 124.7 |

In a separate headless check, searching backwards through the latest positions reduced the median cost of sampling 37 residents from **0.055 to 0.024 ms**. The three old medians were 0.057, 0.055 and 0.055 ms. All three revised medians were 0.024 ms. The accumulated first resident's z coordinate was identical. To reproduce, push 31 positions per person at 5 Hz with z increasing 0.26 m per packet. Time only `Person.sample(6.0 + (frame % 12) / 60.0 - 0.24)` for all 37 over 4,800 updates after 210 warmups.

### Native Laptop walk

`ULTRAREAL_NO_SKIP=1 tools/test_godot.sh frametime_walk_laptop`, 25 seconds in suburb 7, up to 37 visible residents. CPU times in ms. The latest [walk test](game/tests/test_sim_frametime.gd) ran with both builds. Each row represents a separate run.

| Version | Frames | World p99 | People p50 | People p99 | People max |
|---|---:|---:|---:|---:|---:|
| Earlier | 3,605 | 5.877 | 0.872 | 3.163 | 25.181 |
| Speech | 3,579 | 7.491 | 0.938 | 4.007 | 14.878 |
| Speech | 3,581 | 5.337 | 0.819 | 3.525 | 59.591 |
| Earlier | 3,574 | 5.992 | 0.876 | 4.032 | 47.327 |
| Speech + recent samples first | 3,574 | 8.148 | 0.932 | 4.784 | 30.707 |
| Speech + recent samples first | 3,583 | 5.182 | 0.843 | 2.992 | 23.253 |

All six runs passed the 12 ms people p99 limit. Whole-route timings overlap. The isolated saving does not establish a faster full frame. On the two final peaks the crowd loop used 21.736 of 30.707 ms and 19.268 of 23.253 ms. Both exceed a 60 Hz frame budget. At the largest intermediate peak (59.591 ms), near processing took 25.452 ms, mesh collection 0.005 ms and occupancy 0 ms. The probes leave part of this peak unattributed. Profile sampling, ranking and crowd updates separately on the next pass. The existing camera interpolation warning appeared on both versions.

## Facial profiles · 2026-12-23

[Same six heads in four views](docs/reports/facial-profiles.md) compared with 1fcd271 on Godot 4.5.2, Linux software Vulkan. The portrait set differs from the six walking characters below. Both versions of the portrait set total 44,089 vertices and 86,746 triangles. Draw counts across the four captures were 28, 14, 28 and 13 in both versions. The shader does additional arithmetic on nearby faces. Equal draw counts do not predict GPU time.

Headless mesh build time in ms per character, timed around `HumanMesh.build` after one warmup set. Each run measured five sets of six, alternating the order of the two builds between runs.

| Version | Three run medians | Median of medians |
|---|---|---:|
| 1fcd271 | 76.76, 73.72, 68.61 | 73.72 |
| Revised | 71.87, 68.93, 70.12 | 70.12 |

These are one-time mesh builds. The run ranges overlap. No sustained Mac frame rate follows from these numbers.

### Walking with the Laptop preset

`ULTRAREAL_NO_SKIP=1 tools/test_godot.sh frametime_walk_laptop` ran headless on shared Linux with native simulation, suburb 7, 384 m load radius, 5.5 m/s and up to 37 visible people. After a workspace disconnect, both versions ran again in sequence and then in reverse order. Timings are CPU milliseconds per update on the 25 s route. World work sums timed callbacks.

| Version | Frames | World work p99 | People p50 | People p99 | People max | Buildings p99 |
|---|---:|---:|---:|---:|---:|---:|
| 1fcd271 | 3,621 | 4.297 | 0.733 | 2.559 | 9.238 | 0.288 |
| 41958f8 | 3,607 | 5.579 | 0.828 | 3.174 | 39.967 | 0.419 |
| 41958f8 | 3,585 | 6.922 | 0.844 | 4.608 | 36.313 | 0.575 |
| 1fcd271 | 3,606 | 5.745 | 0.880 | 3.024 | 30.119 | 0.525 |

All four passed the 12 ms people p99 threshold. Both revised p99 samples were slower, by 0.615 and 1.584 ms. Median times overlapped and the unchanged building system varied appreciably too. A separate run before the disconnect with the new geometry and an intermediate shader measured 3.311 ms people p99 and 5.991 ms world p99. Rendering was disabled in the walks. The extra shader work is unmeasured on hardware.

The revised peak of 39.967 ms can cause a hitch. Profile main-thread work as new pedestrians enter view before adding per-frame face updates. Both builds also logged the camera interpolation warning from the headless harness.

## Pedestrians and occupied homes · 2026-12-23

The [matched cameras and walking clip](docs/reports/pedestrians-and-homes.md) compare the street with 93a1386. Godot 4.5.2 on the four-core Linux cloud instance drew the pictures through Vulkan llvmpipe. The timing checks ran headless, separately.

| Same inputs | Earlier | Revised |
|---|---:|---:|
| Six nearby characters, total vertices | 50,916 | 43,831 |
| Six nearby characters, total triangles | 101,112 | 86,132 |
| Building instances, 57 properties | 25,212 | 23,055 |
| Building triangles across instances | 529,119 | 521,245 |
| Building MultiMesh groups summed across 26 chunks | 609 | 650 |
| Outline combinations, 45 occupied houses and rentals | 35 | 38 |
| Combinations including gable, shutters, awning and garage details | 35 | 44 |

The [pedestrian capture](game/devtools/pedestrian_capture.gd) prints vertex and triangle counts before skinning. The [neighbourhood audit](game/devtools/neighbourhood_audit.gd) uses suburb 7, the 256 m test harness and Laptop building detail rules. Eleven planted borders add 6,556 triangles and nine groups to this sample. The reduced distant sash offsets their geometry cost. The group count rose 6.7%. It counts populated batches, including off-camera buildings. It is not a GPU timer.

### CPU timing as each change landed

With the rendering jobs stopped, `ULTRAREAL_NO_SKIP=1 tools/test_godot.sh sim_frametime` passed both 40 s flights and all three 25 s walks on two isolated runs. The second included shoe and car contacts. After the heel correction, `frametime_walk_laptop` passed again. Each walk used a 384 m load radius, 5.5 m/s camera speed and up to 37 visible people. Values are CPU milliseconds per update. The world column sums the timed world callbacks.

| Version, transport and preset | Frames | World work p99 | People p99 | Slowest people update | Buildings p99 |
|---|---:|---:|---:|---:|---:|
| Appearance and motion, native Laptop | 3,617 | 3.975 | 2.138 | 24.650 | 0.200 |
| Including contacts, IPC High | 3,618 | 4.642 | 2.286 | 10.967 | 0.233 |
| Including contacts, native High | 3,617 | 4.614 | 2.480 | 10.601 | 0.309 |
| Including contacts, native Laptop | 3,622 | 4.045 | 2.135 | 7.177 | 0.275 |
| Including heel pivot, native Laptop | 3,599 | 4.688 | 2.268 | 29.869 | 0.282 |

The original Laptop walk measured 4.014 ms for world work and 1.965 ms for people at p99. The last sample was 0.674 ms higher for world work and 0.303 ms higher for people. The slowest people update exceeded a 60 Hz frame interval, within the project's 60 ms single-update limit. Each row reflects a single run on shared hardware. The differences cannot establish the marginal cost of each change.

An earlier IPC walk concurrent with software rendering reached 24.44 ms p99 for people and failed the 12 ms budget. Both isolated reruns retained the same limit. The [matched contact captures](docs/reports/pedestrians-and-homes.md#why-the-walker-looked-like-he-was-floating) had equal draw counts, but shading cost is unmeasured. Sustained M2 and MacBook Neo frame times, GPU load, thermals and power consumption still require physical hardware.

## Street life and room layouts · 2026-12-23

[Street and interior captures](docs/reports/street-life.md) on the shared Linux host, four x86-64 CPU cores, Godot 4.5.2. The CPU-only checks and Vulkan software renders cannot establish performance on an M2 or MacBook Neo.

| Measurement | Earlier pass | Revised pass |
|---|---:|---:|
| Building vertex references across instances in the 57-property Laptop exterior sample | 1,463,604 | 1,048,065 |
| Building triangles in the same sample | 487,868 | 511,957 |
| Building MultiMesh groups in the same sample | 536 | 614 |
| Near vehicle triangles, three models in mesh order | 1,800 / 1,800 / 1,824 | 1,764 / 1,788 / 1,848 |
| Distant vehicle triangles per model | 568 | 520 |
| Pine pixels disconnected from the main silhouette at 125 m | 15.4% | 2.8% |
| Spruce pixels disconnected at 125 m | 4.1% | 0.14% |
| Crown local contrast at 125 m, same sampling as the geometry reference of 7.91 | 1.93 | 7.24 |
| Adult support toe error immediately after switching to a nearby rig, 60 Hz flat walk | 669.6 mm | under 0.05 mm |
| Suburb 7 path samples below grade | 269 / 16,170 | 97 / 32,340 |
| Clinic seat to visitor position including standing up | 11.60 m | 5.28 m |

* The façade comparison covered the same 57 shell designs before the changes to interior partitions. Sharing vertices on planar faces cut vertex references by 28.4%. Triangles rose by 4.9% and group count by 14.6%. Groups are a batching cost. The front walks add another 4,536 triangles across 56 lots in existing concrete mesh surfaces. The grade check took 15 samples per top triangle. Some steep joins still have up to 15.6 cm of height difference.
* In the 28-variant tree geometry check, the near triangle budget stayed the same. The middle tier gained 9.3% more vertices and used 3.9% less card area, with less than 1% change in triangles. The silhouette and contrast comparisons use fixed views of generated trees. They measure image continuity, without supplying an absolute realism score.
* The four-wheel terrain fit on 30 cars gave 3.7 mm median absolute error, 13.02 mm at the 95th percentile and 19.03 mm maximum. Moving cars use the same geometry and four contact samples. At rest the traffic node suspends frame processing until a change arrives.
* From `core`, `GOMAXPROCS=2 go test ./pop -run '^$' -bench '^BenchmarkDriveStream$' -benchmem` measured 1,923 ns per sample of 39 cars, 0 B and 0 allocations on an AMD EPYC 7763. This warm sample alternates two approach times, checks visibility and emits the changed fleet. It excludes route construction, serialization, physics and drawing.
* In the Laptop clinic capture, 1280 × 720 with a 224 m streaming radius and 110 m detail radius, the renderer reported 1,218 draws and 1,363,775 primitives looking back along the street, then 738 draws and 1,311,151 primitives from the footpath view. Vehicle rendering used at most three groups. Shadows and additional passes can submit each group more than once.

### Headless walk at the standard 384 m Laptop radius

With the software renderer stopped, `ULTRAREAL_NO_SKIP=1 tools/test_godot.sh sim_frametime` passed all five checks. Each walk ran for 25 s at 5.5 m/s with up to 37 visible people. The table reports the 99th percentile of the instrumented main-thread work and of the people update. The two times overlap. They exclude GPU drawing.

| Preset and transport | Frames | World work p99 | People p99 | Slowest people update |
|---|---:|---:|---:|---:|
| High, IPC | 3,587 | 5.72 ms | 3.05 ms | 51.65 ms |
| High, native | 3,606 | 4.92 ms | 2.94 ms | 19.06 ms |
| Laptop, native | 3,616 | 4.01 ms | 1.97 ms | 24.81 ms |

The first suite shared the four CPUs with rendering and other tests. One native flight had two frames over 250 ms and three walk checks exceeded their CPU budgets. Those failures did not recur in the isolated run. The isolated runs measure CPU load only.

## Neighbourhood geometry and placement · 2026-12-22

Linux x86-64 cloud workspace, four shared CPU cores, Godot 4.5.2. These are counts and errors from headless tests. The windowed game also ran with software Vulkan (Mesa llvmpipe). Neither set of runs measures Apple GPU throughput.

| Check | Baseline | Current |
|---|---:|---:|
| Reversed taper, 20 shipped broadleaf variants, levels 1 and 2 | 1,219 / 1,484 | 0 / 1,484 |
| Clusters without an intersecting neighbour, same sample | 372 / 1,625 | 75 / 1,628 |
| Retained leaf planes within 15° of horizontal or vertical | 4,426 / 4,686 | 832 / 4,692 |
| Near clustered tree triangles submitted across 20 variants, full vs compact | 73,312 | 61,824 |
| Distinct indexed vertices, full vs compact | 85,552 | 68,320 |
| Tire contact error in mm on 120 tires, level vs grade fit, median | 24.54 | 3.70 |
| Same contact error, 95th percentile | 122.15 | 13.02 |
| Same contact error, maximum | 170.44 | 19.03 |
| Bargeboards across 103 gabled roof runs, suburb 7 | 1,192 | 412 |
| Exterior wall samples shaded as plaster under 45 cm eaves, 32 orientations | 1,764 / 5,184 | 0 / 5,184 |

Commands and definitions are in [the review](docs/reports/neighbourhood-realism.md). The taper and clump comparison uses the shipped species seeds in VegetationLibrary.SPECS at 13ceae0 and after generation changes. The compact comparison in `tools/test_godot.sh vegetation` uses identical new meshes on both sides. Ultra keeps full indices. Keeping source arrays for live switches adds about 7.42 MiB on the compact path. Lower GPU submission does not guarantee an equivalent frame-time change.

`tools/test_godot.sh parked_car` measured 1,800 / 1,800 / 1,824 close triangles for the sedan / hatchback / crossover, 568 distant triangles each and one surface per model. The comparison uses the lowest wheel edge against the bilinear height grid. The tires have no independent suspension. The revised wheel faces trade 40–56 triangles per car for a material calculation on the visible close rims. The isolated GPU cost of that calculation is unmeasured.

In two instrumented runs of `test_pause_menu_ops_while_paused_native`, shutdown took 6,865 ms before the terrain cancellation fix and 429 ms after. The core had acknowledged shutdown in 6 ms and 18 ms respectively. These are single observations on a shared runner. `TestCancelledOverviewStopsStartingRegions` cancels a nine-region request during the first computation and checks that only that first result enters the cache. Both transports passed the pause test with instrumentation removed.

`cd core && go test -run '^TestLocalLife$' -v ./pop` checked days 120–126 in five synthetic rolling-hills settlements. These use the population test terrain, separate from the rendered suburb. The test enumerates planned local stops, verifies staff presence at each visit midpoint and checks for overlapping reservations at the same place. Children accompanying adults are counted with them.

| Seed | Residents | Shifts | School days | Shop visits | Café visits | Appointments | Saturday visits |
|---|---:|---:|---:|---:|---:|---:|---:|
| 7 | 112 | 113 | 59 | 79 | 21 | 12 | 42 |
| 42 | 109 | 122 | 10 | 94 | 68 | 11 | 55 |
| 1234 | 145 | 130 | 57 | 120 | 57 | 12 | 70 |
| 2841 | 99 | 84 | 55 | 90 | 11 | 5 | 41 |
| 97103 | 103 | 97 | 30 | 78 | 23 | 5 | 33 |
| **Total** | **568** | **546** | **211** | **461** | **180** | **45** | **241** |

The `BenchmarkTick` allocation check reported 0 B/op, 0 allocs/op for 50, 200 and 1,000 active residents (100 iterations each). This excludes rendering and querying far residents.

### Laptop CPU check

`ULTRAREAL_NO_SKIP=1 tools/test_godot.sh native_frametime_walk` exercised the same 25-second walk at 5.5 m/s in suburb 7. Both walks used a 384 m stream radius and reached 34 visible residents. The table reports 99th-percentile main-thread times in milliseconds. World time sums the instrumented sections per frame before computing the percentile. Each subsystem percentile is computed separately.

| Preset | Frames sampled | World | People | Vegetation | Grass | Buildings |
|---|---:|---:|---:|---:|---:|---:|
| High | 3,530 | 7.28 | 3.57 | 1.26 | 0.45 | 0.40 |
| Laptop | 3,598 | 5.22 | 2.88 | 0.58 | 0.25 | 0.34 |

Both passed with no frames above 250 ms. In a separate run that overlapped software rendering, High stalled for 292.5 ms and exceeded the 60 ms people-step limit. Laptop passed in that run. The comparison above is a single pair after closing the software renderer. The 28% difference is specific to measured CPU work on this route. The tests run headless and exclude GPU cost, so they cannot predict delivered FPS on either MacBook.

### Image checks

Measurements below use 8-bit luma on the original PNGs before JPEG export. Origins are top left. The review used a 59° vertical field of view and output at 1280 × 720 on Low. Exposure, branches, sun and pedestrians can change slightly while the world runs, so these are diagnostics, not acceptance thresholds.

* Cloud edges in a 100 × 82 sky region starting at (695, 72) in the street view. The fraction of horizontal pixel pairs differing by over 20 luma levels went from 3.50% with full static jitter to 0.78% with distance shells and reduced jitter. The vertical fraction changed from 2.70% to 0.60%. The intermediate fixed-height version was 0.99% and 2.96%, with visible horizontal bands.
* Dappled shade in the opposite view. At the lowest soft filter setting, the median absolute difference between vertically adjacent pixels on the hood (230, 490, 215 × 34) was 6 with angular shadows and 2 with filtered depth comparisons. The road (560, 620, 250 × 40) went from 4 to 1. These are nearby-pixel differences, not overall contrast. The new method also produced sharper edges between lit and shaded areas.
* The suburb 7 curb check covered 1,272 upper quads and 183 painted strips. All faced upward. The curb surface vertices were 3.9–14.6 cm above the underlying triangles and paint vertices were 10 mm above them. The forest 7 horizon check matched 800 overlapping samples and found 175.1 m of visible relief at radii of 1–1.6 km.

## Highland Crossing on Apple M2

2026-12-13, Godot 4.5.2, Metal Forward+, High, native transport.
`ground_capture.gd` recorded all 23 views of `highland_crossing:7` in one
session before the final distant woodland and branch adjustments. In the
town, suburban gardens and city avenue the entrance mask was 409,600 bytes
each (320 × 320 RGBA8, 0.4 m per pixel). Combined shelter and garden worker
times were 95.8, 60.7 and 157.7 ms respectively. These are single samples
under heavy contention, including Jolt job warnings. They do not isolate
the garden cost or measure frame times.

After the branch adjustment, `veg_specimen.gd` with
`lodcheck,lodcheck@repeat`, summer, width 1600, passed twice. For the five
gated broadleaf species at 180 m, eye level and 35°, the distant impostor
compared with the middle-distance mesh ranged from 0.95× to 1.07× for
luminance and 0.96× to 1.07× for coverage across 20 pairs. Other species
are diagnostic only. On the repeat, dwarf willow coverage at 35° was 0.73×
and palm coverage at eye level was 1.40×. This check measures averages
and cannot exclude a visible silhouette change during travel.

2026-12-13, Go 1.26.12. From `core/` run
`GOMAXPROCS=1 GOTOOLCHAIN=go1.26.12 GOFLAGS=-p=1 go test ./settle -run '^$' -bench '^BenchmarkCrossingPaint$' -benchmem -benchtime=200ms -count=1`.
This builds all road geometry for one existing seed 42 chunk on the test
slope, including kerbs, drives and paint. The machine was under heavy
load during the sample. Use the allocation counts for comparison and
treat timings as contended. No rendering or transfer is included.

| Road chunk | Iterations | Time per chunk | Bytes per chunk | Allocations |
| --- | ---: | ---: | ---: | ---: |
| City near x = 179.5 m | 100 | 2.85 ms | 147,632 | 91 |
| Rural near x = 2300 m | 229 | 1.71 ms | 112,584 | 72 |

The first Metal launch alongside race tests missed the 180 s overview
deadline. A second launch with `GOMAXPROCS=2` captured 18 views at High,
including the seven map labels and nine eye-level views, over five origin
changes. It exposed green turf on the arid road reserve. The subsequent
verge fix has a separate regression in `TestCrossingDesertVerge`. These
camera stops do not measure sustained travel performance.

2026-12-12, Go 1.26.12, seed 7. From `core/` run
`GOTOOLCHAIN=go1.26.12 GOFLAGS=-p=3 go test ./terrain ./veg -run Crossing -count=1 -v -bench BenchmarkCrossing -benchmem -benchtime=400ms`.
Each sample covers one 64 m chunk at LOD0 with warm terrain and reused output.
Placement bypasses the placement cache. These measurements exclude cold world
creation, transfer, Godot mesh construction and rendering.

| Operation | Measured time per chunk | Allocations per operation |
| --- | ---: | ---: |
| Terrain, valley / summit / dunes | 1.78 / 1.96 / 1.61 ms | 0 |
| Plant placement, forest / valley / hills / dunes | 0.96 / 0.91 / 0.73 / 0.61 ms | 0 |

With `go test ./settle -run Crossing -bench CrossingPlan -benchtime=3x -count=1`,
the complete district plan on the test slope averaged 79.26 ms and 42.36 MB
allocated per plan. The production terrain probe took 5.85 s for the generator
and plan together before the final outcrop pass. That single observation is
not a startup benchmark.

Tree totals in 20 chunks per strip before building clearance, using chunk
columns −48, −10, 21, 29 and 55, rows −10 through 9.

| Seed | Forest | Valley | Hills | Ridge | Desert |
| --- | ---: | ---: | ---: | ---: | ---: |
| 7 | 1,879 | 713 | 119 | 21 | 0 |
| 42 | 1,810 | 351 | 170 | 20 | 0 |

## Broadleaf detail transitions on Metal (2026-12-12)

At 180 m, two comparisons of the five crown-shaded trees on the code in
`32794aa` gave impostor / LOD1 luma of 0.98–1.07 at eye level and 0.99–1.10 at 35°. Visible coverage
was 0.98–1.05 and 0.94–1.01 respectively. The 0.85 minimum coverage and
0.85–1.20 luma targets passed both times. These are rendered-image ratios
for variant 0. See [C10](docs/reports/veg-leafy.md#c10-crown-tops-and-forest-shade-2026-12-12)
for the `veg_specimen.gd` views, per-species
numbers and remaining outliers in the other trees and shrubs.

## High neighbourhood walk with crown shading (2026-12-12)

The profiler on `b908cd7` flagged contention. The one-minute
load was 5.46 at launch, 50.37 at the start of sampling and 13.50 at the end.
All 48 segments produced samples (2,553 steady frames, zero undrawn iterations).
In 7 of 12 matched pairs, the 2b85abd crown swap measured faster than hiding
vegetation altogether. These pairs cannot establish a vegetation cost ratio.

The forest on `bbca261` also exceeded the threshold of 12. Load rose from
6.97 to 21.93 during sampling. The run drew 3,187 steady frames, but three
of twelve current vegetation costs came out negative. Both runs were excluded.

On a repeat of the walk on `bbca261`, 3,453 frames were drawn and the
load fell from 8.43 to 5.55. All twelve paired costs were positive
(median 0.811× against 2b85abd). The first base segment at each viewpoint
drew more primitives than the other three. The profiler changes in
`4b0bf40` address camera and streaming differences between samples.

## High crown comparisons on Metal (2026-12-12)

The High neighbourhood walk and forest **passed** the vegetation cost
target against `2b85abd`. Both comparisons used `7bd9640`.
All 48 segments on each route returned steady frames. All twelve
paired costs per route were positive. None were dropped.

| Route | Steady frames | Load start / peak / end | Undrawn | Cost vs `2b85abd` | Cost vs `13ceae0` |
|---|---:|---|---:|---:|---:|
| Neighbourhood walk | 3,555 | 4.80 / 8.34 / 7.21 | 0 | 0.747× | 1.057× |
| Forest | 3,119 | 9.03 / 9.03 / 6.33 | 0 | 0.494× | 0.811× |

| Route | View distances (m) | Medians vs `2b85abd` | Medians vs `13ceae0` |
|---|---|---|---|
| Neighbourhood walk | 40, 140, 260 | 0.748 / 0.817 / 0.655 | 1.038 / 1.039 / 1.159 |
| Forest | 100, 500, 900 | 0.709 / 0.446 / 0.508 | 0.947 / 0.811 / 0.824 |

The walk ratios against `2b85abd` ranged from 0.522 to 1.259. Eleven of
twelve were below one. All 31 PROPS updates came at 140 m, with 8 for
base, 7 with vegetation hidden and 8 for each older generation. Within
each view the base primitive counts varied by at most 0.11%. The
`13ceae0` vegetation comparison is sensitive to small differences between
frame times. At 40 m, one pair gave 2.721× with only 2.975 ms between
`13ceae0` and the hidden scene (33.734 minus 30.759 ms). For whole
frames, the profiler reported 0.984× for `13ceae0` relative to the
current build. Its nearest-rank p50 selects the lower middle value.
The vegetation cost ratios above use the mean of the two middle values.

In the forest, all 12 pairs were cheaper than `2b85abd`. Ratios ranged
from 0.261 to 0.822. Against `13ceae0`, eight of twelve pairs were
cheaper. The forest median against that newer baseline changed direction
from 1.184× before the warm-up fix to 0.811× after it. These results
do not establish a consistent speedup over `13ceae0`.

### Measurement and excluded runs

The profiler keeps the same materials, shaders, distant trees and camera
while swapping meshes. At each view it waits at least 240 frames,
including 30 consecutive frames with terrain at the camera, no pending
terrain, building or vegetation builds and no newly applied chunks.
From `1103971` the profiler also waits for all tracked chunks to be
loaded and for the core's stream queue,
running jobs, bulk outbox and client inbox to drain. Fixed forest views
snap to 18 m above the ground. Normal flythroughs still smooth their altitude.
Sampling fails on a disconnected core, an empty mesh swap, a dropped chunk
or a late change to the scene. A segment settles for 0.6 s before
collecting 2.5 s of steady frames. The first configuration rotates
between rounds, while the JSON stays in paired order.

Two incomplete walks on `32794aa` and `1103971` stopped at 140 m.
A diagnostic run showed the core reissuing the same eight props every
two seconds as the client reported movement. From `a0c5539`, each segment
records these as `prop_updates` if PROPS is the only section and the IDs
match the chunk's existing bodies exactly. A changed list or any other
section still invalidates the comparison. The incomplete walks and the
diagnostic run are excluded.

An earlier forest measurement on `32794aa` gave 0.644× against `2b85abd`
and 1.184× against `13ceae0` with 3,291 steady frames and none undrawn.
Load went from 8.78 to 6.88. That run predates the per-round load checks
and the per-view warm-up. Its first base sample was slower than the
remaining rounds at each view.

The walk on `a0c5539` completed with 3,461 steady frames and zero
undrawn iterations. Despite a one-minute load of 6.19 at the start and
6.90 at the end, `uptime` reached 18.66 during sampling. The first base
segment also drew 2.0–2.7% more primitives than later rounds at the same
view. This run is excluded. From `7bd9640` every configuration runs
untimed for 0.6 s at each viewpoint before round zero. The profiler now
samples load before every round, records the peak including both endpoints
and counts undrawn iterations during warm-up.

The first walk with this check on `7bd9640` drew 3,453 steady frames with
no undrawn iterations. The base primitive counts at each view varied by
less than 0.1% over the four rounds. Load went from 4.54 to 5.07 but
peaked at 14.99. At 40 m in round 2 the current frame took 38.74 ms and
the frame with vegetation hidden took 39.94 ms. The profiler flagged
contention and the whole run was excluded.

The first forest run on `7bd9640` also exceeded the threshold. It drew
3,136 steady frames with no undrawn iterations. Load went from 9.90 to
13.12. The timing results are excluded.

For every view and round subtract the no-vegetation segment median from
the current frame time and from the comparison frame time. Divide the
two differences and take the median of all twelve ratios. The acceptance
baseline is `prev` (`-crowns1`, 2b85abd). The `main` comparison
(`-crowns3`, 13ceae0) shows the incremental change since Part B. The
profiler's `rel_to_base` reports whole-frame time, a different measure.
These are in-process estimates on an Apple M2. Desktop GPU cost is unverified.

Run each route separately, with `GODOT` pointing to Godot 4.5.2 and
`tools/build_core.sh` and project import complete.

```sh
scratch="$(mktemp -d)"
run_crown_comparison() {
  HOME="$scratch" ULTRAREAL_SAVE_ROOT="$scratch/saves" ULTRAREAL_UNATTENDED=1 \
    "$GODOT" --log-file "$scratch/$1.log" --path game --windowed --resolution 800x450 \
    -s res://bench/scenario_run.gd -- scenario="$1" preset=high \
    out="$scratch/$1.json" ab=noveg=-veg:1/prev=-crowns1:1/main=-crowns3:1 \
    ab_reps=4 ab_views="$2" shots="$scratch/$1-shots" --sim-transport=native </dev/null
}
run_crown_comparison neighbourhood_walk 40,140,260
run_crown_comparison forest 100,500,900
```

The timed forest retry omitted the optional `shots` argument. Captures
run after the timing JSON is written.

Print the median cost ratios against `2b85abd` and `13ceae0`, in that
order, with Python 3.

```sh
python3 - "$scratch/neighbourhood_walk.json" "$scratch/forest.json" <<'PY'
import json, statistics, sys

for path in sys.argv[1:]:
    with open(path) as stream:
        run = json.load(stream)
    assert run["ok"] and not run["contended"], path
    groups = [run["ab"][key]["segments"] for key in ("base", "noveg", "prev", "main")]
    ratios = []
    assert all(len(group) == 12 for group in groups)
    for pair in zip(*groups):
        assert len({(s["view_m"], s["rep"]) for s in pair}) == 1
        b, n, p, m = [s["median_ms"] for s in pair]
        assert min(b, p, m) > n, "nonpositive vegetation cost"
        ratios.append(((b - n) / (p - n), (b - n) / (m - n)))
    print(run["scenario"], *[round(statistics.median(col), 3) for col in zip(*ratios)])
PY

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
