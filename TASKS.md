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
- TODO follow-ups from core-followups: partial re-plan after displacement changes, sea connectivity for enclosed basins wider than 512 m, overview of terrain edits; Windows runtime verification of the pinned library and SIGPIPE handling; multi-neighbourhood towns
- DONE core/veg (forest + yard vegetation), core/env (time, seasons, weather), wired to VEGETATION / EnvState (`feat/core-veg-env`); follow-ups: settlement adapter must implement `VegetationFactor`, spatial weather, per-chunk wetness/snow maps
- DONE Godot sim client: transports (IPC + native), codec tested against golden vectors, chunk renderer, building renderer + collision, destruction → rigid bodies → DebrisSettled, props sync (`feat/game-sim-client`)
- DONE real game scene + world creation → OpenWorld; save / quit / reload round trip (`feat/game-sim-client`)
- DONE end-to-end Godot tests against the real core in CI, both transports (`feat/game-sim-client`)
- DONE game follow-ups: map from Overview + streamed tiles, damage visuals, door/furniture/prop meshes, persisted door state, WATER rendering + swimming, partial chunk updates, EnvControl sliders/Auto/cloudy, WorldInfo fidelity budgets (PRs #16, #22)
- TODO game follow-ups: frame-time runs at Medium+ on a quiet machine, long-session memory on the Godot side, reflection probe for glass, bevelled furniture, lightning flash synced to strikes, audio listening pass, load-aware stall limit in test_sim_frametime, wall-clock debris freeze

## Wave 3
- DONE core wave 3 (`feat/core-wave3`, docs/reports/core-wave3.md): idle worker pool, vegetation placement cache, client obstacles for the near tier, route query, tech_era unsupported reporting, progressive ceiling/roof failure (gen_version 4 + migration), StructuralUpdate ordering fix, kill/reload persistence soak
- TODO wave 3 follow-ups: client adoption (Obstacles, GetRoute in the bench walker, load-screen text for migratable gen 3 saves, tech_era marks), hip roofs in sections, cold vegetation placement (cross-chunk lattice cache, lazy margin candidates), era-specific content for postwar / industrial / near_future (needs a GenVersion step), test restoring a gen 3 named snapshot, first nightly persist-soak run
- DONE core/pop: residents, routines, pedestrian graph, near/far tiers, NpcIdentity/NpcPlace/NpcBatch, displacement persistence (`feat/core-pop`)
- DONE NPC rendering/animation in Godot: procedural rigged humans from NpcIdentity, procedural animation per activity with world-planted feet, 5 Hz snapshot interpolation, near rigs + crowd MultiMesh, collision capsules with reactions, occupancy, player body on the same system (`feat/game-people-visuals`, `docs/reports/game-people-visuals.md`)
- TODO people follow-ups: real scanned/authored character assets (photoreal faces, cloth, hair cards, mocap) — needs an asset pipeline (Blender/MakeHuman-class tools, mocap data) this machine does not have; crowd gait in the shader to cut CPU further; send Obstacles (player body, large props) so the core's residents step around / wait (core side done in wave 3); conversations/props in hands
- TODO follow-ups from core-pop: vehicles/buses instead of walking to the portal; standing/sitting people and post-jump transitions ignore obstacles; statistical aggregate tier for city scale (selection now scales with the neighbourhood; walkways follow terrain edits)
- DONE benchmark scenes on the real core (`tools/bench.sh`, 6 scenarios x 4 presets x 2 transports) + BENCHMARKS.md (`build/bench-scenarios`)
- TODO bench follow-ups: reproducible neighbourhood walk (use GetRoute, available since wave 3), NPC rendering in the walk scenario, idle-machine reruns with --repeat=5; native forest crash (worker-thread decode touching the scene tree, then SIGSEGV) for game/sim_client
- DONE export packaging with bundled core (5 platforms, native where buildable on the runner); release workflow with archive-only smoke tests on every platform; CI hygiene; nightly long tests (`build/packaging-release-bench`)
- TODO real distribution: Developer ID signing + notarization (macOS), Authenticode (Windows), AppImage/Flatpak (Linux)
- TODO fresh-eyes verification of the slice against the specification
