# Core engine (wave 1): seed, coords, proto, terrain, stream, sim, ultrareal-sim

Branch `feat/core-engine`. Stdlib only (no new dependencies).
A client can open a world, move a viewer and receive streamed deterministic
terrain chunks over TCP from `ultrareal-sim`; this is exercised end to end by
tests (in-process TCP server and the built binary).

## What exists

| package | contents |
|---|---|
| `core/world` | `DefaultConfig(preset, seed)` for every preset (small 128 m, forest 2 km, village 800 m, town 2 km, suburb 1 km, small_city 4 km, metropolis 16 km, region 32 km, continent/planet unbounded, custom 2 km), `Config.Validate`, `Config.Normalized`, `ChunkCoord.InBounds` |
| `core/seed` | `Derive(worldSeed, domain, keys...)` (multiply-xorshift absorption + splitmix finalizer, key count mixed in), `Derive2` (no-alloc), 16 frozen `Domain`s, `ID(...)` (top bit clear, never 0), `Rand` (splitmix64 stream: Uint64/Float64/Float32/Range/IntN (Lemire, unbiased)/Bool/Norm). Golden values frozen in a test |
| `core/coords` | `Vec3`, `ChunkLocal`/`FromChunkLocal`, floating `Origin` (always on a chunk corner; `ToLocal`, `ToWorld`, `ChunkOffset`, `NeedsRebase`, `Rebase` with whole-chunk shifts). Cube-sphere is left for later (package doc says how it slots in) |
| `core/proto` | framing (`BeginFrame`/`EndFrame`/`AppendMessage`, `ParseFrame`, streaming `Reader`), all 23 message types incl. every ChunkData section (TERRAIN, MESH, BUILDINGS, VEGETATION, PROPS, POINTS) and all 8 event kinds; append-style encoders (0 allocs), bounds-checked decoders; golden vectors `core/proto/testdata/<name>.bin` + `.json` (26 vectors, every type); `FuzzDecode` |
| `core/terrain` | layered analytic base (continental swell, domain-warped ridged mountains under a mountain mask, hills), regional erosion (see below), river/stream carving, lakes, sea level from `WaterCoverage`, detail noise; tiles LOD 0-3 (65/33/17/9 samples) with heights, snorm8 normals, splat (sum exactly 255), aux (surface kind + wet bit), water level; `Modifier` hook for settlements; terrain `Edit` brushes; bounded LRU region cache with single-flight; `Spawn` search; env-gated preview renderer (`ULTRAREAL_RENDER=<dir>`) |
| `core/stream` | `Outbox` (control lane + bounded bulk lane with reservations; ChunkDrop shares the bulk FIFO so it never overtakes data), `Streamer` (nearest-first heap, re-prioritised on every SetViewer, per-job contexts cancelled when obsolete, LOD rings + detail flag with hysteresis, drop hysteresis, world bounds, failed-key memory, latency ring) |
| `core/sim` | `Engine` (below), consumer-side integration interfaces, `MemStore`, engine chunk delta format |
| `core/cmd/ultrareal-sim` | the IPC process per PROTOCOL.md; parent check with build tags (`kill(pid,0)` on unix, `OpenProcess`+`WaitForSingleObject` on windows); `--pprof`; `--workers`; `-v` |
| `tools/build.sh` | host build into `game/bin/<goos>-<goarch>/ultrareal-sim[.exe]`, `--all` for six targets (CGO_ENABLED=0, `-trimpath -s -w`, ~6.5-7 MB each) |

### Terrain pipeline

`H(x,z) = blend_r(eroded_r)(x,z) + detail(x,z) - channel(x,z)` (+ settlement
modifier + edits in tiles). Everything is a pure function of `(x, z, Config)`.

- **Erosion regions.** Region `(rx,rz)` is a blend node at `(r+0.5)*2048 m`.
  It simulates a 4096 m window (+512 m padding) on a 16 m grid (321x321):
  priority-flood depression filling with epsilon on a deterministically
  jittered routing surface, D8 receivers, multiple-flow-direction
  accumulation (slope^1.5), implicit stream-power incision (Braun-Willett,
  n=1, m=0.5), thermal talus relaxation, hillslope diffusion; finally partial
  sediment infill of depressions. Iteration count, talus angle, diffusion and
  infill follow `GeologicalAge`; rain/incision and channel threshold follow
  `Climate`; relief follows `TerrainElevation`; sea level follows
  `WaterCoverage` (quantile of the playable area).
