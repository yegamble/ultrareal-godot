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

