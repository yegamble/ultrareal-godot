# Game presentation layer (Godot 4.5) — wave 1 report

Branch `feat/game-presentation`. Everything lives in `game/` (typed GDScript +
shaders, ~8.4 k lines GDScript, ~1.1 k lines shader code), `tools/test_godot.sh`
and the `godot` job in `.github/workflows/ci.yml`.

Status words follow `ACCEPTANCE.md`: PASS = executed with evidence,
UNVERIFIED = not executed.

## What exists

| Area | Where | State |
|---|---|---|
| Project: Forward+, **Jolt Physics**, 1 unit = 1 m, 60 Hz physics with **physics interpolation**, shader globals | `game/project.godot` | PASS (tests check engine + interpolation) |
| `Settings` autoload: presets Low / Medium / High / Ultra / Experimental (+ Custom), persisted to `user://settings.cfg`; drives upscaler (TAA, FSR 1, FSR 2.2, MetalFX temporal with fallbacks), render scale, MSAA, SSAO, SSIL, SSR, GI mode (off / SSIL / SDFGI), volumetric fog, glow, auto exposure, shadow atlas/filter/distance/splits, view distance, terrain radius, mesh LOD threshold, vegetation density + LOD ranges, grass radius, cloud ray-march steps, precipitation particle count, mesh-build budget, physics rate | `autoload/settings.gd` | PASS (tests) |
| Input actions registered in code, keyboard+mouse and gamepad | `core_types/input_setup.gd` | PASS |
| Environment: EnvState struct, sky, sun/moon, clouds, fog, rain/snow, lightning, shader globals, local `EnvDriver` | `env/` | PASS (tests + screenshots) |
| Terrain: protocol TERRAIN arrays → RS mesh with skirts + Jolt `HeightMapShape3D`; worker-thread mesh builds, per-frame commit budget, floating origin hook, water quads | `terrain/` | PASS (tests incl. core golden vectors) |
| Materials: procedural terrain, 16 building materials (protocol Material enum) with weathering, glass, water, foliage | `materials/` | PASS (renders; screenshots) |
| Vegetation: 5 runtime-generated species (oak-like broadleaf, birch-like broadleaf, spruce-like conifer, hazel-like bush, grass clump), 2 geometric LODs + baked impostor, MultiMesh per chunk/cell, trunk collision near the viewer, camera-following grass | `vegetation/` | PASS (tests + screenshots) |
| Player: FP / TP / free flight / spectator, walk/run/jump/crouch, slopes, step-up, swimming hook; tools grab/carry/throw, push, destroy, terrain raise/lower, place, remove | `player/` | PASS (tests drive the rig with InputMap actions) |
| UI: main menu, world creation (every Config field), load list, pause menu, HUD, time & weather panel, map, diagnostics overlay, settings editor | `ui/` | PASS (ui_preview walk-through + tests for world creation) |
| Presentation test scene (labelled on screen: "PRESENTATION TEST SCENE — local data, Go core not connected") | `scenes/sandbox_local.tscn` | PASS (launches from the main menu; tests drive `SandboxWorld`) |
| Headless test runner (47 tests) + CI job | `tests/`, `tools/test_godot.sh`, CI `godot` | PASS locally and in CI |
| Benchmark (camera path, JSON stats), screenshot tools | `bench/` | PASS (numbers below) |

## API for the core integration (next wave)

The sim client should only need the calls below; nothing in these systems
generates world content itself.

**Environment** (`EnvState` 0x88, `EnvControl` 0x08)

```gdscript
var s := EnvState.decode_payload(frame_bytes, 12)   # 12 = frame header; 76-byte payload
env_system.apply_state(s)                           # smooths 4 Hz pushes; snaps on big jumps
env_system.snap_state(s)                            # after load / teleport in time
```
`EnvDriver` is the local stand-in: disconnect its `state_changed` and feed the
pushes instead. UI time/weather controls call `controller.env_control(dict)`
with exactly the EnvControl JSON keys (`time_scale`, `set_time_of_day_h`,
`set_day_of_year`, `paused`, `weather` = preset name or overrides
`{cloud_cover, rain, snow, fog, humidity, lightning, wind_speed, wind_dir_deg,
temperature_c, wetness, snow_depth_m}`); the client implements
`env_control()` by sending that dictionary as JSON plus `get_state()`.
Convention: `sun_dir` points from the ground **towards** the sun, +X east,
-Z north. Time scale < 1 also sets `Engine.time_scale` (slow motion);
> 1 only fast-forwards environment time (physics stays real-time).

