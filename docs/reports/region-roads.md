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
