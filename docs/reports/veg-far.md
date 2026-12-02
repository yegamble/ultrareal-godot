# Vegetation realism, step 4: far trees, crown cores, forest interior, forest cost

Branch `feat/veg-far`, 2026-12-02. Status words: PASS / FAIL / BLOCKED /
UNVERIFIED; numbers only from executed runs. Targets: the owner's two
reference videos (Toni Macaroni's Godot forest showcase: haze-blue forested
slopes, dark green crowns; reference 2: lumpy dark broadleaf masses at a
meadow edge, a continuous canopy to the distance). Before = main `5a7eeb5`
(PR #43), captures `docs/screenshots/veg-crowns/`; after =
`docs/screenshots/veg-far/` (same cameras).

## 1. Result

| item | status |
|---|---|
| 1. Far trees green, rounded, matched to LOD1 at the switch, no grey, no ring | PASS (luma impostor / LOD1 0.83-1.22 per tree species, coverage 0.83-1.07, `lodcmp` §2); the land beyond the loaded terrain is still a flat plane (now crown-mottled) |
| 2. No lattice in the crown cores; outline broken by clumps | PASS for the lattice (metric 1.01-1.07 vs main 1.20-1.23); outline lobed, beech / alder still read oval-ish |
| 3. Forest interior: no bright white limbs, limbs shaded | PASS (capture forest_interior); foliage still lacy at High (half the LOD0 cards) |
| 4. Forest vegetation GPU cost at most the pre-#43 figure, no rise on the walk | PASS: forest 47.1 / 45.9 % of the frame vs main 48.6 / 48.7 % (pre-#43 47.3 %); walk 41.9 / 42.1 / 41.5 % vs main 42.3 / 45.7 / 42.9 % |
| First-start crash (signal 11 in mesh generation) | fixed by generating serially; cause inside the GDScript VM UNVERIFIED (§9) |
| Impostor bake cached | PASS: 1.2-1.9 s wall / 165-277 ms main-thread CPU -> 17-21 ms |

No protocol, core or save change; no new assets; no preset default changed.

## 2. Distant trees (item 1)

### Cause (measured, not assumed)

`devtools/veg_specimen.gd lodcmp` (new) draws every species' LOD1 and its
impostor at the same place, 180 m from the camera, one at a time, and
measures the mean colour and the pixel count of each (pixels that differ from
the empty scene). On main:

| | LOD1 (sRGB 0-255) | impostor | luma impostor / LOD1 |
|---|---|---|---|
| oak, side | 44.8 55.4 27.3 | 55.2 61.1 51.2 | 1.18 |
| spruce, side | 34.6 37.7 32.0 | 36.8 40.5 40.7 | 1.09 |
| oak, 35 degrees up | 33.3 46.4 8.4 | 51.3 57.8 44.6 | 1.41 |
| spruce, 35 degrees up | 17.0 21.3 10.0 | 29.9 33.1 29.4 | 1.69 |

The baked atlas itself was green (dumped with the new `atlas` view): the grey
came from how the impostor was *lit*, plus its geometry:

1. **Frosting.** The impostor material was the only foliage left with the
   old specular 0.4 / roughness 0.7 (PR #43 made the cards matte), and its
   two crossed quads had one flat normal tilted 45 degrees up: the sky's
   reflection washed every far crown blue-grey (blue channel 51 vs 27 on
   LOD1), worse the higher the camera (aerial: 1.4-1.7x too bright, grey).
2. **No crown shading.** Constant AO 0.85, no AO on direct light, no normal
   variation: none of the lit-shell / dark-interior shading of LOD1.
3. **Shards.** Two crossed vertical quads seen from 70 m up are two thin
   slivers each (the "pointed shards"), and from the side their edge-on halves
   thin every crown.
4. **Shrub cells mis-framed.** The bake put the variants side by side in
   square slots of the tree's height; shrubs are wider than tall, so each cell
   held a strip of a hedge.
5. Alpha / mip coverage was *not* the cause: at mip 3 the crowns keep their
   coverage (pixel counts impostor / LOD1 0.91-1.0 at 180 m).

### Fix

- **Camera-facing impostor with two elevation frames** (`foliage_inc`
  FOLIAGE_IMPOSTOR, `VegetationSpecies.bake_impostor`): one quad (2
  triangles, was 4) about the crown centre, turned to the camera in the
  vertex shader (`skip_vertex_transform`); its height is the crown's bounding
  box tilted to the view elevation. Each variant has two baked frames, side
  and 40 degrees up, mixed by the view elevation (per pixel, a stable dither
  picks one frame: one albedo and one normal fetch; temporal AA smooths it) (an elevation-only
  octahedral impostor: trees are near rotationally symmetric and the instance
  yaw is random, so azimuth frames buy nothing; the mirror is per instance).
  Atlas 12 x 8 cells: albedo 1536 x 1024 (128 px cells) and a half-resolution
  normal + crown-AO atlas (768 x 512). Texture memory 8.7 MB (one 1280^2
  atlas with mips) -> 8.4 + 2.1 MB.
- **Lit like the cards:** matte (roughness 0.8, specular 0.2), baked
  view-space normal per texel, baked crown AO with `AO_LIGHT_AFFECT` 0.6, the
  same canopy ambient occlusion of lower crowns in a stand, backlight.
- **Baked from LOD1** (what the impostor replaces at the switch), with a
  bake mode in the tree shader (albedo, or normal + AO; no wind, weather,
  canopy or cloud shadow) on duplicated materials, so the running game's trees
  are never touched. Framing per species: width = crown diameter, height = the
  LOD0 box of all variants, 6 % margin; every cell is cut out separately.
- Remaining brightness offset calibrated with `lodcmp` against a dark forest
  backdrop (in a forest the background of a crown is other crowns; against
  the sky temporal AA mixes the sky into LOD1's twigs): `albedo_gain` 1.4, x1.2
  more for conifers.
- **Horizon:** the land beyond the loaded terrain (a flat canopy-coloured
  plane) gets a crown-sized mottle (value noise in world metres, faded by
  screen footprint) so the far forest's texture continues into it; the ring
  wall at the far plane keeps the plain colour (the mottle streaked it).

### Measured after (lodcmp, final code)

`veg_specimen.gd lodcmp,lodcmp_hi` on the final code (dark backdrop; ratio
impostor / LOD1; "cover" = pixel count ratio):

| species | luma side | cover side | luma 35 deg | cover 35 deg |
|---|---|---|---|---|
| oak | 0.94 | 1.00 | 0.92 | 0.98 |
| spruce | 0.88 | 1.07 | 0.85 | 0.93 |
| birch | 0.98 | 1.01 | 0.83 | 0.88 |
| pine | 1.22 | 0.98 | 1.05 | 0.83 |
| beech | 1.04 | 0.99 | 0.86 | 0.90 |
| alder | 1.15 | 0.99 | 0.84 | 0.93 |
| tropical | 1.18 | 1.06 | 1.14 | 0.98 |
| hazel / juniper / willow / tropical shrub | 1.20 / 1.19 / 1.14 / 1.17 | 0.99-1.19 | 0.89 / 1.00 / 0.93 / 0.99 | 0.71-0.97 |
| palm | 1.22 | 1.66 | 0.97 | 0.81 |

Main for comparison: oak 1.18 / 1.41, spruce 1.09 / 1.69 (side / 35 deg),
all grey (blue channel ~2x LOD1's). One bug found with this view on the way:
choosing the frame per pixel (dither) without explicit gradients made the
implicit derivatives jump between atlas cells inside a pixel quad, so the GPU
took the smallest mip and crowns seen from above were full of holes (cover
0.38-0.68); now `textureGrad` with one frame's gradients.

## 3. Crown core lattice and oval crowns (item 2)

**Cause:** the crown core (the dark lathe hull inside every broadleaf crown)
was textured with the atlas's twig sprites tiled every 0.75 x 1.5 m by a
planar projection, alpha boosted x3.2. The sprites' transparent cell
margins repeat with the tiles, so the core had a regular grid of holes; the
second lookup at another scale covered most of one grid but left the
intersections: the pale dots and dashes in rows. The planar projection also
smeared the texture on the hull's sides.

**Fix:** core holes from noise: leaf-scale value noise plus rotated
clump-scale fbm with unrelated periods (5 m and 4 m), about 30 % open in
clumps, more open towards the core's outline (grazing view) so the hull's
facets dissolve into ragged clumps; projected in world metres along the
surface's dominant axis (no smears). Colour: the atlas's mean twig colour (a
uniform, computed once per atlas) shaded by leaf-sized cells (the noise's
cellular channel) at LOD0. The core's underside now has downward normals,
darker colour and no transmitted light (seen from below it was a lit sheet).
Metric: `VegCoverage.lattice_score` (mask autocorrelation at the old tile
period over that at unrelated shifts): main's pattern 1.20 / 1.23 (x / y
period), new 1.01 / 1.07; open fraction 0.70 (main) -> 0.30.

**Lobes:** broadleaf crowns and shrubs get 5-9 lobes on their envelope
(bumps from their own random stream; indented 14 % between them), so limbs,
shell cards, measured envelope and core follow an irregular outline. The LOD0
core is 12 x 7 (168 triangles, was 96) to follow them; LOD1 and shrubs keep
8 x 6.

**Found on the way:** the envelope's empty top-grid cells were set to the
crown *bottom* although the comment said "the crown top near them", so a
gap in the cards lit everything below it (the oak's crown centre scored AO
0.70 with the lobes). Empty cells now take their neighbours' highest
foliage; clumped crowns no longer sink cards in the crown's top cap.

## 4. Forest interior (item 3)

**Cause:** the birch bark style painted every bark tube white, limbs and
twigs included; limb AO was the crown depth of the limb's own position, so
limbs near the shell were fully lit; the core's underside faced up (its
normals) and transmitted light.

**Fix:** bark vertices carry their limb radius in UV2.y; birch is white only
on the stem and limbs thicker than ~6 cm, thinner ones get dark grey-brown
twig bark; every species' twigs under 5 cm are darker (x0.7); limbs take
0.6x the crown AO of their position; the core's underside (above).

## 5. Cost (item 4)

In-process A/B (`scenario_run.gd ... ab=noveg=-veg:1 ab_reps=4`, walk
viewpoints 40 / 140 / 260 m, forest 100 / 500 / 900 m), High, unattended
800x450 window (render 1600x900), main = 5a7eeb5 in its own worktree, one
process per build, runs alternated, each run started at 1-minute load < 5
(load 1.5-3.5 during the final runs). Vegetation share = 1 - frame without
vegetation / base frame, inside one process.

Final code (after the impostor gradient fix):

| scenario | branch | main 5a7eeb5 | pre-#43 (e573f46, veg-crowns report) |
|---|---|---|---|
| walk | 41.9, 42.1, 41.5 % (median 41.9) | 42.3, 45.7, 42.9 % (median 42.9) | 45.5 % |
| forest | 47.1, 45.9 % | 48.6, 48.7 % | 47.3 % |

Cost relative to the rest of the frame: walk 0.72 vs main 0.75 (-4 %),
forest 0.87 vs main 0.95 (-8 %; pre-#43 0.90). Walk: PASS (at or below main
in every pair). Forest: PASS (below main in every run and below the pre-#43
figure). Draw calls walk 3,362 vs 3,343, forest 2,975 vs 2,933; primitives
walk 3.11 vs 3.14 M, forest 3.25 vs 3.32 M. Impostor tier (walk, frame
without impostors / base): 0.985 vs main 0.992.

Earlier runs on intermediate code (kept for the record, not the verdict):
forest 46.4 / 45.5 / 46.9 / 45.9 / 44.1 / 46.4 % vs main 50.0 / 47.9 / 49.9 /
47.1 / 49.7 %; walk before the LOD1-core and fetch cuts 44.2 / 43.7 / 42.6 % vs
main 44.1 / 42.4 / 41.6 % (above main: that is what the cuts below fixed).
Forest tiers (intermediate): LOD1 0.834-0.851 vs main 0.883-0.885, impostors
0.974-0.982 vs 0.974-0.978, shadows 0.872 vs 0.878.

What brought the walk below main: the LOD1 core is 8 x 6 without the
leaf-cell fetch; the core's mean leaf colour is a uniform (no fetch); the core
uses two noise fetches; the impostor is one quad (2 triangles, was 4) with one
albedo and one normal fetch per pixel (frame chosen by a stable dither, was
two each).

Startup (headless, `VegetationLibrary.create_default`): cached 235-237 ms
(main 232-250 ms); first start after a generator change 1.62-1.64 s (was
0.83-0.95 s on threads; serial since the crash fix, §9). Impostor bake at load
(windowed): 1.20-1.87 s wall, 165-277 ms of main-thread CPU spread over its
frames; with the new cache (`user://cache/vegetation/imp_<key>.bin`, zstd,
next to the mesh cache) 17-21 ms. Texture memory (estimate): impostor atlases
8.4 + 2.1 MB with mips vs 8.7 MB on main.

## 6. Captures (`docs/screenshots/veg-far/`, High, same cameras as veg-crowns)

| file | camera | judgement against the references |
|---|---|---|
| aerial | veg_capture suburb:7 | the clearest change: the forest beyond the near ring is green rounded crowns matching the near ones, a continuous canopy with no grey shards and no visible ring; the land beyond the loaded terrain is still a flat (faintly mottled) band at the horizon, no haze or relief as in reference 1 |
| lod_transition | veg_capture forest:7 | far stands read as a green canopy; near crowns dark with lit clumps; some limbs still visible from above at High |
| forest_interior | veg_capture forest:7 | birch limbs no longer white arcs; crown undersides dark masses; foliage still lacy (half the LOD0 cards at High) and lighter than reference 1 |
| meadow | ground_capture suburb:7 | crowns darker and fuller than main, closer to reference 2's dark masses; mid-distance crowns are smooth dark shapes rather than distinct leaf clumps |
| lineup_summer | veg_specimen front | no lattice; outlines lumpier (oak, tropical); beech / alder still near-oval; small sky gaps through the cores |

## 7. Tests

New in `game/tests/test_vegetation.gd`:
`test_impostor_frames_cells_and_framing` (one quad, cells distinct and inside
the atlas, custom.w selects the variant's frames, the quad covers every
variant's LOD0, frame 1 is the tilted box, the impostor shader's matte card
constants), `test_core_holes_not_a_lattice` (VegCoverage.core_open mirrors the
shader; open fraction; lattice score below 1.1 and main's pattern above 1.15;
the shader contains the mirrored formula), `test_crown_outline_lobed`,
`test_birch_twigs_not_white`; `test_multimeshes_grouped_and_shadow_tiers`
checks the impostor instances' origin (crown centre) and unrotated basis.
The impostor-vs-LOD1 colour comparison needs a GPU bake (none headless): it
is `veg_specimen.gd lodcmp`, run windowed, numbers in §2.

`tools/test_godot.sh` (headless; it now logs to a temporary file, §9):
28 vegetation tests passed (incl. `test_generation_serial_repeatable`,
`test_impostor_cache_round_trip`); full run in §9.

## 8. Honest view against the references

Closer than main on every point the owner listed, not at either reference:

- Distance: the forest now continues as green crowns to the end of the
  loaded land, but the world then ends in a flat plane with no aerial
  perspective; reference 1's haze-blue forested slopes need distant relief and
  stronger haze (follow-up in TASKS).
- Crowns: reference 2's crowns are clusters of lit leaf clumps with deep
  shadow between them; ours are a dark core with fewer lit cards on it. The
  lobes help the outline; beech and alder still read as ovals, and the cores
  read as noise rather than leaves from 20-60 m.
- Interior: darker and no white sticks, but lacier and lighter than
  reference 1's interior (High draws half of the LOD0 cards).

## 9. Not verified / notes

- **First-start crash (signal 11).** Generating the meshes on several
  threads crashed now and then inside the GDScript VM, always at
  `VegetationMeshGen.shape_ratio` (a pure function): windowed on the
  WorkerThreadPool (2 of ~8 cold starts on this branch), headless on dedicated
  threads (1 of 11 cold starts at load 14-48). Not reproduced on main headless
  (0 of 20, load ~4) nor in a windowed stress (pool generation while the
  renderer compiled fresh pipelines, 4 rounds). A worker-stack overflow was
  ruled out (dedicated threads crashed too; the generator leaves 200-400
  GDScript frames of headroom on a pool worker). Every job builds its own data,
  so the cause is inside the engine's GDScript execution under concurrency:
  UNVERIFIED. Fix: serial generation on the calling thread (0 of 23 cold
  starts), +0.7 s once per generator change; regression test regenerates
  repeatedly with the pool saturated. Other worker jobs that run GDScript
  (chunk builds) were not changed.
- **Automated runs and the player's user data.** Godot's file log went to
  `~/Library/Application Support/Godot/app_userdata/Ultrareal/logs` on every
  run, including `tools/test_godot.sh`; three of those files are from this
  branch's first runs (left in place). The tools now pass `--log-file` and
  `test_godot.sh` sets a temporary `ULTRAREAL_SAVE_ROOT`; AGENTS.md has the
  rule. Checked: a test run with a fresh scratch HOME leaves only the empty
  `app_userdata/Ultrareal` directory Godot creates at start. Windowed runs
  still write the shader cache to `user://` unless HOME is redirected (all of
  this branch's windowed runs used a scratch HOME).
- Only High was measured; Low / Medium / Ultra GPU cost UNVERIFIED. Desktop
  GPUs, Windows / Linux UNVERIFIED.
- The impostor colour match is measured windowed only (`lodcmp`); headless
  tests check the framing, cells, shading constants and cache, not the bake.