Shader globals every material reads (set by `EnvSystem`): `ur_wind` (m/s),
`ur_wind_offset` (integrated wind, m), `ur_wetness`, `ur_snow_cover`
(= snow_depth / 8 cm), `ur_rain`, `ur_temperature_c`, `ur_cloud_cover`,
`ur_humidity`, `ur_fog`, `ur_lightning` (current flash), `ur_sun_dir`,
`ur_daylight`, `ur_origin` (floating-origin offset mod 4096 m, so procedural
textures do not jump on rebase).

**Terrain** (ChunkData section 1)

```gdscript
var t := TerrainChunkData.decode_section(section_bytes, cx, cz, lod, version)
terrain_renderer.submit_chunk(t)       # latest data per chunk wins; nearest-first builds
terrain_renderer.drop_chunk(cx, cz)    # ChunkDrop 0x91
terrain_renderer.set_origin(origin)    # floating origin rebase (also sets ur_origin)
terrain_renderer.height_at(x, z)       # local-space query, NAN if not loaded
```
Knobs: `budget_ms` (main-thread commit budget, from Settings), `collision_max_lod`
(default 1: LOD 0-1 chunks get a Jolt height field), `collision_layer` (1),
`water_material` (quad at `water_level` when not NaN). Mesh, collision and
`height_at` use the same triangle split as Jolt's height field (diagonal
(x+1,z)-(x,z+1)) — verified to < 1 cm by test. Skirt depth grows with cell
size for LOD seams. Custom vertex data: `COLOR` = splat, `CUSTOM0` = one-hot
aux surface kind + wet bit.

**Vegetation** (ChunkData section 4, VegetationDestroyed event 7)

```gdscript
var v := VegetationSystem.decode_section(section_bytes)  # species/state/positions/yaw/scale
vegetation.set_chunk(cx, cz, v)
vegetation.drop_chunk(cx, cz)
vegetation.destroy_instance(cx, cz, index)     # state 1 / VegetationDestroyed
vegetation.lookup_hit(rid, shape_index)        # raycast hit -> {cx, cz, index} for reporting
```
The core's species table (`WorldInfo.info_json.species`, `core/veg`) maps
onto the generated meshes with
`VegetationLibrary.from_core_species(info.species, VegetationLibrary.create_default())`
→ register each result with `vegetation.register_species(s)`: matched by name
(birch) then kind (broadleaf/palm → oak mesh, conifer → spruce, shrub → hazel,
grass/fern/reed → grass clump), keeping the core id, rescaling the mesh to the
core's `height_m` and sizing trunk colliders from `trunk_radius_m` (tested).
The sandbox uses the built-in ids directly (0 oak, 1 spruce, 2 hazel bush,
3 grass clump, 4 birch).

**Buildings** (next wave renders components): `MaterialLibrary.building_material(material_id)`
returns the material for a protocol Material id. The shader assumes a **unit
box mesh scaled by the instance transform** (MultiMesh per material): bricks,
boards and shingles keep metric size and align to component edges; weathering
varies per instance from the world-position hash. For ordinary meshes set the
instance uniform `mesh_size` to the mesh extents.

**Tools → ReportEvents**: tools only raycast, emit signals and call a
`WorldInteraction`; the client implements it:

| WorldInteraction call | Tool signal | Protocol event |
|---|---|---|
| `terrain_edit(pos, radius, delta)` | `TerrainBrushTool.terrain_edit_requested` | 4 TerrainEdit |
| `destroy(hit, impulse)` | `DestructionTool.destruction_requested` | 2 ComponentDestroyed / 3 ComponentDamaged (core decides) or 7 VegetationDestroyed |
| `place_object(kind, xform)` | `PlaceTool.place_requested` | 5 ObjectSpawned (kind from `prop_kinds`) |
| `remove_object(collider, rid, shape)` | `RemoveTool.remove_requested` | 6 ObjectRemoved / 7 VegetationDestroyed |
| `water_height_at(pos)` | (player swim hook) | from terrain `water_level` |