- **Blending.** Every point lies in 2x2 regions with smoothstep weights that
  sum to 1 and vanish before a region's padding, so heights are continuous
  across region lines and independent of which chunk asked first. Regions
  store eroded height, log2 flow and remaining depression depth (float32);
  tiles interpolate them bicubically.
- **Water.** Rivers/streams are carved where blended flow exceeds the climate
  threshold (depth up to 1.5-4.5 m), marked wet and sandy. Lakes are where the
  blended depression depth exceeds 0.4 m. Chunk `water_level` is 0 if any
  sample is below sea level, else the highest lake surface below which some
  sample lies, else NaN.
- **Tiles.** Sampled on a padded grid (one extra ring) so normals and all
  per-sample data on shared edges are bit-identical between neighbours;
  sample coordinates are exact (power-of-two steps on integer chunk origins).
- **Edits.** `Edit{X,Y,Z,Radius,Delta}` with `(1-(d/r)^2)^2` falloff, stored in
  every chunk whose area grown by 8 m (`EditMargin`) the brush touches, in
  global order; contributions outside the radius are exactly 0, so per-chunk
  lists reproduce the same edge samples.

## sim.Engine public API

```go
func New(opts Options) *Engine
func (e *Engine) Handle(frame []byte)                 // queue one complete frame; copies; never blocks
func (e *Engine) Next(ctx) ([]byte, error)           // next outgoing frame (blocking)
func (e *Engine) TryNext() ([]byte, bool)            // non-blocking (C ABI ur_poll)
func (e *Engine) PendingLen() int                    // size of next frame (ur_pending)
func (e *Engine) Recycle(b []byte)                   // return a written frame buffer
func (e *Engine) Done() <-chan struct{}              // closed after Shutdown (Bye queued)
func (e *Engine) Stats() StatsReport                 // same data as GetStats
func (e *Engine) Close() error                       // stop, commit pending deltas unless persistence disabled
```

`Options`: `CoreVersion`, `Workers`, `OutboxChunks`, `RegionCache`,
`SpawnSearchM`, `StreamOverride`, `OpenStore StoreOpener`, factories
`Settlement`, `Vegetation`, `Environment`, `TerrainOptions` (tests only),
`Logger`.

Frames are processed strictly in order on one engine goroutine (Handle only
appends to an inbox), generation runs on the stream pool. Messages:
Hello (version mismatch -> HelloAck with own version, then everything is
ignored), OpenWorld (create / load / create-or-load; `save_dir ""` ->
`MemStore`; non-empty `save_dir` needs `OpenStore`, otherwise a clear error),
SetViewer, ReportEvents, Save, GetStats, EnvControl, Reset (chunks / world),
Shutdown, Tick, SnapshotOp. WorldInfo `info_json`: `sim_time_s`, `spawn`
(dry ground near the origin, y = ground height), `materials`, `prop_kinds`,
`species` (empty until components supply them), `settlement` (null),
`sea_level_m`, `has_sea`, `size_m`, `chunk_size_m`, `gen_version`,
`persistent`.

GetStats JSON: `chunks_generated`, `jobs_cancelled`, `jobs_failed`,
`chunks_dropped`, `queue_depth`, `jobs_running`, `chunks_loaded`,
`chunks_tracked`, `workers`, `gen_latency_p50_ms/p95_ms/max_ms` (last 1024
jobs), `outbox_control`, `outbox_bulk`, `frames_sent`, `bytes_sent`,
`frames_received`, `bytes_received`, `frames_invalid`, `events_applied`,
`events_unhandled`, `events_invalid`, `chunks_invalidated`,
`erosion_regions{resident,capacity,computed,hits,evicted,compute_ms_total}`,
`goroutines`, `heap_bytes`, `gc_cycles`, `gc_pauses`, `gc_pause_total_s`
(runtime/metrics; the total is estimated from the pause histogram buckets).

### Integration interfaces (consumer side, `core/sim/interfaces.go`)

