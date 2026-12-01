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