Grab/push/throw act on local Jolt bodies directly (local physics is
authoritative); the client reports the outcome as ObjectMoved.

**Session / UI**: `GameSession.save_world/load_world/reset_world` → Save
(0x06) / OpenWorld (0x02) / Reset (0x09). `WorldConfig.to_json()` is the
`config_json` for OpenWorld (field set and types match `core/world.Config`;
seed is a decimal string; presets mirror `world.DefaultConfig`).
`DiagnosticsOverlay.set_core_stats(json)` shows the Stats (0x87) reply.
`MapView.set_heightmap(image, rect) / set_roads(polylines, widths) /
set_buildings(polygons) / set_player(pos, heading)`.

## Physically based vs. artistic

Physically motivated:
- Sky: single-scattering Rayleigh + Mie ray march over a spherical planet
  (sea-level coefficients from Bruneton/Hillaire), ozone absorption, Chapman
  approximation for light-path optical depth, Henyey-Greenstein Mie phase.
- Sun light colour/intensity from direct-beam transmittance (Kasten-Young air
  mass, Rayleigh + Mie + ozone extinction); solar position from declination and
  hour angle (tested against solstice/equinox elevations); moon phase from the
  synodic month.
- Cloud slab: Beer-Lambert extinction, light marching toward the sun,
  multiple-scattering octave approximation (Wrenninge), aerial perspective.
- Water: Beer-Lambert absorption per channel by water path length, Schlick
  fresnel, Gerstner waves whose steepness grows with wind speed.
- Wet surfaces darken by porosity and drop roughness (Lagarde-style);
  wind bending scales with v² (drag).
- Props: masses from real densities × volumes, per-material friction/bounce;
  grab force capped (mass-aware); throw speed capped.

Artistic approximations (said plainly):
- Not in physical light units; exposure is Godot auto exposure + AgX.
- Sun chroma compressed 35 % at low elevation; cloud ambient and
  "deck transmission" terms are fitted, not derived; moon brightness scaled
  up for perception; night airglow constant.
- Clouds are a ray-marched 2D-coverage × 3D-noise slab in the sky shader, not
  volumetric scene geometry (no cloud shadows on the ground, no flying through).
- Moon direction is an approximation (few degrees); stars are hashed, not a
  catalogue.
- Rain/snow are camera-following particles; they do not collide (rain falls
  through roofs) and do not produce splashes or ripples.
- All textures are procedural noise; materials are "plausible", not scanned.

## Benchmarks (measured on this machine)

Apple M2 (8-core CPU, 10-core GPU), 24 GB, macOS, Metal 3.2 Forward+,
window 1600×900, vsync off. `bench/benchmark.gd`: streams the sandbox fully
in, then flies a fixed 15 s camera path (plateau → road → forest → lake →
aerial vista); props and vegetation active, cloudy 10:00. The machine was
shared with other agents' builds/tests (load average 2–6), so run-to-run
variance is real: two runs per preset are shown.

| Preset | Upscaler (render scale) | Run | Avg FPS | Avg ms | p95 ms | p99 ms | Min FPS | Draw calls (avg) | Primitives (avg) | VRAM MiB | Static mem MiB | Chunks / veg instances |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Low | FSR 1 (0.67) | a | 119.7 | 8.35 | 9.94 | 11.44 | 41.4 | 241 | 0.40M | 150 | 104 | 133 / 2587 |
| Low | FSR 1 (0.67) | b | 113.6 | 8.81 | 10.98 | 18.61 | 29.3 | 235 | 0.40M | 150 | 104 | 133 / 2587 |
| Medium | MetalFX Temporal (0.80) | a | 32.7 | 30.56 | 58.62 | 98.32 | 6.9 | 999 | 0.79M | 308 | 133 | 348 / 7166 |
| Medium | MetalFX Temporal (0.80) | b | 53.1 | 18.82 | 22.00 | 26.01 | 18.4 | 1001 | 0.78M | 308 | 133 | 348 / 7166 |
| High | MetalFX Temporal (0.85) | a | 32.3 | 30.91 | 34.85 | 41.29 | 18.4 | 2037 | 1.09M | 394 | 153 | 583 / 14355 |
| High | MetalFX Temporal (0.85) | b | 33.1 | 30.20 | 34.35 | 37.26 | 24.1 | 2034 | 1.09M | 394 | 153 | 572 / 14355 |
| Ultra | Native + TAA (1.00) | a | 18.0 | 55.44 | 63.16 | 70.32 | 10.2 | 2764 | 1.52M | 569 | 187 | 1174 / 28208 |
| Ultra | Native + TAA (1.00) | b | 18.4 | 54.49 | 59.90 | 61.85 | 16.0 | 2766 | 1.52M | 569 | 187 | 1174 / 28096 |
| Experimental | Native + TAA (1.00) | a | 6.0 | 166.89 | 228.07 | 253.24 | 3.9 | 6541 | 2.72M | 1805 | 275 | 3090 / 72772 |
| Experimental | Native + TAA (1.00) | b | 5.4 | 186.45 | 252.54 | 313.31 | 3.2 | 6551 | 2.73M | 1804 | 275 | 3094 / 72774 |