```go
type Store interface {             // persistence (core/store implements)
	LoadMeta() ([]byte, bool, error); SaveMeta([]byte) error
	Get(c world.ChunkCoord, l Layer) ([]byte, bool, error)
	Put(c world.ChunkCoord, l Layer, data []byte) error   // nil = delete
	Chunks(l Layer) ([]world.ChunkCoord, error)
	Commit(kind uint8, name string) (int64, error); Close() error
}
type Snapshotter interface { Snapshot(op uint8, nameOrDir string) (string, error) } // optional
type StoreOpener func(dir string, create bool) (Store, error)
type LayerStore interface { Get(world.ChunkCoord) ([]byte, bool, error); Put(world.ChunkCoord, []byte) error }
type WorldContext struct { Config world.Config; Terrain *terrain.Generator; Store LayerStore }
type Effect struct { Chunks []world.ChunkCoord; Structural []proto.StructuralUpdate }
type ChunkFiller interface { FillChunk(ctx, stream.Key, *proto.ChunkData) error }
type Settlement interface {        // core/settle + structure
	terrain.Modifier                // ModifyTerrain(Grid, heights []float64, surface []uint8)
	ChunkFiller                     // BUILDINGS / PROPS / MESH / POINTS sections
	ApplyEvent(*proto.Event) (Effect, error)  // ObjectMoved/Spawned/Removed, Component*, DebrisSettled
	ResetChunks([]world.ChunkCoord) ([]world.ChunkCoord, error)
	Info(map[string]any)            // materials, prop_kinds, settlement summary
}
type Vegetation interface { ChunkFiller; ApplyEvent(*proto.Event) (Effect, error); ResetChunks(...); Info(map[string]any) }
type Environment interface { Control(json []byte) error; Advance(simTime, dt float64) (proto.EnvState, bool) }
type SettlementFactory  func(ctx, WorldContext) (Settlement, error)
type VegetationFactory  func(ctx, WorldContext) (Vegetation, error)
type EnvironmentFactory func(ctx, world.Config, simTime float64) (Environment, error)
```

Defaults: no settlement (bare terrain; building/object events counted as
`events_unhandled`), no vegetation, no environment (engine still owns the
clock: `time_scale`, `paused`, sim time; no EnvState pushes, since there is
no state to report), in-memory store only when `save_dir` is empty. Store
layers: 1 engine (version + edits), 2 settlement, 3 vegetation.

