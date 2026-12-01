# Tasks

Ordered by priority. Status: TODO / WIP / DONE (DONE requires merged PR with green CI).

## Wave 1 (parallel, in progress)
- DONE core engine: seed, coords, proto, terrain, stream, sim.Engine, ultrareal-sim (`feat/core-engine`)
- DONE settlement, materials, structural graph (`feat/core-settlement`)
- DONE persistence store + engine evaluation benchmarks (`feat/core-store`)
- DONE binding evaluation + native bridge and IPC proofs with measurements (`feat/native-bridge`)
- DONE Godot presentation: project, environment, materials, vegetation, player, UI, diagnostics (`feat/game-presentation`)

## Wave 2 (integration)
- DONE plug settle/structure/material/store into sim.Engine; BUILDINGS/PROPS/MESH/POINTS/DEBRIS sections; damage, displacement, debris, vegetation, terrain events persisted; persistence modes, autosave, snapshots; native host serves the real engine (`feat/core-integration`)
- TODO follow-ups from core-integration: batched per-chunk terrain sampling shared by vegetation and settlement planning; generation-version migration of saves; Windows runtime verification of the pinned library and SIGPIPE handling; multi-neighbourhood towns
- DONE core/veg (forest + yard vegetation), core/env (time, seasons, weather), wired to VEGETATION / EnvState (`feat/core-veg-env`); follow-ups: settlement adapter must implement `VegetationFactor`, spatial weather, per-chunk wetness/snow maps
- DONE Godot sim client: transports (IPC + native), codec tested against golden vectors, chunk renderer, building renderer + collision, destruction → rigid bodies → DebrisSettled, props sync (`feat/game-sim-client`)
- DONE real game scene + world creation → OpenWorld; save / quit / reload round trip (`feat/game-sim-client`)
- DONE end-to-end Godot tests against the real core in CI, both transports (`feat/game-sim-client`)
- TODO game follow-ups: map view from core data, damaged-state visuals, proper meshes for doors/furniture/props, persisted door state (protocol), frame-time runs at Medium+ with streaming, long-session memory on the Godot side

## Wave 3
- DONE core/pop: residents, routines, pedestrian graph, near/far tiers, NpcIdentity/NpcPlace/NpcBatch, displacement persistence (`feat/core-pop`)
- TODO NPC rendering/animation in Godot from NpcIdentity/NpcPlace/NpcBatch (`docs/reports/core-pop.md` section 3)
- TODO follow-ups from core-pop: vehicles/buses instead of walking to the portal; avoidance of the player and props; statistical aggregate tier for city scale; walkways after terrain edits
- TODO benchmark scenes + BENCHMARKS.md report
- TODO export packaging with bundled core; release workflow
- TODO fresh-eyes verification of the slice against the specification
