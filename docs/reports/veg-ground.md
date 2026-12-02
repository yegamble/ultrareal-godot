# Vegetation step 2: the ground, the meadow and the light under trees

Branch `feat/veg-ground`, 2026-12-02. Status words: PASS / FAIL / BLOCKED /
UNVERIFIED; numbers only from executed runs. Visual targets: Toni Macaroni,
"Realistic forest environment showcase in Godot (V2)" (knee-high meadow with
flowers, dark green forest interior, tree-carpeted slopes) and a second
reference from the owner (one continuous bright, slightly yellow-green meadow
to the distance, flowers in drifts, deep shadow at the forest edge, sunny
saturated greens).

## 1. Result

- **Look: the ground is no longer the weakest thing in the picture; not at
  the reference.** Natural grass ground is now continuous knee-high meadow
  from scanned grass clumps with daisy and yellow-flower drifts, matching
  turf colour beyond the cards; mown lawn strips are short turf; under a
  stand the floor is leaf / needle litter with ferns and herbs, darker, and
  trunks and lower crowns lose the open-sky ambient; the land beyond the
  loaded range is canopy-green instead of olive. Dry season and snow work.
  What still falls short against both references: §5.
- **Cost: no measurable change of the High walk frame.** In-process A/B on a
  quiet machine (two interleaved pairs, load 1.5-3.4): ground (grass +
  terrain) 9.2 / 10.0 ms on main vs 10.3 / 9.5 ms on this branch (mean 9.6
  vs 9.9 ms), whole frame 70.0 / 71.3 vs 68.4 / 70.0 ms; walk benchmark 17.9* /
  14.5 FPS on main vs 13.3 / 14.8 FPS (first pair noisy, see §3); draw calls
  ~2,320 both; primitives +1 %. A first version cost more (ground 12.8-14.1 %
  of the frame); scanned terrain detail was limited to 55 m, the turf normal
  map dropped and grass thinned (0.36 -> 0.4 m spacing, thinning from 18 %
  of the radius) before the final measurement.
