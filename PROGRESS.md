# Progress

Only verified facts go here, newest first.

## 2026-12-01
- Core engine (`feat/core-engine`): seed, coords, proto (all messages, golden vectors in `core/proto/testdata`, fuzzed), deterministic eroded terrain with LOD 0-3 tiles and edits, prioritized streaming with backpressure, `sim.Engine`, `ultrareal-sim` IPC process, `tools/build.sh`. A client opens a world, moves a viewer and receives terrain chunks over TCP (end-to-end tests: in-process server and built binary). Report: `docs/reports/core-engine.md`.
- Environment inspected: Apple M2 (8 cores, 24 GB, Metal), macOS, Godot 4.5.2 stable, Go 1.26.2 (cgo), clang 21, cmake 4.3; no scons, ninja or Blender; ~5 GB free disk (constraint on assets and benchmarks).
- Repository created with architecture contract, wire protocol v1, agent rules, CI (go vet/test -race, six-target cross-build), protected `main`. First CI run green.
- Wave 1 started on five feature branches (see `TASKS.md`). Nothing playable yet.