Earlier single runs during tuning, same path (machine less loaded at the
time): Medium with MetalFX 0.8 → 77.5 FPS (p99 15.8 ms); High with MetalFX
0.8 → 51.0 FPS (p99 25.7 ms); High native + TAA → 29.5–41 FPS. Run "a" of
Medium above overlapped a load spike (p99 98 ms). The raw JSON per run is
produced by `bench/benchmark.gd` (not committed).

Numbers are steady-state rendering with streaming finished; the presentation
test world's generation itself runs in GDScript worker threads and is not part
of the measurement (warm-up took 8–60 s depending on radius).

Profiling notes (same machine, High): the first terrain shader cost ~40 ms per
frame (≈45 texture fetches per pixel with anisotropic filtering); the rewrite
(~7 fetches, branchy layers) took High from 12 to ~40 FPS before the later
grass change. SDFGI alone cost ~70 ms on Ultra (8 → 20 FPS when switched to
SSIL; SDFGI remains only in Experimental). FSR 2.2 is expensive on the M2;
MetalFX temporal at the same scale took Medium from 46 to 78 FPS, so Medium
and High use it where available (FSR 2.2 elsewhere). Physics props initially
spawned intersecting the terrain and never slept (~25 ms/frame of Jolt
constraint solving); fixed.

**60 FPS is reached reliably on this machine only at Low** (~115 FPS).
Medium measured 33–78 FPS and High 32–51 FPS depending on background load;
Ultra ~18 FPS; Experimental is a stress setting (~5–6 FPS, 1.8 GiB VRAM).
No preset above Low is claimed to hold 60 FPS here.

## Screenshots checked

Captured with `bench/world_preview.gd`, `bench/env_preview.gd` and
`bench/ui_preview.gd` (non-headless, window kept on top) and inspected.

![free flight over the lake](img/game-free-flight.jpg)
![grass, materials wall, test area](img/game-plateau-grass-materials.jpg)
![lake](img/game-lake.jpg)
![wet road / sunset / full-moon night / snow](img/game-weather-grid.jpg)
![world creation, map, pause menu, time & weather panel](img/game-ui-grid.jpg)

What looked wrong and was fixed along the way: overcast skies rendered as
clear (cloud ambient was the blue zenith radiance; now grey multi-scatter),
reversed `smoothstep` edges (undefined on Metal) hiding clouds and rain,
conifers losing all needles in distant mips (coverage-preserving alpha),
sparse cartoon grass tufts (now dense blade cards), moss covering whole walls,
blue "puddles" across grass in rain, saturated red sunsets, Caribbean lake
water, banding in low clouds, a spawn point inside a tree.

What still looks wrong / unrealistic:
- Vegetation reads as "good stylised", not photoreal: leaf cards are visible
  up close, conifer fronds look like flat layered planks, no bark normal
  depth, no subsurface scattering beyond Godot's backlight, impostors are a
  single side view (they rotate with the camera axis, no parallax).
