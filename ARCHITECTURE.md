# Architecture

Ultrareal is a procedural world simulation with a strict two-part split:

- **Go simulation core** (`core/`): authoritative for the generated world,
  stable entity ids, global float64 coordinates, persistent world state,
  structural connectivity, environment, population and all regional/planetary
  simulation. It has **no dependency on Godot** and is testable with `go test`.
- **Godot 4.5 presentation** (`game/`): rendering (Forward+), local Jolt
  physics, animation, audio, input, UI. GDScript only. Godot/Jolt are
  authoritative for *active local physics*; resulting states (moved objects,
  detached components, settled debris) are reported back and stored by the core.

They talk only through batched binary frames (`docs/PROTOCOL.md`) over one of
two interchangeable transports:

```
 Godot (GDScript)                               Go core
 ┌───────────────────────────┐   frames   ┌──────────────────────────────┐
 │ SimClient                 │◄──────────►│ sim.Engine                   │
 │  ├ IpcTransport  (TCP)    │  loopback  │  cmd/ultrareal-sim  (process)│
 │  └ NativeTransport (GDExt)│  C ABI     │  cabi (c-archive in bridge)  │
 │ ChunkRenderer / Physics   │            │  stream → terrain, settle,   │
 │ Env / Player / UI         │            │  veg, structure, env, pop    │
 └───────────────────────────┘            │  store (deltas, zstd)        │
                                          └──────────────────────────────┘
```

## Repository layout and ownership

| path | contents |
|---|---|
| `core/world` | shared vocabulary: Config, ChunkCoord, EntityID |
| `core/seed` | order-independent sub-seed derivation, local PRNG, id derivation |
| `core/coords` | float64 world / chunk / local frames, origin rebasing, (later) cube-sphere |
| `core/proto` | frame codec, message types, golden vectors |
| `core/terrain` | deterministic terrain: pure `height(x,z)` + regional erosion, splat, tiles, edits |
| `core/material` | physical material table (SI units) |
| `core/settle` | settlement planning: roads, lots, buildings as component assemblies, interiors, props |
| `core/structure` | structural support graph, stress and failure propagation |
| `core/veg` | vegetation placement |
| `core/env` | time, seasons, weather state machine |
| `core/pop` | population: identities, routines, near individual / far statistical |
| `core/store` | persistence: sparse chunk-indexed deltas, compression, integrity, snapshots |
| `core/stream` | prioritized bounded worker pool, cancellation, backpressure |
| `core/sim` | `Engine`: owns a world, consumes request frames, produces response/push frames |
| `core/cmd/ultrareal-sim` | IPC process (TCP loopback) |
| `core/cabi` | C ABI exports for the native transport |
| `bridge/` | minimal C GDExtension that links the Go c-archive (only native glue, no simulation logic) |
| `game/` | Godot project |
| `tools/` | build, test and packaging scripts |
| `docs/` | protocol, reports, benchmark data |

## Invariants

1. **Determinism**: original content is a pure function of `(Config, GenVersion)`.
   All randomness comes from `seed.Derive(worldSeed, domain, keys...)`; there is
   no shared RNG and no dependence on generation order, goroutine scheduling or
   map iteration order. Anything non-local (erosion, settlement plan) is computed
   per deterministic region with padding, never per request order.
2. **Original vs. delta**: the store only ever holds differences from the
   generated world (plus config/meta). Loading = regenerate, then apply deltas.
3. **Threading**: Go workers never touch Godot. Godot's main thread never
   blocks on generation: it sends `SetViewer`, drains pushed frames with a
   per-frame time budget, and builds meshes/collision incrementally.
4. **Boundary**: no per-entity calls across the boundary; only frames. Memory
   never changes owner across the C ABI (copies both ways).
5. **Coordinates**: float64 world space in Go; float32 chunk-local /
   building-local in bulk data; Godot applies a floating origin and rebases it.
6. **SI units** everywhere: meters, kilograms, seconds, newtons, pascals.
7. **Fidelity tiers** are a core concept (`SetViewer` radii → detail flag, LOD),
   not a rendering afterthought: near = individual entities, far = aggregates.

## Engine flow

`SetViewer` → `stream` computes wanted chunk set (LOD by distance, nearest
first), cancels obsolete jobs, generates in a bounded worker pool → `ChunkData`
frames are queued in a bounded outbox (backpressure: generation pauses when the
client is behind). `ReportEvents` → applied to in-memory chunk deltas (dirty
set) → structural solve when components change → `StructuralUpdate` /
re-issued `ChunkData`. `Save` / autosave → dirty deltas written atomically.

Active local physics lives only in Godot, so before every commit the client
reports what only it knows: debris still in flight (`DebrisMoving`: pose and
velocity), in the same frame stream right before `Save` / `Shutdown`; the
core's own autosave asks for it first (`SaveRequest`) when debris may be
moving. The core handles frames in order and delivers `SaveResult` / `Bye`
after everything it queued before them, so a save contains everything the
client sent before it and the client holds the saved component states when
the result arrives (`docs/PROTOCOL.md`, Delivery order). A reload continues
the motion from the stored pose and velocity; it is not frame-identical
(Jolt is not deterministic across runs), but no piece restarts from where it
was built.

## Decisions

See `DECISIONS.md`. Status per requirement lives in `ACCEPTANCE.md`; measured
numbers in `BENCHMARKS.md`.