- No protocol, core or save change (`core/veg` goldens untouched); no
  preset default changed; same seed, same world (the raster and the grass
  scatter are pure functions of the core's data and the seed).

## 2. What changed

### Assets (CC0, `tools/veg_textures/build_ground.py`, 6.0 MiB)

Same pipeline as step 1 (and it imports its helpers): source URLs + SHA-256
pinned in the script, crops and composites in numpy, DXT DDS with an explicit
mip chain (coverage-preserving alpha mips for the cards), rebuilt byte for
byte (checked: every file identical on a second build). Licence checked on
each source page (Poly Haven: "CC0 1.0 Universal - public domain
dedication"; ambientCG: "CC0 license"); recorded per file in
`game/assets/LICENSES.md`. Raw downloads (~130 MB) stayed in the scratch
directory and were deleted after the build.

| file | from | size |
|---|---|---|
| `ground_cover_albedo.dds`, `ground_cover_dry_albedo.dds` (DXT5, 1024 x 1024, 8 cells of 512 x 256 = 1.3 m x 0.65 m each) | cells 0-3: four rendered grass clumps of Poly Haven *Grass Medium 01* (its own dry diffuse for the dry atlas); 4: clump + ox-eye daisies (ambientCG *FlowerSet001* heads on drawn stems, foreshortened); 5: clump + dandelion / celandine heads (Poly Haven *Dandelion 01*, *Celandine 01*); 6: wood-sorrel trefoils on petioles + celandine (Poly Haven *Shrub Sorrel 01*); 7: a fern of 11 fronds (Poly Haven *Fern 02*). Dry atlas: herbs, ferns and flowers browned | 1.33 + 1.33 MiB |
| `meadow_ground_albedo.dds` | ambientCG *Grass004*, 1.4 m tile (albedo only: its normal map was dropped for GPU cost, the cards carry the relief) | 0.67 MiB |
| `leaf_litter_{albedo,normal}.dds` | Poly Haven *Forest Leaves 02*, 3 m tile | 0.67 + 0.67 MiB |
| `needle_litter_{albedo,normal}.dds` | Poly Haven *Forest Leaves 04*, 1.5 m tile | 0.67 + 0.67 MiB |
| `ground.json` | cell boxes / heights / coverage / mean colours, the common card outline (hexagon), tile sizes and mean colours | 3 KiB |

Not used (looked at): Poly Haven *Grass Medium 02* (single blades; the
rendered clumps of 01 read better as cards), *Sparse Grass* and ambientCG
*Grass001* (darker turf), dandelion / celandine leaves (their atlases' UV
padding is opaque and merges with the leaves), a grass normal atlas (cards
lean up and need no relief; dropped: one fetch and 0.67 MiB less).

### Canopy raster (`game/vegetation/canopy_map.gd`, new)

Built on the client per 64 m chunk from the VEGETATION instances the core
already sends (no protocol, core or save change): every tree taller than
4.5 m splats a soft crown disc (0.85 x its species' crown radius x scale, full
inside r - 2 m, none beyond r + 2 m) into a 16 x 16 raster (4 m cells);
overlaps combine as 1 - prod(1 - c); further channels hold the conifer
share, the stand cover (the cover averaged over ~12 m: a lone yard or street
tree is no stand, so it shades but makes no forest floor) and "settled"
(share of roads, sidewalks and lawns within ~10 m, from the chunk's TERRAIN
aux: wooded yards in a settlement keep grass). Deterministic (pure function of the instance list and the species
table; test). Rasterised on WorkerThreadPool; written into one 1024 x 1024
RGBA8 texture that wraps every 4096 m of world space (texel = world position
mod 4096 m, like `ur_origin`), so no copies when the origin moves; uploaded
at most once per frame. Exposed as the shader globals `ur_canopy` /
`ur_canopy_on` (`materials/canopy_inc.gdshaderinc`). Destroyed trees
(`VegetationSystem.instance_destroyed`) re-rasterise their chunk. 4 MiB of
texture memory.

Uses:
- terrain: forest floor vs meadow ground; under-canopy ambient occlusion
  (`AO *= 1 - 0.62 cover`: the sky dome is mostly hidden under a closed
  canopy; direct sun stays the shadow map's job); beyond 90-260 m forested
  ground takes the canopy colour ("forest carpet") so the ground between
  distant impostors reads as forest, not grass;
- grass field: what grows where (CPU, `CanopyMap.cover_at`);
- grass cards, trunks and the lower crowns of trees: the same ambient
  occlusion (two additive lines in the tree variant of
  `foliage_inc.gdshaderinc`, fading out with height in the tree);
- the horizon ground beyond the loaded land (`SimWorld`): its colour is the
  far meadow colour mixed with the forest carpet by the loaded land's mean
  tree cover (was a fixed olive).

### Terrain (`materials/terrain.gdshader`)

Near the camera (within 55 m, fading from 25 m) grass ground samples the
scanned turf (albedo), forest floor the leaf litter under broadleaf and the
needle litter under conifer canopy (both only in mixed stands, with their
normal maps); beyond, the textures' mean colours (from `ground.json`). The procedural
macro variation, seasons, wetness, puddles and snow are kept. Low-moisture
"soil" on gentle slopes is now thin, drier grass instead of beige bare earth
(bare soil stays on slopes); under a canopy soil, sand and moderately steep
rock are covered by litter. The grass ground's tint is derived from the
grass cards: tint = mean card colour as drawn / mean turf colour (linear), so
the meadow continues in the same hue and brightness where the cards end
(test).

Found on the way: textures sampled inside non-uniform branches with implicit
derivatives got wrong (very blurred) mips on Metal; the scanned textures are
sampled with an explicit LOD computed in uniform control flow (a footprint
between the two screen axes, close to anisotropic sharpness). The canopy
global sampler does not take a repeat hint, so the shader wraps with
`fract`.

### Ground cover (`grass_field.gd`, `ground_cover.gd` new, grass variant of `foliage_inc.gdshaderinc`)

- One card mesh for every atlas cell: two crossed cards drawn as the hexagon
  that encloses the opaque texels of all cells (8 triangles, 0.57 of the cell
  rectangle); the shader maps the card UVs into the instance's cell
  (`INSTANCE_CUSTOM.w = cell + 1 + rank`). Normals 80 % up on both faces, so
  blade tops shade like the ground and do not catch the sky; specular 0.25.
  No shadows cast; alpha scissor with the coverage-preserving mips (the old
  `alpha * (1 + mip)` hack is gone).
- What grows where (`GroundCover.pick`, tested): mown lawns get short, even
  turf (cards 22-30 % height, 35-50 % width; 3 % daisies); natural grass
  ground knee-high meadow clumps, flowers and herbs in seeded drifts (a 14 m
  value-noise field: ~4x the mean share inside drifts, 1/4 outside; ~5 %
  overall) and ferns at the forest fringe; under a canopy grass thins and
  ferns and herbs grow where light reaches, closed canopy is mostly bare
  litter. Low-moisture ground grows thinner grass. Roads and sidewalks
  nothing.
- Density: tiles are scattered at the band of their nearest point (relative
  density 1 / 0.55 / 0.3) and rebuilt when the band changes (a tile keeps
  drawing until its replacement is committed: no holes); within a tile the
  shader thins instances continuously with distance by their rank and grows
  the survivors (up to 1.6x), so far clumps are fewer but larger and there are
  no band edges. Density and radius per preset come from the existing
  `veg_density` / `grass_radius` settings (no preset default changed).
- Seasons: the dry atlas is blended in by `ur_grass_dry` (patchy), snow and
  wind as before.
- The core's ground plants (meadow grass, fern, reed species) draw the same
  card mesh and material (auto-picked grass / flower cell), replacing the
  painted tuft (`SimWorld._register_species`).

### Grade (`env/env_system.gd`)

Saturation 1.05 -> 1.12, fog aerial perspective 0.85 -> 0.7 (mid-distance
forest takes less of the sky's blue). Fog density, fog colour, overcast and
weather lighting (PR #35) untouched.

## 3. GPU cost

Method: `scenario_run.gd` in-process A/B on the neighbourhood walk at High
(fixed viewpoints 40 / 90 / 140 / 200 / 260 m, 4 rounds, configurations
interleaved), one process per build, builds alternated; "before" = main at
`115c301` (the window rule of #42; ground identical to `158cb4a`). Run per
the AGENTS.md unattended rules (small unfocusable corner window, render size
1600x900). Ratio = frame with the item hidden / base frame, median over
segments. Ground = grass field + terrain hidden together.

| build | run (EST, load) | base frame | no grass | no terrain | no ground | no vegetation | ground ms | draw calls (median) | primitives (median) |
|---|---|---|---|---|---|---|---|---|---|
| main | 05:04 (3.4) | 69.96 ms | 0.915 | 0.882 | 0.868 | 0.493 | 9.2 | 2,270 | 3.65 M |
| branch | 05:11 (2.7) | 68.38 ms | 0.880 | 0.906 | 0.850 | 0.510 | 10.3 | 2,266 | 3.68 M |
| main | 05:18 (2.3) | 71.25 ms | 0.916 | 0.901 | 0.860 | 0.508 | 10.0 | 2,270 | 3.65 M |
| branch | 05:25 (1.5) | 69.98 ms | 0.923 | 0.906 | 0.864 | 0.520 | 9.5 | 2,266 | 3.68 M |

(ground ms = base x (1 - no-ground ratio).) Reading: ground costs about
the same (mean 9.6 ms on main, 9.9 ms on the branch: +0.3 ms, inside the
+-0.4 ms spread between rounds of one build), the grass field a little more and
the terrain a little less than before; the whole frame was 1.3-1.6 ms
*lower* on the branch in both pairs, which is inside the noise. Earlier runs
on a loaded machine (load 14-25, another agent's GPU work): main 0.893 /
0.874 / 0.868; branch before the cost cuts 0.940 / 0.904 / 0.872, after
0.926 / 0.901 / 0.859; two further runs at load 100-217 produced no data.
**"Not more expensive than main": PASS within the noise on the walk
viewpoints** (ground +0.3 ms, whole frame -1.3 to -1.6 ms, both inside the
run-to-run spread).

Walk benchmark (`tools/bench.sh neighbourhood_walk high --repeat=1`, IPC,
alternated, load 2.1-2.8, none contended):

| build | FPS | frame avg / p50 / p95 / p99 ms | draw phase avg | draw calls avg | primitives avg | texture memory |
|---|---|---|---|---|---|---|
| main | 17.9* | 55.8 / 34.5 / 194.7 / 437.5 | 52.5 ms | 2,324 | 3.81 M | 228.5 MB |
| branch | 13.3 | 75.4 / 73.8 / 101.6 / 114.1 | 68.1 ms | 2,323 | 3.79 M | 238.6 MB |
| branch | 14.8 | 67.5 / 69.9 / 95.2 / 109.3 | 61.2 ms | 2,374 | 3.86 M | 238.6 MB |
| main | 14.5 | 69.1 / 68.5 / 85.0 / 90.8 | 62.2 ms | 2,320 | 3.75 M | 228.5 MB |

\* bimodal: p50 34.5 ms with p95 195 ms / p99 438 ms (no other main run
and no A/B segment came near 35 ms; probably a GPU clock state). The
second pair is the clean one: 14.8 vs 14.5 FPS. The first branch run also
had a slow start (18.5 s startup vs 3.3-7.3 s; CPU phases 1.5x on every
system, not only ours); recorded, not explained.

Texture memory: +10.1 MB in the game's monitor = the ground assets (6.0 MiB
of DXT on the GPU: cover atlases 2 x 1.33, turf 0.67, litters 4 x 0.67) +
the canopy raster (4 MiB RGBA8, 1024 x 1024). Loading: the asset test loads all of
them in 5-16 ms (headless).

Per preset nothing new is switched: the ground cover uses the existing
`grass_radius` / `veg_density` (Low 25 m / 0.4, Medium 40 m / 0.7, High 55 m /
1.0, Ultra 70 m / 1.0); the terrain's scanned detail and the canopy raster are
the same at every preset. Only High was measured (Low / Medium / Ultra:
UNVERIFIED; their instance counts are in §4).

## 4. Ground-cover instances per preset (headless counts)

`ground_capture.gd --headless` (no image; prints the tile set's instances per
density band at each shot's camera), suburb seed 7, after the camera settled.
"Scattered" are the MultiMesh instances; "drawn" the ones the shader keeps at
that camera (expected from rank and distance; the others are degenerate).

| preset (radius, density) | meadow view: scattered per band (0 / 1 / 2) | drawn per band | lawn view: scattered | drawn |
|---|---|---|---|---|
| Low (25 m, 0.4) | 4,190 / 882 / 313 | 2,286 / 322 / 200 | 1,410 / 778 / 231 | 690 / 297 / 137 |
| Medium (40 m, 0.7) | 12,373 / 2,611 / 1,465 | 8,158 / 1,025 / 951 | 6,135 / 2,461 / 635 | 3,480 / 1,024 / 404 |
| High (55 m, 1.0) | 27,026 / 5,215 / 4,015 | 18,724 / 2,305 / 2,509 | 18,716 / 2,126 / 3,237 | 11,699 / 874 / 2,069 |
| Ultra (70 m, 1.0) | 36,231 / 8,767 / 4,428 | 26,423 / 4,080 / 2,850 | 21,886 / 5,756 / 3,856 | 15,130 / 2,620 / 2,472 |

Counts were taken with spacing 0.36 m (before the last cost cut). Final
code, High, from the windowed capture run (same cameras): meadow view
23,162 / 3,687 / 3,584 scattered, 15,347 / 1,663 / 2,255 drawn; lawn view
14,352 / 1,608 / 2,653 scattered, 8,549 / 666 / 1,695 drawn; forest floor
8,955 / 2,484 / 2,708 scattered, 5,967 / 1,316 / 1,762 drawn. Before this
branch a High tile set held one clump per 0.42 m sample where the grass
weight allowed (0.67 m in far tiles); the old build reports 0 instances when
headless, so its exact count is not given (UNVERIFIED). Draw calls at the
capture cameras (whole frame, High): meadow 1,775, lawn 2,461, forest floor
2,935, aerial 3,333.

## 5. Captures

`docs/screenshots/veg-ground/<shot>_{before,after}.jpg` (1024 x 576), from
`game/devtools/ground_capture.gd` (High, 1600x900 render, 10:30 on day 172,
clear; snow: day 20, 15 cm snow override). Cameras depend only on the seed,
the terrain and the core's plant list: `forest_floor`, `horizon` in
`forest:7`, the rest in `suburb:7` (the forest world has no 10 m gap between
trees, so the meadow and forest-edge views are in the suburb's open
ground). Before = `158cb4a` (the ground code is unchanged on main up to
`115c301`), after = this branch's final code.

| shot | before | after | judgement against the references |
|---|---|---|---|
| meadow (eye level) | beige ground, sparse dark painted tufts | continuous knee-high scanned grass, daisy / yellow-flower drifts, tree shadows on the grass | the closest to the references: reads as a meadow; the grass is a little sparse and yellow at its blade bases next to ref 2's lush even surface |
| lawn (neighbourhood) | painted tufts on flat green | mown strip: short turf on the scanned lawn texture; yards (natural ground) grassed | better; the mown strip's short cards read as scattered tufts, not a dense sward, from 1.6 m |
| forest floor (forest, eye level) | flat beige soil, sky-lit | needle / leaf litter, ferns and herbs, darker under the canopy, trunks less sky-lit | better; still lighter and less green than the reference interior (no moss layer, the trees' own crowns are light) |
| forest edge | beige soil with tufts at the edge | meadow running into the stand, ferns at the fringe | good; a bare sandy path patch remains (core sand weight) |
| aerial | lawns and beige soil between trees | grassed yards; ground between crowns darker | modest change from above |
| horizon (35 m up) | forest ends in an olive plane | horizon land canopy-green, far forest ground canopy-coloured | better; the land beyond 896 m is still a flat plane (no data beyond the loaded terrain), no distant relief as in both references |
| snow | grey tufts | snow-covered grass cards and ground | plausible |

A dry-season view (day 330) was also captured to check the dry atlas (straw
coloured meadow); not committed (14-image cap).

Honest assessment: the meadow now carries both references' main idea
(continuous grass with flowers in drifts, far ground matching the near
cards). Still short of them: (1) the forest interior is not the dark green
of reference 1: our crowns are light and see-through (the crowns agent's
work) and there is no moss / understory layer beyond ferns; (2) no distant
relief and haze-blue hills: the world beyond the loaded terrain is a plane;
(3) grass density at 30-55 m is visibly thinner than in either reference
(budget: §3); (4) clumps are photo sprites on crossed cards, convincing
from eye level and at a distance but flat-looking when the camera is
directly above them.

## 6. Tests

New `game/tests/test_ground.gd`: asset manifest, licences, mips, size budget
(`test_ground_assets_manifest_and_licences`); card mesh tight and leaning up;
canopy raster deterministic for a seed and sensitive to it; trees only,
broadleaf / conifer share, destroyed trees; the CanopyMap node streams,
wraps negative chunks, re-rasterises on destruction and clears on drop;
lawn vs meadow vs forest selection (density, heights, flower share, ferns
under canopy); flowers in drifts; far meadow colour = grass cards; density
bands fall with distance and every tile band holds the wanted density;
seasons (dry atlas straw-coloured, snow, wind still in the shaders); horizon
land follows tree cover. `test_grass.gd`: scatter uses atlas cells, closed
canopy turns meadow into sparse fern / herb undergrowth, band changes keep
tiles drawn until replaced (plus the existing worker / determinism / clear
tests, adapted: the grass field no longer needs a species). One assertion in
`test_vegetation.gd` changed: the licence check accepted DDS files only under
`assets/vegetation/`; it now also accepts `assets/ground/` (LICENSES.md lists
both).

`tools/test.sh` locally on the final code (merged with main `115c301`): all
checks passed, Godot 235 passed, 0 failed, 0 skipped.

## 7. Not verified

- Low / Medium / Ultra GPU cost (only High measured; their grass counts are
  in §4).
- The forest scenario (`scenario=forest`): not measured; it has the most
  canopy and litter pixels.
- GPU numbers on an idle GPU (the desktop shares it) and the cause of the
  bimodal first main walk run and the slow first branch run.
- Grass counts of the old build (headless reports 0).
- Desktop GPUs, Windows, Linux rendering; the explicit-LOD terrain path on
  non-Metal drivers (written for the Metal derivative issue, should be
  neutral elsewhere).
