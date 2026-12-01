# Tasks

Ordered by priority. Status: TODO / WIP / DONE (DONE requires merged PR with green CI).

## Wave 1 (parallel, in progress)
- DONE core engine: seed, coords, proto, terrain, stream, sim.Engine, ultrareal-sim (`feat/core-engine`)
- WIP settlement, materials, structural graph (`feat/core-settlement`)
- WIP persistence store + engine evaluation benchmarks (`feat/core-store`)
- WIP binding evaluation + native bridge and IPC proofs with measurements (`feat/native-bridge`)
- WIP Godot presentation: project, environment, materials, vegetation, player, UI, diagnostics (`feat/game-presentation`)

## Wave 2 (integration)
- TODO plug settle/structure/material/store into sim.Engine; BUILDINGS/PROPS/point-feature sections; event handling for damage, displacement, debris; autosave
- DONE core/veg (forest + yard vegetation), core/env (time, seasons, weather), wired to VEGETATION / EnvState (`feat/core-veg-env`); follow-ups: settlement adapter must implement `VegetationFactor`, spatial weather, per-chunk wetness/snow maps
- TODO Godot sim client: transports (IPC + native), codec tested against golden vectors, chunk renderer, building renderer + collision, destruction → rigid bodies → DebrisSettled, props sync
- TODO real game scene + world creation → OpenWorld; save / quit / reload round trip
- TODO end-to-end Godot tests against the real core in CI

## Wave 3
- TODO core/pop + NPC rendering/animation (first version), navigation
- TODO benchmark scenes + BENCHMARKS.md report
- TODO export packaging with bundled core; release workflow
- TODO fresh-eyes verification of the slice against the specification
