# Tern Coast · R2 road trial

[Assignment](../region/astra-02.md) · [Review criteria](../region/review.md) · [PR #50](https://github.com/yegamble/ultrareal-godot/pull/50) builds on [R1](region-sites.md). The vertical slice has a single real house on each 72 m local street. Historical town layouts, workplaces, trade and public creation belong to later steps.

## Running it

From the repository root, set `GODOT` to a Godot 4.5.2 executable. The runner needs Go, a C compiler and CMake. It builds both transports under a temporary directory, runs unattended and deletes the temporary project on exit. There is no change to the installed game or any save.

```sh
tools/region_trial.sh seed=7
tools/region_trial.sh seed=42
tools/region_trial.sh --routes-only
tools/region_trial.sh seed=7 --sim-transport=native --stills capture=/tmp/tern/views
tools/region_trial.sh seed=7 --sim-transport=ipc capture=/tmp/tern/walks
```

The first two commands drive the Jolt player on both transports. The last two require a windowed Forward+ display. The capture driver uses the same anchors and route replies, with a separate camera and explicit world poses. Rendered camera motion cannot establish grounded traversal.

## Why these roads

The test world uses the [R1 survey](../region/survey.md) and production erosion. Both selected trees connect Ternwick to Merefield and Merefield to Highfold. The third link is the outside approach. Each link cost includes the slope and bank penalties. In this topology the two construction costs plus forecast travel give weights of 7 and 6 respectively. No freight is dispatched at R2.

| Quantity | Seed 7 | Holdout 42 |
|---|---:|---:|
| Accepted R1 rank / attempts | 3 / 17 | 1 / 1 |
| A* node expansions of 8 million | 2,052,267 | 621,306 |
| Portal → coast, X/Z m | (280, 2048) → (192, 1600) | (64, 2048) → (64, 1792) |
| Merefield / Highfold, X/Z m | (−448, 832) / (−576, 64) | (1216, 1344) / (1536, 448) |
| Outside / first / second collector length, m | 475.98 / 1015.56 / 802.13 | 256.00 / 3298.28 / 1020.96 |
| Weighted tree cost, mm | 12,680,868 | 31,817,624 |
| Peak collector / local design grade | 8% / 10% | 8% / 3.138% |
| Largest sampled centre cut or fill | 1.2113 m | 0.5162 m |
| Dry reserve and cap samples | 98,511 | 177,289 |

On seed 7 the first two R1 triples failed all eight entrance combinations. At (−397.92, 109.92) the first profile required a minimum elevation of 44.056 m where the 8% limit allowed 44.051 m. The planner rejected it. R1 rank 3 kept the coastal and farm sites and moved the hillside site. The [independent geometry test](../../core/settle/journey_test.go) reconstructs contacts from the final polylines, checks junction heights, centreline cut and fill, footprints and setbacks, and samples vegetation exclusion and raw and graded wetness across the reserve.

## Sidewalks and safety

| Walk in either direction | Seed 7 | Holdout 42 |
|---|---:|---:|
| Ternwick – Merefield | 1196.085 m | 3371.783 m |
| Merefield – Highfold | 829.375 m | 1091.357 m |
| Ternwick – Highfold | 1864.534 m | 4391.612 m |

Each endpoint is a real sidewalk node near the local frontage. The through walk can bypass the local detour to the intermediate house. Trial graph construction rounds X/Z to the nearest millimetre before testing walkability, which lets Godot carry the coordinates through JSON and back as doubles. [Graph checks](../../core/pop/regiontrial_test.go) test every edge, independently sum 3D distance, compare Dijkstra costs and break the sidewalk graph while retaining roads.

The [trial gate](../../core/wiring/regiontrial.go) checks the creation request before any store access. An ordinary binary lacks the required version suffix. The runner refuses that handshake before sending OpenWorld. See the [additive trial fields](../PROTOCOL.md#regional-trial-test-builds-only). Neither protocol 2 nor generation 4 changes.

## Independent reproduction in Go

```sh
cd core
ULTRAREAL_REGION_PRODUCTION=1 go test -count=1 -v -run '^TestRegionProduction$' ./settle
ULTRAREAL_REGION_REVIEW=1 ULTRAREAL_REGION_STREAM=1 go test -tags regiontrial -count=1 -p 1 -v -timeout=30m -run '^(TestRegionTrial.*|TestJourneyGeometry|TestRegionStreaming)$' ./wiring ./pop ./settle ./settlement
go test -tags regiontrial ./wiring -run '^$' -bench '^BenchmarkRegionTrial$' -benchtime=1x -count=5 -timeout=30m -v
go test ./settle -run '^$' -bench '^BenchmarkRegionPlanWarm$' -benchtime=5x -benchmem
```

## Corrections from independent review

* **Ternwick, seed 42, walk 0 → 1.** The original player stalled at X 68.6404, Z 1800 on the way to node 8. Jolt identified a streetlight centred on the crossing at X 68.25. The planner moved the lamp 3.5 m along its own verge and retained its identity. A second accelerated run left the spawn tile before the adjacent collision arrived. The harness now waits for the surrounding nine ground bodies before placing the player. After the start, missing ground fails the run.
* **Highfold, seed 42, walk 1 → 2.** Ground contact failed at node 794, X 1532.251, Z 455.976. An isolated replay of 25 nodes reproduced the failure on tick 283 at 5.5 m/s. Terrain Y was 44.7093 m and feet Y was 44.7735 m next to a raised kerb. Both kerbs now have a two-metre opening at each crosswalk. On the same tick, feet Y became 44.7107 m with contact. All 512 ticks of that replay passed. [Regression tests](../../core/settle/region_crossings_test.go) check the post and both kerb meshes.
* **Merefield, seed 7, X −448, Z 832.** Forest hid the original junction. Regional vegetation now leaves a clearing at each junction and tapers in beyond 24 m. The map uses the overview polylines and site names. A cropped RG8 texture from the same lines supplies continuous material boundaries across terrain triangles. It costs at most 33,570,818 bytes of raw pixels per texture, excluding staging and upload. The existing terrain, kerbs, driveway slabs and Jolt bodies remain the physical surfaces.
* **Ternwick, seed 7, X 192, Z 1600.** The first pavement render still lacked centre dashes and a stop bar. [Mesh tests](../../core/settle/region_faces_test.go) measured paint normals of (0, −1, 0) and inward straight kerb faces. The trial now winds these triangles outward. The legacy generator keeps its existing winding. The regional shader also limits concrete bleed beyond the driveway slab.
* **First connector, seed 7, eye (138.8278, 5.0661, 1555.172).** The first street view after the mesh fix still showed clumps of grass on the asphalt and pavement. The grass worker now samples the same distance raster and leaves room for the expanded card width. Regional jobs also keep their world tile seed through an origin shift. The same camera on `d3966b2` shows clear pavement.

## Replaying the player test

The physics run drives the normal controller with directional input and sprint. It brakes at each sample of each returned path, steps Jolt at 60 Hz, records floor state every tick and aborts on a missing floor, invalid height, swimming, nonfinite reset, excessive step or blocked waypoint. The accelerated driver requests an update on viewer movement without the usual 200 ms wall-clock throttle. Its streaming radius is 192 m and the rebase threshold is 256 m. This is a collision and continuity test. Use the separate High driver for rendering cost.

The reviewer rebuilt the trial for each seed. Both the first complete journeys (`f41bd3c` and `9abe6af`) and the audio-cleanup replay passed on both transports. Every directed path was queried once per process. The physical itinerary was Ternwick → Merefield → Highfold → Merefield → Ternwick. Distances sum the four route replies. Drop counts vary with worker scheduling.

| Seed | Round trip | Grounded ticks per transport | Rebases per transport | Max arrival error | Drops in replay, IPC / native |
|---|---:|---:|---:|---:|---:|
| 7 | 4,050.919 m | 63,918 | 12 | 0.03565 m | 423 / 426 |
| 42 | 8,926.281 m | 140,832 | 28 | 0.03553 m | 976 / 976 |

Across four replay processes the largest observed rebase drift was 0.0000000 m. A previous native exit on seed 7 left WAV playbacks at shutdown. The accelerated harness now drains wall-clock audio after freeing the world and treats a leaked ObjectDB as a failing run. All four replays exited without leaks. Under concurrent load both seed 42 runs warned that the Jolt job pool had to wait for capacity. IPC reported a clean child exit before the client read Bye. Both ordinary binaries at `667a2e2` failed the trial handshake as expected, before sending OpenWorld and without writing a save.

I reran seed 42 in isolation at `aa78566`. Both transports reproduced every leg, 140,832 grounded ticks, 28 rebases, 976 chunk drops and the same worst arrival error. IPC again reported Jolt waiting for job capacity before the first step. Native completed without a warning. The engine waits for a free job and retries. The log does not reveal the total delay or the cause. Keep the timing risk open even though the contact and displacement checks passed.

## Streaming

[Streaming tests](../../core/settlement/region_stream_test.go) passed on `22027d2` after all road changes. The test reads the production overview and tile seams, checks ownership and reloads, and compares streamed frames across worker counts. For each seed it ran forward, reverse and shuffled with one and four workers. The counts below are per worker configuration.

| Seed | Viewpoints | Distinct frames per order | Equal LOD edge samples | Mixed LOD edge samples | Homes / props |
|---|---:|---:|---:|---:|---:|
| 7 | 26 | 534 | 10,477 | 11,782 | 3 / 6 |
| 42 | 48 | 1,004 | 19,786 | 22,048 | 3 / 6 |

## Junction review

[Junction in Ternwick](../screenshots/region-roads/junction-00.jpg) · [Merefield](../screenshots/region-roads/junction-01.jpg) · [Highfold](../screenshots/region-roads/junction-02.jpg) · [Regional map](../screenshots/region-roads/map.jpg)

These are full-size JPEG copies of the seed 7 IPC captures at `d3966b2`. The camera is 9 m west, 15 m south and 54 m above each junction. At Highfold the driver shifted the origin by (+128, −64) m and repeated the same eye and view direction. The views show three legible connections and one occupied frontage per site. The common architecture, simplified verges and the forest around each clearing still read as a transport fixture. The later settlement profiles need their own review.

I repeated the three junction views and the map on native at `aa78566`, a documentation-only change. The two manifests agree on eye, view direction, origin, time, lighting settings, resolution and FOV. Both show the same road alignments, turn markings and access paths. On the map the three labelled sites lie on one continuous route to the south boundary.

I also repeated the original Merefield view from (−480, 64.48518, 880) m on native. At `2e9d062` the tree crowns hid the connection. With the same eye and direction, the bend and through road are now visible. Branches still partly obscure the side road at this low angle. The closer junction view shows the full connection.

## Seam sequences

Actual Forward+ on Godot 4.5.2, High, 1600 × 900 viewport at 0.85 internal scale, 800 × 450 unattended window, 896 m radius, clear sky, day 171 at 10:30, 70° FOV. The eye follows the sidewalk route 1.7 m above its surveyed height. Each 30 m sample contains 61 distinct PNGs, including both endpoints at 0 and 10 seconds. The 10 s H.264 review copies contain frames 000–059 at six frames per second. Original manifests contain the end frame, camera poses, transport, lighting, origin, draw count and elapsed wall time.

| IPC sequence | Consecutive draws | Chunk transitions (zero-based frame) | Observed step range | Capture wall time |
|---|---|---|---:|---:|
| [Ternwick to Merefield](../screenshots/region-roads/approach-0.jpg) | 5393–5453 | (2, 24) → (1, 24) at 31 → (1, 23) at 55 | 0.49957–0.50040 m | 505.386 s |
| [Merefield to Highfold](../screenshots/region-roads/approach-1.jpg) | 6217–6277 | (−8, 12) → (−8, 11) at 32 | 0.49985–0.50011 m | 358.324 s |

I reviewed every frame in sequence sheets and inspected enlarged views around each seam. The paved surface, kerb and road paint remain continuous with the grass clear of the walking line. There is some fine stair-stepping along the concrete edges. The trees and repeated roadside poles make the two approaches look similar. These are early sections of each link. The grounded return trips cover the full distance.

The Highfold eye stayed at (−585, 98.59714, 79) m after rebasing. The road stayed aligned. The images are not pixel-identical. RGB structural similarity measured by FFmpeg was 0.971 in the 380 × 392 junction crop at (596, 260), 0.638 in the 320 × 310 canopy crop at (0, 10) and 0.748 overall. Foliage and shadows vary between draws. The 2 cm drift test uses the actual world coordinates.

## Remaining performance gate

The earlier local game suite overlapped rendering and other tests. Its native people step peaked at 70.7 ms against a 60 ms limit (258 passed, one failed). The limit is unchanged. [CI at the final code revision](https://github.com/yegamble/ultrareal-godot/actions/runs/49191858249) passed, including both transports, the headless walk guards and the grounded seed 42 trip. The [Go engine costs](../../BENCHMARKS.md#r2-engine-trial) measure separate work.

This Linux host has no hardware graphics device. Vulkan reported llvmpipe (LLVM 19.1.7). Captures used fixed simulation time and some overlapped tests on the same four CPUs. The frame durations in the manifests include readback and PNG encoding. **Matched High performance remains UNVERIFIED.** The existing [60 FPS target](../../BENCHMARKS.md) remains unmet.

The [comparison runner](../../tools/region_perf.sh) builds the archived R1 control at `dba41b5`, the candidate suburb and the tagged candidate region. Run this on an idle GPU host with both revisions available, Godot 4.5.2, Go, native build tools and Python 3. Supply `ULTRAREAL_GPU_DRIVER` with the measured driver version if the engine cannot obtain it.

```sh
GODOT=/absolute/path/to/godot tools/region_perf.sh out=/absolute/new/directory
```

For each transport it interleaves three rounds of control, unchanged suburb and both regional walks, with 10 seconds warm-up and 35 seconds measured per walk. It checks raw CSV percentiles against JSON, transport, hardware, route identity, missing ground, draws and contention. Compare median p95 against the same-transport control with caps of 1.10× for the suburb and 1.25× for each regional walk. Save the machine details, raw series and summary. Headless setup checks on the R1 suburb, R2 suburb and second regional link verified configuration, route length and telemetry only.
