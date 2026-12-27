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

## Phase 8 · first regional milestone

[The Tern Coast](docs/region/README.md) proposes a 4,096 m square with a
coastal market, an agricultural village and a hillside workshop town.
Keep the current game playable at each step.

1. **R1** Select three viable sites on connected land. Start with the
   [bounded Astra brief](docs/region/astra-01.md) and [survey](docs/region/survey.md).
2. **R2** Connect them with graded roads and prove six directed walks in the
   [memory-only trial](docs/region/astra-02.md).
3. **R3** Grow distinct historical streets, plots, homes and workplaces.
4. **R4** Move goods over the final roads and expose deliveries on the map.
5. **R5** Release opt-in creation after migration, restart, visual and
   performance checks pass on both transports.

The [review criteria](docs/region/review.md) define the evidence for each
step. Later work on district expansion, national networks and planetary
terrain depends on the measured cost and correctness of this region.
