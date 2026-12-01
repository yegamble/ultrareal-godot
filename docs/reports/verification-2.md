# Verification 2: second fresh-eyes audit of main

Audited commit: **`90c474f`** (origin/main, 2026-12-01). Draft PR #31
(`fix/game-stability`) was not merged and is not covered. Where a finding falls in
an area PR #31 says it fixes, the finding says "addressed in PR #31 (not verified
by me)".

Machine: Apple M2, 24 GB, macOS, Godot 4.5.2, Go 1.26. Another agent ran Godot and
its own test suite at the same time, and my own `tools/test.sh` overlapped my play
sessions. The 1-minute load average was between 6 and 70. Every frame time below
is **indicative only**. None of them went into BENCHMARKS.md.

I changed nothing in `core/` or `game/`. The driver script was a `SceneTree` script
in a scratch directory outside the repository (section 2). The worlds it created
in the player's save directory were deleted afterwards.

## 1. Verdict

**Yes, the slice is playable, and it is real.** From the main menu I created the 1
km² suburb, walked its sidewalks among rendered residents and entered houses. I
broke a house with the destroy tool, pushed a prop, dug the ground, and changed
season, weather and time. I opened the map and saved from the pause menu while
paused. I quit to desktop, relaunched and loaded the world:

- states identical;
- 83 debris poses at 0.0000 m;
- the dug terrain exact.

This worked on the native library, and the same save loaded over IPC. Since
verification-1, four gaps were closed and I saw each one closed in the game:

- people are rendered;
- the map shows real data;
- trees are bare in winter;
- the pause-menu save works while paused.

The full test suite is green: Go with and without `-race`, and Godot 156/0/0.

What hurts it most:

1. **Collapsed roofs can stay floating in mid-air, and the save keeps them there.**
   The debris cap freezes falling pieces where they spawn. After the milestone
   collapse, 13 roof and ceiling pieces sit exactly at their built positions while
   the core considers them down. This is addressed in PR #31 (not verified by me).
   Saves already written keep the frozen poses.
2. **Interiors show the roof through the ceiling.** In every house I entered (3 of
   3), the roof's outside material shows through wedge-shaped gaps where the
   ceiling meets the outer walls.
3. **Lighting under cloud is wrong.** At full overcast in rain or snow, the sun
   keeps hard, full-opacity shadows.
4. **Frame rate at the default (High) preset.** In my sessions it ran at 14-20 FPS,
   with a main-thread "process step" of 54-63 ms. The machine was contended, so
   this proves nothing either way. The only frame-time evidence is still the
   headless Low flight, which has no people and no props in it.

The spec's realism bar is still not met. Leaf cards, mannequin-like people and
camouflage-pattern damage look stylised up close.

## 2. What was executed

