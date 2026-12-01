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
