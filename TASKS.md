# Tasks

Ordered by priority. Status: TODO / WIP / DONE (DONE requires merged PR with green CI).

## Highland Crossing
- WIP [#48](https://github.com/yegamble/ultrareal-godot/pull/48) connects forest, town, suburb, mid-rise city, foothills, pass and desert in one world. The review route covers 23 stops. Check canopy silhouettes and repeated façades in motion and measure continuous travel on an idle machine. See [acceptance checks](ACCEPTANCE.md#highland-crossing).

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
- DONE game stability pass (`fix/game-stability`, docs/reports/game-stability.md): worker-thread safety (ThreadGuard, snapshots, stress test), debris timers on physics time/state, budgeted destruction (StructuralUpdate 112 -> 12 ms at Ultra), robust frame-time test, wire order of StructuralUpdate vs queued chunks (destruction-reload flake), save isolation for tests/tools, runtime-loaded native library with IPC fallback, lightning flash + thunder from one strike, vegetation/water chunk meshes on workers, night ambient floor + room-light shadows, Obstacles from the client
- TODO game follow-ups: frame-time runs at Medium+ on a quiet machine, long-session memory on the Godot side, reflection probe for glass, bevelled furniture, audio listening pass; native forest crash not reproduced (49 runs) - keep `tools/stress.sh` in the nightly; windowed Ultra destruction rerun

## Wave 3
- DONE core wave 3 (`feat/core-wave3`, docs/reports/core-wave3.md): idle worker pool, vegetation placement cache, client obstacles for the near tier, route query, tech_era unsupported reporting, progressive ceiling/roof failure (gen_version 4 + migration), StructuralUpdate ordering fix, kill/reload persistence soak
- DONE wave 3 client adoption (`fix/game-stability`): Obstacles (player + large props), load-screen text for migratable saves, tech_era marks
- DONE destruction-reload flake (`fix/reload-flake`, docs/reports/reload-flake.md): the test saved mid-collapse (it waited only for pieces from the first StructuralUpdates; 7-31 more detach later), pieces still moving had no rest pose, fell again after the reload and damaged the house in the second session. The test now waits for the whole collapse, and asserts nothing moves between save and Bye and nothing falls again after the reload. Core: a foundation wrecked by impacts stays in place (state 1) instead of detaching (which brought down the whole house and left a 50 t body that kept a debris pile awake)
- DONE in-flight debris (`fix/inflight-debris`, docs/reports/inflight-debris.md): a save or quit during a collapse stores every moving piece's pose and velocity (DebrisMoving, MOVING section, protocol 2, delta format 3) and the reload continues from there; the core's autosave asks the client first (SaveRequest); SaveResult and Bye are delivered after everything queued before them; older saves drop their unposed pieces in place without damage
- TODO [low] reload-flake follow-ups: residents' capsules push debris (in the debris collision mask, no Obstacles for piles); saves that already hold a detached foundation keep it; in-flight debris: SaveResult latency behind queued chunk frames and the re-issues caused by wake reports not measured, no end-to-end test loading a real pre-protocol-2 save in the game
- TODO wave 3 follow-ups: GetRoute in the bench walker, Obstacles for debris piles, hip roofs in sections, cold vegetation placement (cross-chunk lattice cache, lazy margin candidates), era-specific content for postwar / industrial / near_future (needs a GenVersion step), test restoring a gen 3 named snapshot, first nightly persist-soak run
- DONE core/pop: residents, routines, pedestrian graph, near/far tiers, NpcIdentity/NpcPlace/NpcBatch, displacement persistence (`feat/core-pop`)
- DONE NPC rendering/animation in Godot: procedural rigged humans from NpcIdentity, procedural animation per activity with world-planted feet, 5 Hz snapshot interpolation, near rigs + crowd MultiMesh, collision capsules with reactions, occupancy, player body on the same system (`feat/game-people-visuals`, `docs/reports/game-people-visuals.md`)
- TODO people follow-ups: real scanned/authored character assets (photoreal faces, cloth, hair cards, mocap) — needs an asset pipeline (Blender/MakeHuman-class tools, mocap data) this machine does not have; crowd gait in the shader to cut CPU further; conversations/props in hands
- TODO follow-ups from core-pop: vehicles/buses instead of walking to the portal; standing/sitting people and post-jump transitions ignore obstacles; statistical aggregate tier for city scale (selection now scales with the neighbourhood; walkways follow terrain edits)
- DONE benchmark scenes on the real core (`tools/bench.sh`, 6 scenarios x 4 presets x 2 transports) + BENCHMARKS.md (`build/bench-scenarios`)
- DONE bench: reproducible neighbourhood walk on GetRoute with rendered residents, drawn-frame accounting (occluded windows), main-loop phase timing, FrameProbe per-system timers, in-process A/B GPU profiler (`perf/high-preset`, docs/reports/perf-high-preset.md)
- TODO bench follow-ups: idle-machine (idle GPU) reruns with --repeat=5, all scenarios with drawn-frame accounting (earlier numbers may include undrawn iterations: not verified); native forest crash: the "Caller thread" line is Godot's crash handler on the faulting worker, not the cause; races fixed and guarded, crash not reproduced (docs/reports/game-stability.md §1)
- DONE export packaging with bundled core (5 platforms, native where buildable on the runner); release workflow with archive-only smoke tests on every platform; CI hygiene; nightly long tests (`build/packaging-release-bench`)
- TODO real distribution: Developer ID signing + notarization (macOS), Authenticode (Windows), AppImage/Flatpak (Linux)
- DONE fresh-eyes verification of the slice against the specification (verification-1, verification-2: `docs/reports/verification-2.md`)

- DONE test-suite leak check judges only its own process (concurrent suites in other worktrees no longer fail it) (`fix/ui-robustness`)

## Vegetation (plan: research in docs/reports/veg-realism-1.md)
- DONE step 1: scanned CC0 foliage atlases and bark on the procedural skeletons, real-scale cards, colour fix, merged surfaces, per-part shaders, grouped MultiMeshes, cheaper shadows (`feat/veg-realism-1`)
- DONE step 2: ground, meadow and light under the canopy: scanned CC0 ground cover (grass clumps, daisies, yellow flowers, herbs, ferns) and turf / leaf / needle litter, client canopy raster (cover, conifer share, stand, settled) for forest floor, under-canopy ambient, far forest carpet and the horizon colour, flowers in drifts, far meadow colour from the cards, grade (`feat/veg-ground`, docs/reports/veg-ground.md)
- TODO [small] measure the ground at Low / Medium / Ultra and in the forest scenario (only the High walk measured)
- TODO [medium] forest interior still light: a moss / understory layer and darker lower crowns; distant relief beyond the loaded terrain (Overview heights for a far terrain mesh) so the horizon is not a plane
- DONE step 3: parametric Weber-Penn style skeletons with per-species habits for all 12 core trees and shrubs, 4 shape variants each (spruce: closed-forest variants by crowding), shell-filled clumped crowns over a leafy core, depth-in-crown shading, matte leaves (no more frosted crowns), one impostor atlas for every species, startup mesh cache, `veg_crown` LOD0 crown density per preset (`feat/veg-crowns`, docs/reports/veg-crowns.md)
- DONE step 4: far trees as matched camera-facing impostors (two elevation frames, baked normal + crown AO, lit like the cards; the grey shards were specular frosting on flat crossed quads), crown-core lattice removed (noise holes instead of tiled sprite margins), lobed crown outlines, dark birch twigs and shaded limbs, mottled horizon canopy (`feat/veg-far`, docs/reports/veg-far.md)
- DONE beech / alder / hazel: dense beech-type cluster scan (ambientCG LeafSet001); palm frond texture (Poly Haven island_tree_01) (`feat/veg-leafy`)
- DONE step 5: branching and clustered crowns: forked trunks with heavy limbs, crowns of distinct foliage masses, species proportions, per-cluster cores, headless CPU specimen render and crown metrics, in-process cost A/B against main's crowns (`feat/veg-leafy`, docs/reports/veg-leafy.md)
- DONE clustered crowns at High showed their cores as dark balls: leaf-cluster quads, no cores, limbs hidden (`fix/veg-crown-masses`, docs/reports/veg-leafy.md Part B)
- TODO [small] leaf-cluster masses up close read as rounded "pom-poms" with flat lit tops; a lit near-horizontal quad can show as a bright stripe; try a second, irregular cluster cell per species and a softer top quad
- WIP cooler tints on the five broadleaf species. At eye level the alder impostor measured 0.98 and 1.06 of LOD1 luma (PR #47, report C10).
- DONE walk vegetation cost: x0.823 of 2b85abd's crowns, forest x0.593 (`fix/veg-crown-masses`)
- DONE winter line-up capture after the beech / palm recolour (`fix/veg-crown-masses`)
- WIP crown masses lit as boxes, hollow centres, sheen (`fix/veg-crown-shading`, docs/reports/veg-leafy.md Part C)
- WIP High cost measured for PR #47. Against 2b85abd the medians were 0.747× on the walk and 0.494× in the forest. Against 13ceae0 the ratios were 1.057× and 0.811×. See BENCHMARKS.md.
- WIP Part C impostor contrast and near limb cover (PR #47, reports C9–C10). Two `lodcheck` comparisons passed for the five crown-shaded trees at both angles. The LOD0 mesh keeps both crossed cards over bare limbs.
- TODO [small] Check the remaining species at the LOD switch. Hazel, pine and palm reached 1.29, 1.28 and 1.22 eye-level luma on a repeat. Palm and dwarf willow still lose coverage at 35 degrees.
- WIP crown sky fill / up-lean overshoot in-world, fixed in part (darker than the review round, still lighter than reference 2): fill per environment (game 0, specimen 0.2), up-lean 0.2, stronger crown AO (`fix/veg-crown-shading`, report C8)
- WIP stand cover now darkens the lower crown, but bright patches are still visible from the forest floor (report C10).
- WIP horizontal outer cards in the upper third now curve at LOD0. Remaining close-up artefacts include straight leaf edges, dark twig strokes and a triangular stroke in the oak stand, and angular shadows in the broadleaf close-up.
- TODO [small] specimen close-ups still show cut-out card sprays: denser leaf-cluster sprites for oak (rebuild oak_leaves with the dense composition, no added size)
- TODO [small] palm fronds from a palm-frond scan (now pinnate rows of birch sprays)
- DONE dense forest vegetation cost back below the pre-#43 figure (47.1 / 45.9 % vs 47.3 %) without thinner crowns (`feat/veg-far`)
- TODO [small] closed-forest spruce variant: trees at chunk edges count fewer neighbours (deterministic, chunk-local); a cross-chunk count would need the neighbours' data at build time
- DONE impostor bake cached with the meshes (1.2-1.9 s -> 17-21 ms at load) (`feat/veg-far`)
- TODO [medium] far forest beyond the loaded terrain is a flat mottled plane: distant relief (Overview heights) and impostor-free canopy to the view distance
- TODO [small] signal 11 inside GDScript when several threads ran the mesh generator on a cold start (always at `VegetationMeshGen.shape_ratio`); worked around by serial generation in `feat/veg-far` (first start 0.85 -> 1.6 s once); root cause in the engine not found; other GDScript worker jobs (chunk builds) unchanged
- DONE measure the forest scenario A/B before/after (`feat/veg-crowns` §5)
- TODO [small] attribute the in-game texture-memory rise (172.7 -> 228.5 MB in the walk; vegetation textures account for ~9 MB)

## Open findings from verification-2 (main @ 90c474f; severity, size)
- TODO [high, small] debris frozen mid-air at its built pose keeps collapsed roofs standing and is saved that way: new saves fixed by PR #31 (debris waits for a slot instead of freezing; `test_debris`), still to do: repair existing saves (treat a DEBRIS pose equal to the built pose as unsettled on load) (`game/world/debris_system.gd`)
- DONE roof material visible through wedge gaps at interior ceilings (`fix/ceiling-gaps`, docs/reports/ceiling-gaps.md): it was the ceiling underside drawn with the exterior finish (shader shelter-map probes), not a geometry gap; slabs marked in instance data, regression test on the real core
- TODO [low, small] window / door head soffits (lintel undersides) show the exterior finish across the whole reveal, a thin dark band above the window trim seen from inside (`game/materials/building.gdshader`, same shelter-map rule)
- DONE [medium, small] hard sun shadows at full overcast: direct beam fades with cloud cover (Kasten & Czeplak), sun source widens 0.53 -> 3 deg; `test_env` (2 new), before/after captures (`docs/reports/env-findings.md`)
- DONE (measured, target FAIL) [medium, medium] frame rate at the default High preset: quiet-CPU walk with residents and props, High 13-16 FPS GPU-bound (vegetation ~50 % of the GPU frame, shadows ~45 %, post ~21 %); main-thread stalls fixed (GPU readback in lit-window updates, grass on workers: process p99 62-79 -> 9-13 ms); CI walk guard with people and props at High (`perf/high-preset`, docs/reports/perf-high-preset.md)
- TODO [medium, medium] High at 60 FPS: GPU work, not CPU. DONE in `feat/veg-realism-1`: fewer vegetation MultiMeshes (grouped per mesh), a cheap shadow caster for LOD1 trees (crown hull), vegetation shadows end at the LOD1 range; walk 14-16 -> 17-19 FPS. Owner decisions: default preset for new players (only Low reaches 60 FPS on the M2), High retune (shadow filter / atlas / render scale / LOD1 range). Also: Settings `changed` rebuilds vegetation and grass for any setting change (e.g. audio volume)
- DONE [medium, small] create-world form defaults to "small" (128 m); default to the 1 km suburb (`fix/ui-robustness`, docs/reports/ui-robustness.md)
- DONE [medium, small/medium] player-body leg IK went NaN once and stayed NaN: degenerate IK fixed, input sanitising + pose reset, player finite guard (`fix/ui-robustness`); the trigger itself was not found (fuzzing with finite inputs gives no NaN) - TODO if it recurs: the first non-finite input is now logged once per pose / player
- DONE [low-medium, small] diagnostics overlay overflows the screen: fits from 1280x720 up (`fix/ui-robustness`)
- DONE [low-medium, small] weather sliders snap back to the live value while the override blends: sliders hold the target, a live column shows the blend, no slider is overwritten while dragged; core blend (90 s) unchanged (`test_controls_live`, `docs/reports/env-findings.md`)
- TODO [low, medium] pushed prop restored 0.11 m off on one of two loads (milestone exact): keep restored props frozen until nearby colliders exist (`game/world/prop_system.gd`)
- DONE [low, small] Load world list runs name and date together: two columns (`fix/ui-robustness`)
- TODO [low, user] delete the tool/test worlds already in the player's saves (list in docs/reports/ui-robustness.md; user data, not deleted by agents)
- DONE [low, small] wind direction: panel and HUD both show the meteorological "from" bearing; protocol `wind_dir_deg` stays "toward" and the panel converts; clouds and cloud shadows now drift downwind (were upwind) (`test_controls_live`, `docs/reports/env-findings.md`)
- TODO [low, medium] damage visuals read as white camouflage; cracks/spalling instead
- DONE [low, small] config gravity does not reach Jolt props and debris (`fix/ui-robustness`, `test_world_gravity`)
- TODO [low, small] night street under the lamps looks flat and evenly beige (verification-2, not addressed by PR #31's night changes)