| Run | Result |
|---|---|
| `tools/test.sh` (gofmt, vet, staticcheck, `go test -race ./...`, non-race `go test ./...`, build core, Godot tests with `ULTRAREAL_NO_SKIP=1`) | **all ok**. Go: every package `ok`, with 11 (race) and 7 (non-race) intentional skips listed. Godot: **156 passed, 0 failed, 0 skipped**, 548.6 s. `SUMMARY: all checks passed`, exit 0. Load 70 -> 10 |
| `tools/run_milestone.sh --transport=native` | **PASS**: 30 walls destroyed, 55 debris, states identical (40 removed, 55 detached), debris worst 0.0000 m, terrain 11.243 = 11.243, prop 0.0000 m |
| `tools/run_milestone.sh --transport=ipc` | **PASS**: same checks, terrain 11.241 = 11.241 |
| Driven play session 1 (preset left at the form's default "small", seed 4242, native) | everything worked; one NaN episode (finding 6) |
| Driven play session 2 (preset suburb 1 km, seed 4242, Persistent, native): create -> walk -> people -> inspect -> destroy -> push -> dig -> winter/snow -> rain -> night -> map -> diagnostics -> pause-menu Save while paused -> Quit to desktop | all steps completed. Save while paused: `ok`, 4.8 KiB, 22 ms |
| Relaunch -> Load world -> same save (native) | states identical (39 removed, 83 detached), 83 debris poses worst 0.0000 m, dig 20.785 = 20.785, **prop 0.11 m off** |
| Relaunch -> Load world -> same save over IPC (`--sim-transport=ipc`) | states identical, debris 0.0000 m, dig exact, prop 0.0066 m off. After quit no `ultrareal-sim` process was left (`pgrep`) |
| Interior session (suburb, persistence Disabled): entered 3 houses through their front doors with F, 4 ceiling views each, rain indoors | roof visible through ceiling gaps in 3/3. No rain indoors. Disabled persistence created no save directory |
| Structure check: reloaded the native milestone world and listed what still stands | no wall, slab or roof is intact in the core. 13 detached roof and ceiling pieces have debris poses **0.00 m** from their built positions |
| Weather sliders through the F2 panel | overrides are sent, but the values move slowly (finding 8) |
| Benchmark spot checks: `go test ./stream -bench IdleViewerUpdates -benchtime 1500x` | 0.135 idle wakeups/op (claimed 0.14): holds |
| `go test ./wiring -run TestDestructionBurstSendsOnlyChangedSections -v` | PASS. 14 frames, **166,420 bytes** (claimed 160,666; still -91 %) |
| Player save directory before and after the test suite (`ls -laR`) | `tools/test.sh` on main wrote nothing there. `tools/run_milestone.sh` does write there: two `milestone_*` worlds, which I deleted |

**How the game was driven.** A `SceneTree` script started `res://ui/main.tscn` in a
1600x900 window. It drove the game the way a player would:

- It pressed the menu's own buttons by emitting `pressed`.
- It filled the create form's name, seed and preset fields.
- It used tools and keys through `InputEventAction`: hotbar 1-7, LMB/RMB, F, F2,
  F3, M, Esc.
- It walked with `Input.action_press`.
- It aimed by setting the player's yaw and pitch (what the mouse does).
- It moved between places with `PlayerController.teleport`, instead of walking
  there.

Screenshots were taken with `BenchUtil.capture` and saved as 960 px JPEGs. I looked
at every one. Seventeen are kept in `docs/screenshots/verify2/` and replace the
previous agent's twelve. I re-derived each of that agent's filename hints; see the
findings.

## 3. Spec items

Verified = I executed it this session. Inferred = code reading only.

### First slice

| Item | Status | Evidence |
|---|---|---|
| Playable procedurally generated 1 km² environment | PASS (with finding 5) | session 2: suburb, `size_m` 1000, ready 12.8 s after Create; `01-create-form-default-small.jpg` shows the form defaults to 128 m |
| Residential neighbourhood | PASS | `02-spawn-street.jpg`, `12-map.jpg` (cul-de-sac suburb, lots, houses) |
| Surrounding forest | PASS | `02`, `09`, `10`. Forest fills the world around the suburb |
| Realistic terrain | PASS (functional), stylised look | the map shows eroded relief, a lake and a sea edge; walking stays on streamed collision (`on_floor=true`) |
| Roads and sidewalks | PASS | `02`, `03`, `12` |
| Procedural houses with interiors | PASS with defect | 3 interiors entered through opened doors: furniture, stairs, shelving. The roof shows through the ceiling (finding 2) |
| Human characters | PASS (procedural, stylised) | 26 residents known near the spawn, walking on sidewalks (`03-people-on-sidewalk.jpg`) |
| Physically interactive objects | PASS | push tool: prop moved 1.83 m, 60 moved reports |
| Destructible building components | PASS (functional) / FAIL (visual, finding 1) | 55 RMB strikes -> 39 removed, 83 detached, debris settled; `06`, `07`, `08` |
| Dynamic lighting and weather | PASS (functional) / FAIL (overcast shadows, finding 3) | presets snow, rain, clear; night 23:00; season 21 -> 172 |
| World seed creation | PASS | form seed 4242 -> Config JSON, share string |
| Optional persistent environmental damage | PASS | form offers Disabled / Seed only / Persistent / Historical. Disabled wrote no save; Persistent restored |
| Chunk streaming | PASS | overlay: 256 chunks loaded, 0 queued; walking and teleports stream ground |
| Performance diagnostics | PASS (content) / FAIL (layout, finding 7) | F3 overlay: FPS, p95/p99/max, process/physics step, draw calls, VRAM, core stats |
| Explore, interact, modify, save, close, reopen, recover | **PASS** | section 2, sessions 2 + reload (native and IPC) |

### Go-first milestone

| Item | Status | Evidence |
|---|---|---|
| Deterministic generation from a seed | PASS | `tools/test.sh` (`wiring.TestGenerationOrderIndependence`, `terrain.TestSameConfigByteIdentical`, …). Not re-run through the binary this time (V1 did) |
| Parallel chunk generation | PASS | same; 1 vs 5 workers byte-identical in `wiring.TestGenerationOrderIndependence` |
| Background streaming | PASS | game ready in 8-13 s while chunks keep arriving. Headless frametime: 286 chunks in 40 s |
| Stable frame times | UNVERIFIED by me | headless Low flight from `tools/test.sh`: IPC avg 7.10 / p99 15.3 / max 129 ms; native 6.95 / 9.60 / 104 ms (load 10-21). This flight has **no people and no props**. Windowed High under load: 50-72 ms avg (finding 4) |
| Real-time Godot physics | PASS | Jolt props, debris and player on streamed collision |
| Persistent object displacement | PASS (with finding 9) | milestone 0.0000 m on both transports; menu session 0.11 / 0.0066 m |
| Persistent environmental damage | PASS | states identical, debris 0.0000 m, dig exact after relaunch |
| Save and reload | PASS | pause-menu Save while paused, Quit to desktop, Load world |
| Independent Go unit tests | PASS | `go test -race ./...` and non-race: all `ok` |
| End-to-end Godot integration tests | PASS | 156/0/0 with the core built and `ULTRAREAL_NO_SKIP=1` |
| Native and IPC interchangeable; IPC process launches and ends with the game | PASS | same save loaded natively and over IPC with identical states; milestone PASS on both; no `ultrareal-sim` left after quit |

### Standing rules

| Rule | Status | Evidence |
|---|---|---|
| Go core has no Godot dependency | PASS | `core/go.mod` requires only `klauspost/compress`; "Godot" appears in `core/` only in comments |
| Determinism independent of order and thread count | PASS | tests above |
| No placeholders passed off as features | PASS (spot check) | no TODO/stub markers behind features. The `pass` bodies in `game_session.gd`, `player_tool.gd`, `world_interaction.gd` and `sim_transport.gd` are base-class defaults that subclasses override |
| PASS only with evidence | mostly holds | stale rows corrected in ACCEPTANCE with [V2] notes (section 6) |
| Visual target realistic, not cartoonish | FAIL | stylised leaf cards, mannequin-like residents, camouflage-pattern damage (`06`, `07`) |
| Tests and tools do not write the player's saves | FAIL on main | 13 `milestone_*`, 5 `loop_world_*` and 1 `dbg_world_*` in `user://saves`, all listed in Load world (`15-load-list.jpg`); `tools/run_milestone.sh` still writes there. Addressed in PR #31 (not verified by me) |

## 4. Findings, by severity

### 1. High: debris frozen mid-air makes collapsed roofs stand, and the save keeps it

Addressed in PR #31 (not verified by me).

- **Did:** `tools/run_milestone.sh --transport=native` removed 30 ground-floor wall
  pieces. I then reloaded that world and, for each roof and slab component,
  compared its saved DEBRIS pose with its built position.
- **Saw:**
  - The core has no intact wall, slab or roof left.
  - 13 detached pieces (`roof_pitched` 70-73 and 76-79, `floor_slab` 67-69 and
    74-75) are **0.00 m** from where they were built.
  - On screen, half the roof hangs in the air over an empty ground floor
    (`08-milestone-roof-frozen-midair.jpg`).
  - The same holds after reload, because those poses are persisted.
  - The previous agent's "11-collapse-roof-stands" shows the same thing.
- **Expected:** detached pieces fall, then settle.
- **Cause:** `game/world/debris_system.gd` `_make_room()` (main, ~line 107). When
  the awake cap is reached, it calls `_force_settle()` on the oldest awake body
  (lines 337-342), which freezes it where it is and reports it settled. A burst of
  detaches spawns and freezes bodies in the same frame.
- **Fix:** small, if PR #31 merges as described (bodies wait frozen and unreported
  for a slot). Medium to also repair saves already written:
  - on load, treat a DEBRIS pose equal to the built pose (or one with nothing
    under it) as unsettled;
  - or record a "forced" flag with the pose.

