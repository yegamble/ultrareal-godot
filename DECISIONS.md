# Decisions

| # | Date | Decision | Why |
|---|---|---|---|
| 1 | 2026-12-01 | Go is the simulation language; Godot only presents and runs local physics; C only as GDExtension glue | Project requirement; keeps the core testable without an engine |
| 2 | 2026-12-01 | One frame protocol shared by both transports (TCP child process, native C ABI) | Interchangeable integration, one codec to test, batched buffers instead of per-entity calls |
| 3 | 2026-12-01 | Godot 4.5.2 stable, Forward+, Jolt, GDScript on the Godot side | Installed stable release; Jolt is built in; no engine fork |
| 4 | 2026-12-01 | 64 m chunks, 1 m cells at LOD 0, float64 world / float32 chunk-local | Bounded frame sizes (~100 KB terrain), float32 never sees large magnitudes |
| 5 | 2026-12-01 | Config crosses the boundary as JSON, bulk data as binary | Config is small, rare and must stay shareable/versionable; seeds as strings because JSON cannot carry 64-bit integers |
| 6 | 2026-12-01 | Buildings are lists of box/prism components with a support graph | One representation serves rendering (instancing), collision, structural solve and persistence |
| 7 | 2026-12-01 | Binding choice, storage engine: decided by measured proofs (see docs/reports) | Requirement: prove before committing |
| 8 | 2026-12-01 | Private GitHub repo, protected `main`, squash PRs gated by `ci-ok` | Owner request: commit often, CI on every merge |
| 9 | 2026-12-01 | Terrain erosion on fixed 2048 m regions (16 m grid, padded windows) blended by a smooth partition of unity; tiles interpolate the eroded height | Height stays a pure local function of position (deterministic, parallel, unbounded) while drainage gets a 5 km context; see docs/reports/core-engine.md |
| 10 | 2026-12-01 | sim.Engine is actor-style (Handle only queues; one goroutine processes in order); two-lane outbox (control never waits behind chunk data; bounded bulk lane stalls generation) | Handle never blocks; per-chunk ordering of data and drops guaranteed; bounded memory with a slow client |
| 11 | 2026-12-01 | Integration interfaces (Store, Settlement, Vegetation, Environment) are defined by the consumer in core/sim and wired via factories | Components merge independently; absent components are explicit (bare terrain, in-memory store only for empty save_dir) |
| 12 | 2026-12-01 | Weather is a pure function of (seed, sim time); wetness/snow integrate on a fixed 60 s sim-time grid; overrides blend analytically in sim time | Reproducible weather regardless of tick sizes, time scale and reloads; see docs/reports/core-veg-env.md |
| 13 | 2026-12-01 | Vegetation: world-aligned hashed candidate grids with hash-priority (Matern-II) spacing; LOD lists are prefixes of the LOD 0 list | Order-independent, seamless across chunks, stable indices at every LOD without placeholder entries |
