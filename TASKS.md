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
- DONE core follow-ups (`feat/core-followups`, `feat/core-followups-2`): partial chunk updates and no-op events, component lifecycle + door state, graceful IPC shutdown, batched terrain sampling, overview message, population spatial index + walk-over transitions, water surfaces (GenVersion 3), generation-version migration, verification-1 core findings (docs/reports/core-followups.md)
- TODO follow-ups from core-followups: vegetation placement cache (sampling is no longer the cost), partial re-plan after displacement changes, sea connectivity for enclosed basins wider than 512 m, partial (not all-or-nothing) ceiling/roof failure, overview of terrain edits; Windows runtime verification of the pinned library and SIGPIPE handling; multi-neighbourhood towns
- DONE core/veg (forest + yard vegetation), core/env (time, seasons, weather), wired to VEGETATION / EnvState (`feat/core-veg-env`); follow-ups: settlement adapter must implement `VegetationFactor`, spatial weather, per-chunk wetness/snow maps
- DONE Godot sim client: transports (IPC + native), codec tested against golden vectors, chunk renderer, building renderer + collision, destruction → rigid bodies → DebrisSettled, props sync (`feat/game-sim-client`)
- DONE real game scene + world creation → OpenWorld; save / quit / reload round trip (`feat/game-sim-client`)
- DONE end-to-end Godot tests against the real core in CI, both transports (`feat/game-sim-client`)
- TODO game follow-ups: map view from core data, damaged-state visuals, proper meshes for doors/furniture/props, persisted door state (core done: event 9 + component flag 8; client must send/apply it), map view from Overview 0x8B, WATER rendering and swimming, partial chunk updates (`FlagPartial`), EnvControl sliders and `cloudy`, WorldInfo `fidelity` budgets, frame-time runs at Medium+ with streaming, long-session memory on the Godot side

## Wave 3
- DONE core/pop: residents, routines, pedestrian graph, near/far tiers, NpcIdentity/NpcPlace/NpcBatch, displacement persistence (`feat/core-pop`)
- DONE NPC rendering/animation in Godot: procedural rigged humans from NpcIdentity, procedural animation per activity with world-planted feet, 5 Hz snapshot interpolation, near rigs + crowd MultiMesh, collision capsules with reactions, occupancy, player body on the same system (`feat/game-people-visuals`, `docs/reports/game-people-visuals.md`)
- TODO people follow-ups: real scanned/authored character assets (photoreal faces, cloth, hair cards, mocap) — needs an asset pipeline (Blender/MakeHuman-class tools, mocap data) this machine does not have; crowd gait in the shader to cut CPU further; people avoid the player/props in the core (protocol has no input for it); conversations/props in hands
- TODO follow-ups from core-pop: vehicles/buses instead of walking to the portal; avoidance of the player and props; statistical aggregate tier for city scale (selection now scales with the neighbourhood; walkways follow terrain edits)
- TODO benchmark scenes + BENCHMARKS.md report
- DONE export packaging with bundled core (5 platforms, native where buildable on the runner); release workflow with archive-only smoke tests on every platform; CI hygiene; nightly long tests (`build/packaging-release-bench`)
- TODO real distribution: Developer ID signing + notarization (macOS), Authenticode (Windows), AppImage/Flatpak (Linux)
- TODO fresh-eyes verification of the slice against the specification