### 2. High (visual): the roof shows through every interior ceiling

- **Did:** entered 3 houses on suburb seed 4242: opened the front door with F,
  walked in (`viewer_inside=true`), and looked up in four directions.
- **Saw:** wedge-shaped gaps along the ceiling-to-outer-wall junction, through
  which the roof's mossy outer material is visible. Over door lintels, a band of
  roof texture shows above the frame (`04-interior-roof-through-ceiling.jpg`,
  `05-...-2.jpg`). The previous agent's "06-interior-roof-leak" shows it too.
- **Expected:** a closed ceiling.
- **Cause:** unknown. In `core/settle/house_emit.go` `roofs()` (~line 321) the
  roof prism sits on the ceiling top (`cy1`) and the ceiling is emitted in strips
  (gen 4), so the placement looks right in the core. Suspects:
  - the client roof render mesh with parts (`game/world/building_shapes.gd`;
    `building_system.gd:_has_parts` for roof materials) extending below its box;
  - ceiling strips not reaching the wall faces.
- **Fix:** medium. Render one house's roof and ceiling components in isolation to
  find which one leaves the gap. Add a test that rays upward from inside every
  room of a few houses must hit a ceiling, not a roof.

### 3. Medium (visual): hard sun shadows under full overcast

- **Did:** the Snow preset on day 21 at noon, and the Rain preset on day 172 at
  11:00, both through the F2 panel buttons.
