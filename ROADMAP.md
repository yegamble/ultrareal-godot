# Roadmap

Each phase ends with working, tested, runnable functionality. A phase is only
"done" when its rows in `ACCEPTANCE.md` are PASS.

| # | Phase | Exit criteria |
|---|---|---|
| 1 | Engine foundation + playable vertical slice | Godot scene streams terrain and buildings from the Go core over both transports; physics; save/reload of displacement and damage; Go unit tests and Godot end-to-end tests in CI |
| 2 | Deterministic terrain + chunk streaming | Erosion/drainage terrain, LODs, edits, biomes; seamless streaming with stable frame times (measured) |
| 3 | Settlements, buildings, interiors | 1 km² neighbourhood + forest: roads, lots, houses with interiors, props, point features |
| 4 | Physics interaction + destruction | Structural graph collapse, debris lifecycle, material-dependent behaviour, buoyancy/drag/wind |
| 5 | Persistence + recovery | Four persistence modes, incremental/atomic saves, crash recovery, snapshots, migration |
| 6 | Characters + population | Skeletal humans with variation, IK foot placement, routines; near individual / far statistical |
| 7 | Rendering + environment | Weather, seasons, wetness/snow, water, vegetation, GI; benchmarked presets |
| 8 | Metropolitan + regional scaling | Zoning, road hierarchy, apartments/commercial/industrial, aggregate traffic and population |
| 9 | Planetary | Cube-sphere terrain, climate, origin rebasing across reference frames (only after the integration architecture is proven by benchmarks) |
| 10 | Optimisation, testing, packaging | Exports for Windows/Linux/macOS × amd64/arm64 with the core bundled; full benchmark report |

The first deliverable is the 1 km² vertical slice (phases 1–5 in thin form,
plus first versions of 6 and 7).