- Terrain is clean noise: no erosion patterns visible at mid distance (the
  local heightfield is test data; the core's eroded terrain will help),
  distant rock is flat-shaded and pale, grass ground between clumps is too
  uniform.
- Building materials are only seen on test slabs; edge wear, window recesses
  and real geometric detail do not exist yet.
- Exposure: bright scenes sit slightly high; night is very dark without moon.
- Clouds: small clouds at low cover look like round puffs; slight noise in
  thin cloud edges without TAA convergence; no cloud shadows.
- Rain streaks are subtle and do not stop under roofs; no splashes, no
  surface ripples, no wet-darkening on vegetation beyond a tint.
- Water has no caustics, no flow, no underwater fog when the camera dives.
- No audio (wind, rain, thunder are silent).
- Lightning is a light flash + sky flash; there is no bolt geometry.

## Tests

`tools/test_godot.sh` imports the project on first run (class cache), runs
`res://tests/run_tests.gd` headless, caps output (a runaway error loop once
filled the disk) and fails on any SCRIPT ERROR. 47 tests, all PASS locally
and in CI (`godot` job, Godot 4.5.2 Linux, SHA-512 verified download):

- settings: every preset applies values and engine state; manual change → Custom; persistence round trip
- world config: uint64 seed decimal round trip incl. 2^64−1, JSON has every `world.Config` field with the right types, UI-driven round trip (preset, seed text, gravity, sliders, style, fidelity, persistence) is lossless, share string reproduces the config, presets mirror `DefaultConfig`, validation, local saves
- terrain: vertex/index counts per LOD, top faces up and skirts outward, neighbour edges bit-identical, section codec, **collision height = mesh height** (Jolt ray casts at random points, < 1 cm), budgeted build + drop
- environment: sun direction at solstice/equinox/midnight, light state day/low sun/night/full vs new moon/overcast, `EnvSystem` light orientation + globals + particles, protocol payload round trip, driver controls (100× fast-forward, slow motion scales engine, pause, overrides)
- golden vectors: core `env_state.bin`, `chunk_data.bin` (TERRAIN + VEGETATION), `chunk_data_terrain_dry.bin` decode exactly
- tools: destruction emits hit collider + impulse and calls the interface, terrain brush emits periodic ± edits, grab lifts a light body and throws, grab force caps for 500 kg, push/place/remove signals, input actions incl. gamepad
- player: walk ≈1.6 m/s, run ≈5.5 m/s, jump apex = v²/2g, 25 cm step climbed, 1.2 m wall blocks, crouch, all four camera modes, swim hook
- physics (Jolt): box at rest stays at rest, 6-box stack stable for 10 s simulated and sleeps, 2 cm body at 400 m/s does not tunnel a 5 cm wall with CCD, crate lands on a streamed height field
- vegetation: section codec, LOD triangle counts + impostors, instancing, trunk ray hit → instance index, destroyed tree loses collision, core species table mapping (height/trunk rescale)
- sandbox: streams terrain/vegetation/props, terrain edit regenerates the chunk with the requested delta, destruction splits a crate into 8 debris, place/remove, save → change → load → reset round trip

UNVERIFIED: gamepad input on real hardware (bindings exist, not tried with a
pad); Windows/Linux rendering (CI runs headless only); MetalFX/FSR quality
judged only from screenshots, not in motion.

## Limitations (frank)

- No sim client yet: the sandbox's terrain, vegetation scatter, weather model
  and save files are local stand-ins, clearly labelled. The real game scene
  arrives with the client next wave.
- Building components are not rendered yet (materials and their API exist).
- Grass is client-side decoration from splat weights; it has no collision and
  is not persisted.
- Vegetation LOD switches at 32 m cell / 64 m chunk granularity with dithered
  fades; impostors have no normal/depth information.
- Tree collision is a single capsule per trunk; felled trees just disappear
  (no falling-tree physics yet).
- Precipitation ignores occluders; snow accumulation is a global cover value,
  not per-surface depth; wetness is global (plus the per-vertex wet bit).
- GDScript worker threads generate the sandbox terrain (the High radius,
  ~560 chunks plus vegetation scatter, streams in ~20 s with 3 jobs); fine
  for a test world, far too slow to be the real generator (the core does that).
- Ultra/Experimental exceed this laptop GPU; numbers on desktop GPUs are not
  measured.

## Licenses

No third-party assets: all textures, meshes and impostors are generated at
runtime (see `game/assets/LICENSES.md`).