- **Saw:** cloud cover 1.00, sun `light_energy` 0.33 (snow) / 0.41 (rain),
  `shadow_enabled` true. Hard tree and pole shadows lie on the road under a grey
  sky (`09-winter-overcast-hard-shadows.jpg`, `10-rain-overcast-sun-shadows.jpg`).
  This re-derives the previous agent's 08 and 09 hints.
- **Expected:** diffuse light, with soft or no directional shadows at full
  overcast.
- **Cause:** `game/env/astro.gd:89` attenuates sun energy only down to 15 %.
  `game/env/env_system.gd:~262-266` never changes `shadow_opacity` or softness
  with cloud cover. Auto-exposure then brings the dimmed sun back to full contrast.
- **Fix:** small. Fade `sun.shadow_opacity` to about 0.1 and widen
  `light_angular_distance` as cloud cover goes from 0.6 to 1.0. Shift energy to
  ambient and sky. Add a test on the light state at cloud 1.0.

### 4. Medium: frame rate at the default preset (indicative only)

- **Did:** took frame samples in the windowed sessions at the default "High"
  preset (`Settings` preset 2).
- **Saw:**
  - standing at the spawn, HUD only: 72 ms average (14 FPS), p99 86 ms;
  - walking: 50-65 ms average;
  - overlay: "process step" 54-63 ms against "physics step" 1-22 ms; about 5,000
    draw calls and 3.6 M primitives (`13-diagnostics-overflow.jpg`).
  The load was 10-30, with two test suites running.
