# The Tern Coast · terrain survey

**Design evidence · 13 December 2026 · base `13ceae0b62823d7a8c47bef109842effa9db7cae`**

I sampled unmodified terrain to check whether a coastal landing, a farming village and a hillside workshop town can fit within a single 4,096 m square. On seed 7, the three example centres belong to one connected patch of dry land. A stream approaches the direct line from the fields to the coast. The road planner still has to find a safe alignment.

![Seed 7 height and water survey, with the coastal site southeast of the agricultural site and the hillside site to its northwest](terrain-survey.png)

## What the samples show

The circles are **hand-picked survey windows**. Their names identify the proposed roles. Coordinates are useful as independent probes only. Never use them as placement inputs, required winners or fallback sites. The plot is a data visualisation. No streets, buildings, collision or travel have been verified here.

| Window | World X, Z (m) | Radius (m) | Centre height (m) | Closest sampled wet point (m) | Dry samples / total | Mean dry slope | Mean dry moisture |
|---|---|---:|---:|---:|---:|---:|---:|
| Ternwick | 832, 896 | 192 | 3.81 | 128 | 395 / 441 | 4.17% | 0.543 |
| Merefield | −640, 832 | 144 | 12.88 | 400 | 253 / 253 | 2.86% | 0.497 |
| Highfold | −1024, 0 | 176 | 40.93 | 482 | 377 / 377 | 6.93% | 0.447 |

Mean slope is the average magnitude of the horizontal height gradient from centred differences over 32 m. Moisture is the generator's 0–1 proxy. It cannot establish soil fertility or timber yield. Sample counts include points on the circle. Distance is Euclidean. For the map only, heights are shaded and contours smoothed. No smoothing enters the measurements.

## Reproduce the survey

From the base checkout, run the following as a temporary Go program with `go run /path/to/survey.go` from `core/`. Use the repository Go toolchain. The first and last samples are boundary probes. No player save or test erosion settings are involved.

```go
package main

import (
	"context"
	"fmt"
	"math"

	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

func main() {
	const n = 257
	cfg := world.DefaultConfig("region", 7)
	cfg.SizeM, cfg.TerrainElevation, cfg.WaterCoverage = 4096, 0.25, 0.12
	g, err := terrain.New(cfg, terrain.Options{})
	if err != nil {
		panic(err)
	}
	rect := terrain.Rect{X0: -2048, Z0: -2048, Step: 16, NX: n, NZ: n}
	a, err := g.SampleRect(context.Background(), rect, make([]terrain.Sample, n*n))
	if err != nil {
		panic(err)
	}
	for _, p := range [][3]int{{832, 896, 192}, {-640, 832, 144}, {-1024, 0, 176}} {
		total, dry, near, slope, moisture := 0, 0, math.Inf(1), 0.0, 0.0
		for i, s := range a {
			d := math.Hypot(float64(i%n*16-2048-p[0]), float64(i/n*16-2048-p[1]))
			if g.Wet(s) {
				near = math.Min(near, d)
			}
			if d > float64(p[2]) {
				continue
			}
			total++
			if g.Wet(s) {
				continue
			}
			dry++
			slope += math.Hypot(a[i+1].Height-a[i-1].Height, a[i+n].Height-a[i-n].Height) / 32
			moisture += s.Moisture
		}
		h := a[(p[1]+2048)/16*n+(p[0]+2048)/16].Height
		fmt.Printf("%v %.2f %.0f %d/%d %.2f%% %.3f\n", p, h, near, dry, total,
			100*slope/float64(dry), moisture/float64(dry))
	}
}
```

For the land check, remove wet points, their eight neighbours and the outermost sample ring. Flood-fill with four neighbours. All three centres belong to the largest component (49,654 samples). This checks connectivity at 16 m spacing only. The closest wet sample to Ternwick has sea water above ground. `WaterKind` alone includes bands under dry banks, so require `Water > Height` as well.

## Independent check of the site filters

I applied the [proposed R1 eligibility rules](astra-01.md#site-selection) to the exported raw samples with a separate array calculation. These are counts **before** spatial thinning, scoring or pairing. The road search still needs to establish whether selected centres can be linked.

| Seed | Eligible coast centres | Eligible field centres | Eligible hill centres |
|---|---:|---:|---:|
| 7 | 55 | 244 | 499 |
| 42 | 89 | 190 | 559 |
| 73 | 91 | 127 | 135 |
| 2026 | 152 | 97 | 27 |

For each seed use the same grid as above. Measure Euclidean distance to wet and submerged sea samples separately. Intersect the connected land mask with the centre lattice and 96 m clearance test. Sum dry count, shallow-slope count, rounded slopes and rounded moisture through each circular mask. Apply the per-role thresholds to these counts and means. The first table uses unquantised inputs for the three examples. This check uses the rounded integer units in the brief. A discrepancy should prompt inspection of the raw samples and build architecture before a golden value changes.

## Baseline checks

Linux amd64, Intel Xeon Platinum 8573C, four-vCPU quota, Go 1.26.10. These observations describe the base checkout. Performance gates for future work are separate.

- One sequential cold pass per seed from before `terrain.New` through the first `SampleRect`, including allocation, excluding text output. Seeds 7, 42, 73 and 2026 took 12.13, 11.97, 13.46 and 13.98 seconds respectively. Each computed 16 erosion regions with zero evictions. Counts of wet samples were 12,399, 10,648, 22,770 and 15,300 of 66,049. The last two passes overlapped other checks. These are sizing observations, insufficient for a percentile claim.
- The existing uncached `pop.BenchmarkRoute` on **synthetic suburban hills** returned 387 points for endpoints 263.1 m apart. The five runs measured 406026, 217957, 187178, 207088 and 169519 ns/op, median 207088 ns/op, 12 allocations/op. This exercises neither the new region nor a rendered walk.
- **PASS** for the 14 existing top-level tests below, including overview consistency, routing, chunk reload and the generation 3 migration. The full suite, CI, both live transports and visual milestone remain unverified by this survey.

```sh
cd core
go test -count=1 -v ./terrain ./settle ./pop ./sim ./wiring \
  -run '^Test(SampleRectMatchesSample|SamplePointsMatchesSample|RoadAccessAndConnectivity|RoadGradesWithinLimit|DeterminismAcrossGoroutines|RoutesFollowWalkways|RouteErrors|GetRouteOnSuburb|PlanMigration|DefaultGenStepsCoverHistory|GenVersion3SaveMigrates|OverviewMatchesChunks|SaveReloadIdenticalChunks|ChunkUnloadReloadIdentical)$'
GOMAXPROCS=4 go test ./pop -run '^$' -bench '^BenchmarkRoute$' -benchmem -count=5 -benchtime=100x
```