Wiring `core/settle` (merged in #5): its `Plan.Height(x, z, base)` and
`Plan.Surface(x, z)` are per-point pure functions, so the `terrain.Modifier`
adapter is a loop over the padded grid (`h[k] = plan.Height(x, z, h[k])`,
`surf[k] = surface kind`); the plan's `HeightFunc` is the generator's
unmodified height (`terrain.Generator.Height`); `BuildingsIn`, `PropsIn`,
`PointFeaturesIn`, `RoadMeshesIn` fill the ChunkData sections; its
`internal/detrand` stand-in should switch to `core/seed`.

Wiring `core/store` (merged in #7) as `sim.Options.OpenStore`: a thin
adapter — `Get/Put(c, Kind(layer), data)` (nil data -> `Delete`),
`LoadMeta/SaveMeta` -> `GetMeta/PutMeta("engine")`, `Chunks(l)` = `Chunks()`
filtered by `Kinds(c)`, `Commit` -> `Commit()` bytes written; its
`Snapshot/Snapshots/Restore/Clone` implement `sim.Snapshotter`.

Hooking `sim.Engine` into the native bridge (`core/cabi/transport`, merged
in #6): a `transport.NewEngineFunc` adapter that forwards `Handle` and runs
one goroutine moving `Engine.Next` frames into `transport.Outbox.Push`
(backpressure then chains through both outboxes). Not done here (outside my
directories).

## Tests (all PASS; `go test -race ./...` and plain `go test ./...`, darwin/arm64; CI linux/amd64 green)

| area | tests |
|---|---|
| world | DefaultConfigPresets, ConfigJSONSeedIsString, ValidateRejects (8 cases), Normalized, ChunkInBounds, ChunkOfOrigin |
| seed | DeriveIsPureAndOrderIndependent (goroutines, interleaved), DeriveSeparation, DeriveGolden, Avalanche (~32 bits flip), IDTopBitClearNonZero (stable ids), RandDistribution, RandReproducible |
| coords | ChunkLocalRoundTrip (incl. 10,000 km), FloatingOriginPrecisionFarAway (< 0.5 mm at 10,000 km and 1.3e11 m), NaiveFloat32IsInsufficient, Rebase, ChunkOffsetExact, VecHelpers |
| proto | Golden (26 vectors; bytes, decode, JSON round trip; every type covered), FrameHeaderLayout, ParseFrameErrors, ReaderStream, UnknownTypeAndSection, ReportEventsUnknownKindStops, ChunkDataValidate, StrTruncation, F32JSON, FuzzDecode (seed corpus in `go test`; 60 s fuzzing run: 5.3 M execs, no failure) |
| terrain | SameConfigByteIdentical, FullErosionDeterministic (full iterations; skipped under -race only), GenerationOrderIndependence (shuffled, 8 goroutines, cache size 2 forcing evict/recompute), ChunkEdgesBitExact (heights, normals, splat, aux; LOD 0-3; region lines; negative coords; with edits), NormalsContinuousAcrossEdge, LODSamplesCoincide, RegionBorderContinuity (no jump > 1 mm across blend lines; point vs tile evaluation equal), RegionOverlapAgreement, EditsAcrossChunkBorders (per-chunk lists == all edits), EditBrush, TileOutputsWellFormed, WaterLevel, ConfigInfluence (elevation, water coverage, age, climate), SpawnOnDryLand, RegionCacheSingleFlightAndBound, GenerateTileCancelled |
| stream | NearestFirstAndComplete (+ LOD rings, detail flag), ReprioritiseOnMove, CancelObsoleteAndDrop (ctx cancellation of running jobs, no stale chunks), Backpressure (bounded), HysteresisNoChurn, InvalidateRegenerates, WorldBounds, FailedGenerationNotRetriedEndlessly, NoGoroutineLeak (stdlib goroutine counting), OutboxOrderingAndClose; stable over `-race -count=30` |
| sim | HelloAndVersionMismatch, OpenWorldModes (11 cases), WorldInfoSpawn, SameSeedByteIdenticalChunks (1 vs 4 workers), UnloadReloadIdentical, TerrainEditReissueAndPersist (version bump on all 4 corner chunks, reload, Save -> new engine -> Load byte-identical), ResetRestoresGenerated, InvalidEditsRejected, ComponentRouting (modifier, sections, events, StructuralUpdate, env clock/pause/pushes, reset), EventsWithoutComponentsAreCounted, StatsJSON, ShutdownAndNoLeaks, HandleNeverBlocks, DeltaRoundTrip |
| cmd | EndToEndFlyOver (real TCP server in-process, 1 km² suburb, boustrophedon flight, all 256 chunks delivered, none outside the world, neighbour edges equal, Shutdown), DisconnectEndsServer, ShutdownWithParentWatchdog (regression), PprofFlag, ExecBinary (built binary, full terrain pipeline), ExecParentDeath |

The engine/cmd tests use `terrain.Options{ErosionIterations: 1, RegionCellM: 64}`
to keep `-race` runs short; full-resolution erosion is covered by the
terrain tests and `TestExecBinary` (built binary, production settings).
Persistence across engines is tested with a test-double store (commit
semantics), since `core/store` is not merged yet.

## Benchmarks (measured)

Apple M2 (4P+4E), 24 GB, Go 1.26.2, darwin/arm64, 2026-12-01 03:29-03:30,
1-min load average 6-7 during the run (the machine is shared with other
agents; earlier runs at load 40-120 were 2-4x slower and are not reported).
All with `-benchmem`-style alloc reporting (`b.ReportAllocs`).

```
cd core
go test ./sim     -run x -bench EngineChunks -benchtime 8x
go test ./terrain -run x -bench 'Tile|RegionErosion|RegionBase|SampleCost' -benchtime 5x
go test ./proto ./seed ./stream -run x -bench .
```

| benchmark | result | allocs |
|---|---|---|
| End-to-end engine, 1 worker (SetViewer -> tiles -> encode -> outbox -> consumer, warm regions, r = 384 m, mixed LOD 0-2) | 1465 chunks/s, 35.6 MB/s, 645 CPU-µs/chunk | ~13 allocs/chunk |
| ... 2 workers | 2514 chunks/s, 61.0 MB/s | |
| ... 4 workers | 4422 chunks/s, 107 MB/s | |
| ... 7 workers (default on 8 cores) | 7139 chunks/s, 173 MB/s, 860 CPU-µs/chunk | |
| Tile LOD 0 (65x65) | 1.24 ms | 0 |
| Tile LOD 1 (33x33) | 0.38 ms | 0 |
| Tile LOD 2 (17x17) | 0.13 ms | 0 |
| Tile LOD 3 (9x9) | 0.056 ms | 0 |
| Erosion region (321x321 nodes, full iterations, `region` preset) | 430 ms | 34 (8.5 MB) |
| ... of which analytic base sampling | 39 ms | 1 |
| Per-sample: tile path vs. the analytic base it replaced | 358 ns vs 625 ns (base alone) | 0 |
| Encode ChunkData LOD 0 (50.8 KB) into reused buffer | 10.8 µs (4.7 GB/s) | 0 |
| Decode ChunkData LOD 0 | 10.9 µs | 5 |
| Encode SetViewer frame | 7.1 ns | 0 |
| `seed.Derive` (3 keys) | 9.3 ns | 0 |
| `seed.Rand.Float64` | 0.93 ns | 0 |
| Streamer scheduling only (trivial generator) | 536,400 chunks/s | |

Cold start, measured in tests (not benchmarks): `TestEndToEndFlyOver`
(in-process TCP, test terrain settings, 4 workers, 1 km² flight with a
192 m radius) took 8.9 s for 1667 generated chunks / 84.7 MB at load ~40;
`gen_latency` p50 9.3 ms, p95 45 ms, max 161 ms in that run (latency includes
waiting for a region the first time). A new region costs ~0.43 s of one core
once; a 1-2 km load radius touches 9-16 regions, computed in parallel by the
workers that need them.

## Known limitations

- **Cross-architecture bit-exactness is not guaranteed.** Within one build the
  output is bit-exact regardless of order/goroutines; the Go compiler may fuse
  multiply-adds differently on other architectures. Saves hold deltas, so a
  save still loads elsewhere, but generated heights may differ in the last bits.
- **Sea has no connectivity check**: land below sea level anywhere is water at
  level 0 (inland basins below sea level appear as sea-level lakes).
- **Rivers have no water surface on the wire.** TERRAIN carries one water level
  per chunk; rivers are carved channels marked wet/sand. A flowing-water
  surface needs a MESH section or a protocol addition later.
- **Erosion scale.** Drainage sees at most the 5 km region window, so very
  large catchments (tens of km) are under-represented; each region costs a few
  hundred ms on first use (cached; computed once per region, shared by all
  workers). Planet scale is out of scope for this wave.
- **Lakes** come from blended depression depth; at the blend between two
  regions that disagree, a lake shrinks smoothly rather than ending at a seam,
  and a chunk containing a lake outlet shows the lake level over its lower
  downstream ground (one water level per chunk).
- **Persistence**: real disk persistence arrives with `core/store`; until then
  a non-empty `save_dir` returns an explicit error. SnapshotOp restore does not
  reload the open world (client should re-open).
- No EnvState without an environment model; `materials`/`prop_kinds`/`species`
  are empty arrays until the components are plugged in.
- Windows parent check compiles in CI but was not executed (no Windows host).
- CI note: the `native bridge` job (headless Godot proof, not touched by this
  branch) intermittently exits with rc=139 after all its checks pass; seen on
  this PR and earlier on `feat/core-settlement`, passing on rerun and on main.
  It needs a look by the bridge owner.

## Decisions

1. **Regions as a partition of unity** (2x2 smoothstep blend, padded windows)
   instead of one global erosion pass: keeps the height a pure, local function
   of position (deterministic, parallel, unbounded worlds) while giving
   drainage a 5 km context.
2. **Regions store eroded height** and tiles interpolate it: the 16 m grid
   already resolves every analytic layer above detail (>= 112 m wavelength);
   only detail noise is evaluated per sample.
3. **Routing jitter + MFD accumulation** to avoid the straight grid-aligned
   channels D8 produces on smooth slopes (verified visually with the preview
   renderer); **sediment infill** to avoid an unrealistically lake-dotted
   landscape from noise basins.
4. **Actor-style engine**: Handle only queues, one goroutine processes in
   order, so world state needs no locking except the delta map shared with
   workers; OpenWorld may take hundreds of ms (spawn needs eroded terrain)
   without ever blocking the caller.
5. **Two-lane outbox with reservations**: replies never wait behind chunk
   data; drops share the data FIFO so ordering per chunk is guaranteed;
   generation stalls (bounded memory) when the client is slow.
6. **Flat tagged-union `proto.Event`** and pointer-presence sections in
   `ChunkData`: no per-event allocation or interface dispatch; absent vs
   empty section is explicit, matching the protocol's replace semantics.
7. **Versions are engine-owned and only increase** (kept across Reset).
8. **Race-aware tests**: numeric code runs ~50x slower under `-race`; heavy
   tests shrink their workload via a `race` build-tag constant (as the stdlib
   does) instead of being skipped, and benchmarks report CPU time per op
   because the shared machine is often saturated.

## Protocol document changes (no wire change)

All in `docs/PROTOCOL.md`, commit `feat(proto)`:
1. `str` max 65535 bytes stated; golden vector file format documented.
2. Max frame: `len` <= 64 MiB.
3. Events carry no length: a receiver meeting an unknown event kind applies
   the events before it and discards the rest of the batch (previously the doc
   said kinds may be added, which a receiver could not skip).
4. Section presence semantics: zero entries clears, absent keeps, any MESH
   section replaces all meshes; unknown section tags are skipped by length.
5. TERRAIN: n per LOD (65/33/17/9), snorm8 = round(v*127), splat sums exactly 255.
6. MESH and POINTS positions are chunk-local (was unstated).
7. WorldInfo `spawn` is a world position on dry ground with y = terrain height.