- **Expected:** stable, playable frame times at the shipped default.
- **Cause:** unknown, and not attributable under this load. The main-thread
  process step dominates; people, vegetation and debris updates are the
  candidates.
- **Fix:** medium.
  - Run `tools/bench.sh` on a quiet machine at High with people enabled.
  - Add people and props to the `test_sim_frametime` flight: it currently reports
    `people 0` and `props 0`.
  - Consider defaulting to Medium if High stays below 30 FPS on the M2.

### 5. Medium: the create-world form defaults to a 128 m world

- **Did:** Main menu -> Create world.
- **Saw:** preset "small": 128 m, building density 0.2, a handful of houses
  (`01-create-form-default-small.jpg`). A new player who presses Create gets a
  128 m world, not the 1 km² neighbourhood.
- **Expected:** the default is the slice the spec asks for (suburb, 1 km²).
- **Cause:** `game/ui/world_create_screen.gd` builds the preset option with index
  0 (`UIKit.option(grid, preset_items, 0, ...)`), and `WorldConfig.PRESETS` lists
  "small" first.
- **Fix:** small. Default to "suburb".

### 6. Medium: the player body's leg IK went NaN once and never recovered

Not reproduced.

- **Did:** session 1 on the small preset, right after collapsing a house with the
  player next to the debris.
- **Saw:**
  - 10,930 errors: `Basis [nan…] must be normalized`, at
    `people/human_pose.gd:723-726` (`_solve_leg`), from `player/player_body.gd:127`;
  - plus 2,741 `instance_set_transform: !v.is_finite()`;
  - from then on the terrain sample at the player's aim was NaN, and the push tool
    sent a prop 2,144 m away.
  Two further attempts did not reproduce it (session 2, and a dedicated 600-frame
  watch on the small preset).
- **Expected:** a non-finite input is rejected and the pose resets.
- **Cause:** unknown trigger. `HumanPose` keeps state between frames (hips,
  feet), so one NaN input is never cleared, and `_solve_leg` has no finite check.
- **Fix:** small for the guard: check `is_finite()` on the root and ankle targets,
  and reset the pose. Medium to find the trigger: log the first non-finite
  player or pose value with its inputs.

### 7. Low-medium: the diagnostics overlay runs off the screen

- **Did:** F3 at 1600x900.
- **Saw:** the overlay rect is 1535x1300 px starting at x=1200. About 40 core-stat
  lines run off the bottom, and the summary line ("chunks … buildings 60 (8706
  inst…") runs off the right edge. Integers print as floats ("saves: 1.0")
  (`13-diagnostics-overflow.jpg`). This re-derives the previous agent's hint.
- **Cause:** `game/ui/diagnostics_overlay.gd`: the core stats are one label line
  per key with no scroll or clip, and the main label does not wrap.
  `game/ui/game_ui.gd:55-61` anchors the overlay top-right with no maximum size.
- **Fix:** small. Put the core stats in a `ScrollContainer` with a maximum height
  (or show a curated subset), clip or wrap the summary, and format integers.

### 8. Low-medium: weather sliders look dead

- **Did:** set cloud cover 0.9, fog 0.6 and wind 12 m/s on the F2 sliders.
- **Saw:** 12 s later the state was cloud 0.02 -> 0.12, fog 0.00 -> 0.07 and wind
  3.2 -> 4.2 m/s. Each slider jumps back to the live value about four times a
  second.
- **Expected:** a visible response, or the target shown while it blends.
- **Cause:** by design the core blends at a bounded rate
  (`env.TestQuantityOverridesBlendAtBoundedRate`). Meanwhile
  `game/ui/env_panel.gd` `_process` (~lines 117-126) overwrites each unfocused
  slider with the current value, so the player's target disappears.
- **Fix:** small. Show target and current separately (for example a ghost marker),
  or offer an "apply now" that sets the value without blending.

### 9. Low: a pushed prop's pose is not restored exactly on every load

- **Did:** pushed a prop, saved, then loaded the same save twice.
- **Saw:** 0.11 m off on the first load (native), 0.0066 m off on the second
  (IPC). The milestone's prop was exact on both transports.
- **Expected:** < 0.03 m, the milestone's own bound.
- **Cause:** unknown. Candidates are post-load settling of the prop
  (`prop_system.gd` `waiting_for_ground` unfreezes it when collision arrives) and
  the order in which neighbouring props and debris appear.
- **Fix:** medium. Keep restored props frozen until the colliders within 1 m
  exist, then wake them only if they are disturbed.

### 10. Low: the Load world list runs the name into the date

The list is also cluttered with test worlds.

- **Did:** opened Main menu -> Load world.
- **Saw:** entries like "verify2s_17961563442026-12-01 20:19:15", truncated. The
  `\n` in the item text does not break the line in the `ItemList`. 19 of 20
  entries are tool or test worlds (`15-load-list.jpg`).
- **Cause:** `game/ui/load_world_screen.gd:47`.
- **Fix:** small. Use two columns or a separator. Clutter from new runs is
  addressed in PR #31; delete the existing junk once.

### 11. Low: the wind direction disagrees between HUD and panel

- **Saw:** the HUD says "wind 2.5 m/s from 285°", while the F2 panel's Wind Dir
  shows 105 (`16-env-panel.jpg`).
- **Cause:** `env_panel.gd` shows the direction the wind blows towards
  (`atan2(x, -z)`); the HUD shows where it comes from.
- **Fix:** small. Use one convention and label it.

### 12. Low (visual): damage looks like camouflage

- **Saw:** damaged brick walls and debris carry large white blotches
  (`06`, `07`).
- **Fix:** medium. Use cracks, spalling and dust driven by the damage value,
  instead of a blotch mask.

### 13. Low: world gravity does not reach props or debris

Inferred from code; still open from V1.

- `gravity` is applied only to `player.gravity_vec`
  (`scenes/game_world.gd:129`). Jolt bodies use the project default.
- **Fix:** small. Set `PhysicsServer3D.area_set_param(...GRAVITY...)` on the
  world space from the config.

### 14. Low (doc): stale number

- `TestDestructionBurstSendsOnlyChangedSections` now gives 166,420 bytes (claimed
  160,666 in BENCHMARKS and ACCEPTANCE). Still -91 %.

### Seen but in PR #31's scope (not verified by me)

- **Night street lighting.** At 23:00 the road under the lamps is lit
  beige-yellow and evenly; it looks flat (`11-night-street.jpg`).
- **Residents do not avoid the player.** The client sends no Obstacles.

Process note: the two worktrees' test suites share
`~/Library/Application Support/Godot/app_userdata/Ultrareal/test_saves` when run
at the same time. Isolating by worktree or PID would remove a source of
cross-talk.

## 5. Verification-1 findings: status

| V1 finding | Status now | Evidence |
|---|---|---|
| Pause-menu Save hangs while paused | **Fixed (verified)** | Save while paused completed: `ok`, 22 ms (`14-pause-save-while-paused.jpg`) |
| Roofs stay up when every ground-floor wall is gone | **Core fixed; client open** | the core drops everything (structure check: nothing intact), but the debris freeze leaves pieces in place (finding 1, PR #31) |
| 11 dead weather sliders, Cloudy = Overcast, no Auto | **Fixed (verified), with a UX caveat** | Cloudy, Overcast and Auto buttons are separate; sliders send overrides (finding 8) |
| No seasonal vegetation | **Fixed (verified)** | bare broadleaf trees on day 21 (`09`) |
| Map empty | **Fixed (verified)** | `12-map.jpg` |
| Stylised, not photorealistic visuals | **Open** | finding 12 and section 3; interiors are much better than V1's bare halls (`04`, `05`) |
| No people | **Fixed (verified)** | `03-people-on-sidewalk.jpg` |
| Frame rate under load | **Open / unproven** | finding 4 |
| Save migration (no shipped format migration) | **Generation migration shipped; format: nothing to migrate** | `sim.TestPlanMigration`, `wiring.TestGenVersion3SaveMigrates` pass in `tools/test.sh`; ACCEPTANCE is accurate |
| "Every core test on both transports" | **Mostly fixed** | 4 IPC-only crash tests remain, each with a stated reason (ACCEPTANCE) |
| `tools/test.sh` skipped 26 core tests on a fresh clone | **Fixed (verified)** | it now builds the core and sets `ULTRAREAL_NO_SKIP=1`: 0 skipped |
| Population resume "1 mm" vs a 0.6 m assertion; door-to-door count; crash rounds; chunk-edge splat/aux | **Fixed in tests** | all pass in `tools/test.sh`; I did not re-read each assertion this round |
| Debris "falls and sleeps" (a forced freeze also passes) | **Still true on main; now visible** | finding 1; PR #31 adds `stat_forced_midair` |
| Full erosion / week plausibility not in CI | **Fixed** | `TestFullErosionDeterministic` runs under `-race` (ACCEPTANCE); non-race pass in `tools/test.sh` |
| Dead config knobs (`physics_complexity`, `destruction_fidelity`, `planet_radius_m`, `env_complexity`, `arch_style`, `tech_era`) | **Fixed or flagged** | fidelity budgets applied in the client (`SimWorld.apply_fidelity`, `test_fidelity`); planet radius disabled with "not used yet"; `tech_era` reported unsupported for 3 values |
| `gravity` not reaching Jolt bodies | **Open (inferred)** | finding 13 |
| World-creation help text pointed to the test scene | **Fixed** | the form's text now describes the Config JSON (`01`) |
| Persisted damage state 1 renders intact | **Fixed** | damage visuals present (`06`), with the finding 12 look |
| Doors not persisted | **Fixed (test)** | `test_world_doors` passes; not re-checked by hand |
| Packaging absent | **Fixed (per ACCEPTANCE; not re-run by me)** | `game/export_presets.cfg`, `tools/package.sh` |

## 6. ACCEPTANCE.md changes made in this pass

Rows corrected with **[V2]** notes:

- Physics stability: FAIL on main for mid-air debris.
- Seasonal vegetation and Map: confirmed in the game.
- No dead UI controls: slow-blend caveat.
- Stable frame times: indicative windowed numbers.
- Persistent object displacement: 0.11 m on one load.
- Save and reload: confirmed through the menus.
- End-to-end Godot tests: 156/0/0, and the frametime flight has no people or props.
- World-creation fields: the client now applies fidelity; gravity still open.
- Time & weather panel: client fixed.
- Map view: FAIL -> PASS.
- Seasons (visual): FAIL -> PASS.
- Human characters: FAIL -> PASS (stylised).
- Packaging: stale FAIL -> points to the PASS rows.

New rows, all FAIL: interior ceilings, overcast lighting, diagnostics layout,
create-form default, and player saves written by tools (on main).

## 7. Spec areas outside the slice that are absent

- Planet scale: no cube-sphere; the "planet" preset is flat and the radius is
  ignored (flagged unsupported).
- Tectonics and a biome map.
- Cities beyond one neighbourhood: no dense-urban generator, arterials,
  commercial zones or apartments.
- Vehicles and traffic.
- Spatial weather (fronts); the weather is one global series.
- Photoreal assets: scanned or authored humans, cloth, hair, mocap.
- Signed and notarized distribution.
- A Godot-side long-session memory soak.
- Rendering on Windows and Linux (CI is headless only).

## 8. Not verified by me

- Anything in PR #31.
- Frame times on a quiet machine, at any preset.
- Gamepad input.
- Long sessions (over 15 minutes).
- Snapshot restore and Reset world through the UI (their tests pass in the suite).
- Windows and Linux runtime.
- Cross-architecture determinism.
- Exported packages; I did not run `tools/package.sh`.
- The trigger of the NaN episode (finding 6).
- The exact cause of the ceiling gaps (finding 2).
