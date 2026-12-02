# Vegetation realism, step 1: scanned foliage and bark on the procedural skeletons, and cheaper trees

Branch `feat/veg-realism-1`, 2026-12-01/02. Status words as elsewhere: PASS /
FAIL / BLOCKED / UNVERIFIED; numbers only from executed runs. The machine was
shared with another agent running Go and headless Godot tests the whole time
(1-minute load 3-42); GPU numbers are therefore given as interleaved ratios,
and their spread is stated.

## 1. Result

- **Look: much better, not at the reference yet.** Conifer branches are no
  longer 6 m streaky planks but scanned fir sprigs, pine tufts and branch
  sprays at real size; broadleaf leaves are real-size scanned oak / birch
  leaves (8.5-12.5 cm and 4-6 cm) on composited sprays; trunks carry scanned
  bark with UVs in metres; bark colour is no longer a grey linear-as-sRGB
  value. Honest gaps against the reference (Toni Macaroni, "Realistic forest
  environment showcase in Godot (V2)"): crowns are still sparser and more
  "layered" than real trees (oak and pine especially), spruces are narrow and
  show their limbs from above, birch bark is procedural, and the scene around
  the trees (meadow, forest floor, under-canopy light, haze) is untouched and
  is now the most visible difference (§6).
- **Cost: vegetation costs less GPU time than before at High** on the walk
  (§4): its share of the frame went from a median 54 % (7 runs) to 49 %
  (5 runs), every interleaved before/after pair was cheaper after, and
  relative to the rest of the frame vegetation now costs ~0.85x of before
  (~0.7x in milliseconds); walk benchmark 14.0 / 15.6 -> 19.3 / 17.3 FPS;
  draw calls 4,450 -> 2,340. Measured on a heavily shared machine; the forest
  scenario: §4.
- No protocol, core or save change; `core/veg` untouched (its goldens are
  untouched); no preset default changed; no setting's look lowered.

## 2. What changed

### Assets (CC0, derived offline, `tools/veg_textures/build.py`)

The tool downloads the sources (URL + SHA-256 pinned in the script), cuts and
composites them, and writes DXT-compressed DDS files with a full mip chain
that Godot loads directly (`ResourceFormatDDS` keeps the mip chain; no
importer, so the custom mips survive). It is deterministic: rebuilding gave
byte-identical files for the atlases whose recipe did not change.

| file(s) | from | size |
|---|---|---|
| `spruce_fronds_{albedo,normal}.dds` | 4 fir sprigs cut from Poly Haven *Fir Tree 01* twig maps; composited into a 1.95 m branch and two 0.66-0.79 m fronds | 1.33 + 0.67 MiB |
| `pine_tufts_{albedo,normal}.dds` | 2 pine sprigs from Poly Haven *Pine Tree 01* twig maps (dry orange needles pulled to grey-green); a 1.96 m branch and two 0.80-0.83 m shoot ends | 1.33 + 0.67 MiB |
| `oak_leaves_{albedo,normal}.dds` | 6 scanned oak leaves, ambientCG *LeafSet016*; a 1.71 m branch (~150 leaves) and two 0.80-0.84 m sprays, leaves 8.5-12.5 cm | 1.33 + 0.67 MiB |
| `birch_leaves_{albedo,normal}.dds` | 9 scanned leaves, ambientCG *LeafSet024*; a 1.63 m pendulous branch and two 0.57-0.72 m sprays, leaves 4-6 cm (also hazel) | 1.33 + 0.67 MiB |
| `oak_bark_{albedo,normal}.dds` | Poly Haven *Jolcham Oak Bark 01*, 512 x 1024 = 1 m x 2 m | 0.33 + 0.33 MiB |
| `pine_bark_{albedo,normal}.dds` | Poly Haven *Pine Bark*, 1024 x 1024 = 2 m x 2 m | 0.67 + 0.67 MiB |
| `atlases.json` | sprite cells, stem base, physical length, hexagonal card outline (UV + metres), coverage | 34 KiB |

Total **10.0 MiB** added (target < 35 MiB). Licences verified on each source
page (Poly Haven: "CC0 1.0 Universal - public domain dedication"; ambientCG:
"CC0 license"); recorded per file in `game/assets/LICENSES.md`. Raw downloads
(~90 MB) stayed in the scratch directory and were deleted.

Atlas layout: one portrait cell (512 x 1024) holds a whole branch sprite,
two square cells hold twig sprites. **Coverage-preserving alpha mips**: at
every mip level the alpha of each cell is scaled so the fraction of texels
above the shader's 0.5 scissor threshold equals the full-size level
(measured: spruce 0.1046 at mips 0-2, oak 0.1611, pine 0.1430, birch 0.1076);
colour is bled into transparent texels (push-pull) so filtering keeps leaf
colour at the edges. This replaces the old `alpha * (1 + mip * 0.35)` shader
hack for trees (grass keeps it; its painted texture is unchanged).
**Card outlines**: each sprite gets a convex hexagon enclosing its opaque
texels; cards are drawn as that hexagon (4 triangles) instead of the cell's
rectangle, 26-60 % of the cell area.

### Tree construction (`game/vegetation/vegetation_mesh_gen.gd`)

A skeleton (trunk, limbs, attachment points of foliage cards) is built once
per form and seed; LOD0 and LOD1 are built from the same skeleton, so they
share their shape. Forms (`VegetationMeshGen.form`): oak, birch, spruce, pine
(new: pine is no longer the spruce mesh), hazel. Meshes are generated at the
core species' nominal heights (oak 22 m, spruce 30 m, birch 18 m, pine 24 m,
was 13 / 16 m), so a nominal instance draws its leaves at real size.

- Conifers: spruce whorls every 0.9 m of drooping limbs with upturned tips;
  per limb, branch cards (1.5-2.1 m, rolled about the limb) plus fronds
  (0.6-0.85 m) hanging below the limb and one at the tip. Pine: a clear bole
  to 56 % of the height, a rounded crown of upward-curving limbs with side
  shoots, a branch card per limb and needle tufts (0.8-1.1 m) crowded at
  the shoot ends. Visible branch wood on both (3-4 sided limbs).
- Broadleaf: trunk, 12 (oak) / 18 (birch) primaries spiralling at the golden
  angle, secondaries along them; whole-branch spray cards (1.9-2.7 m oak,
  1.5-2.1 m birch, each with a crossing second card turned 75 degrees so a
  branch reads from the side), twig sprays (0.8-1.05 m oak, 0.6-0.8 m birch)
  scattered around twig points to form clumps, facing mostly up and rolled
  about the twig; birch twigs hang. Bark-textured limbs everywhere.
- The task asked for "many small sprig cards (roughly 0.4-0.9 m)". Twig cards
  are in that range; **branch cards are larger (up to 2.7 m)**, but every
  leaf and needle in them is at real size. Reason: with only 0.4-0.9 m cards a
  30 m spruce needed ~2,500 cards (10k triangles) to look full, and the forest
  draws ~1,500 trees within the 60 m LOD0 range (specimen images in §5 were
  hopelessly sparse with real-size small cards only).
- Card normals: crown-ellipsoid normal blended 70/30 (60/40 conifers) with the
  card normal (as before), now plus the scanned normal map (depth 0.7);
  tangents are written for cards and bark. Baked crown AO in vertex alpha.
  Translucency: `BACKLIGHT` tinted per species (yellow-green, weaker on
  conifers).
- Bark UVs in metres: U runs around the tube in a whole number of tiles
  (`round(2 pi r / tile)`, at least one), V is metres along the tube; the
  shader divides by the tile size from `atlases.json`. Parallel-transported
  ring frames (no twist).
- LOD1: every 2nd branch card grown 1.2-1.45x and every 3rd-4th twig card
  grown 1.6-1.7x about their centres (the crown keeps its size), main limbs
  only (conifers: no limbs).

Triangles per LOD (`test_mesh_budgets_per_lod` pins these budgets):

| species | LOD0 before | LOD0 after | LOD1 before | LOD1 after | shadow hull |
|---|---|---|---|---|---|
| oak (also beech, alder, tropical broadleaf, palm) | 1,128 | 4,500 | 294 | 1,080 | 104 |
| spruce | 712 | 4,724 | 130 | 992 | 104 |
| pine | (spruce mesh) | 3,340 | (130) | 544 | 104 |
| birch | 1,128 | 3,240 | 294 | 820 | 104 |
| hazel (also juniper, willow, tropical shrub) | 212 | 624 | 84 | 204 | 96 |
| impostor | 4 | 4 | | | |

More triangles per tree; but per pixel far less alpha-tested area (before, an
oak at 22 m carried ~1,900 m2 of 1.5 m x 1.5 m cards drawn as full
rectangles, ~17x its silhouette; now ~550 m2 of hexagons at LOD0, ~400 m2 at
LOD1), one surface instead of two, and no foliage in the shadow passes beyond
the LOD1 mesh near the camera.

### Shading (`game/materials/foliage*.gdshader`)

- **One surface, one material per tree**: bark and foliage are one mesh
  surface; `UV2.x` selects the part per vertex. One draw per pass instead of
  two.
- **One shader variant per part**: `foliage.gdshader` (trees), `
  foliage_impostor.gdshader`, `foliage_grass.gdshader`, sharing
  `foliage_inc.gdshaderinc` with `#define`s. The old single shader branched on
  a `part` uniform, so every tree pixel paid for the registers of the grass and
  impostor code. Measured as the largest single saving (the vegetation share
  of the walk frame went from 53 % to ~47 % with only this change; same
  session, A/B). Wind: `inverse(mat3(MODEL_MATRIX))` per vertex replaced by
  transpose / scale squared (instances are yaw x uniform scale).
- **Colour handling**: the hypothesis from the research was right and is now
  fixed. Colours were set as `Vector3` on `source_color` uniforms, which the
  engine passes through as linear: bark "(0.24, 0.20, 0.16)" rendered like
  sRGB (135, 124, 110), the light grey-violet trunks of `sim-forest.jpg`.
  Uniform colours are now `Color` (converted sRGB -> linear by the engine).
  Tree colours now come from the scans (sRGB textures, `source_color`), with
  per-species sRGB tint multipliers. Grass keeps its old look exactly: its
  values were converted with `linear_to_srgb()` so they mean the same
  colour, now stated as sRGB.
- Birch bark is procedural on the oak bark's normal map: chalky white
  (0.47, sRGB) with dark horizontal lenticels and patches, dark fissured foot
  below ~2 m.
- Seasons: deciduous cards drop out **per spray** (`v_rnd` vs `ur_leaf`), the
  autumn tint varies per spray and tree; the per-pixel noise lookup in the
  alpha path is gone (cheaper depth prepass). Snow and wetness unchanged.
  Conifers stay green.

### Draw structure and shadows (`game/vegetation/vegetation_system.gd`)

- **Fewer MultiMeshes**: core species that share a generated mesh (oak, beech,
  alder, tropical broadleaf, palm on the oak mesh; four shrubs on the hazel
  mesh) share one MultiMesh per cell and tier (`VegetationSpecies.group`; the
  per-species size factor is in each instance transform). Walk at High: 4,330
  -> ~3,450 MultiMesh instances incl. the new shadow tiers below; draw calls
  4,450 -> 2,340 average (walk benchmark).
- **Shadows**: the drawn LOD0 and LOD1 instances cast none. Trees in the LOD0
  range (< 60 m at High) cast from a second, shadows-only instance of their
  cell's LOD1 MultiMesh (same crown, dappled, ~1/4 of the triangles);
  trees in the LOD1 range (60-200 m) cast from an opaque 96-104 triangle crown
  hull (`VegetationSpecies.shadow_proxy`, `materials/shadow_proxy.gdshader`, no
  alpha test, no wind). Impostors cast none (as before). The vegetation
  shadow distance is therefore the LOD1 range (200 m at High), below the sun's
  300 m. Near trees stay grounded: §5 (comparison of LOD0 self-shadows and
  LOD1 shadows near; LOD0 self-shadowing would cost +5 % of the frame).
- Impostor: rebaked from the new LOD0 at startup (once per mesh group, was
  once per species id); seasons on the impostor unchanged.

### Startup

Species generation runs on `WorkerThreadPool` (plain data: skeleton + mesh
accumulators; the ArrayMesh resources are created on the main thread;
`ThreadGuard.task`). `VegetationLibrary.create_default()` headless: first call
638 ms (before: 1,067 ms, the old painted textures), warm 72-78 ms (before
11-12 ms, cached textures); the walk benchmark's startup is unchanged within
noise.

## 3. Rejected alternatives (from the research, plus what this step learned)

- Small CC0 library of authored tree meshes: photoreal CC0 trees are huge
  (Poly Haven `fir_tree_01` .bin 478 MB) and have no per-seed variation.
- Fully procedural painted textures (the old way): cannot reach photographic
  detail.
- SpeedTree / Megascans: not redistributable under CC0.
- Only small (0.4-0.9 m) cards: see §2; too sparse or too many triangles.
- Baking clusters at startup in a SubViewport (research suggestion): done
  offline instead, so the atlas, its outlines and the coverage mips are
  reproducible files and need no GPU at startup.
- Godot's texture importer for the atlases: it regenerates mipmaps, which
  would lose the coverage-preserving alpha mips; DDS with an explicit chain is
  loaded as is.
- LOD0 casting its own shadows: measured +5.4 % of the walk frame against the
  LOD1-mesh near shadows, visually close (§5).

Research asset table (sources considered; only the first six used):

| asset | URL | used |
|---|---|---|
| Poly Haven Fir Tree 01 (twig maps) | https://polyhaven.com/a/fir_tree_01 | yes (spruce) |
| Poly Haven Pine Tree 01 (twig maps) | https://polyhaven.com/a/pine_tree_01 | yes (pine) |
| ambientCG LeafSet016 (oak) | https://ambientcg.com/view?id=LeafSet016 | yes (oak) |
| ambientCG LeafSet024 | https://ambientcg.com/view?id=LeafSet024 | yes (birch, hazel) |
| Poly Haven Jolcham Oak Bark 01 | https://polyhaven.com/a/jolcham_oak_bark_01 | yes (broadleaf bark) |
| Poly Haven Pine Bark | https://polyhaven.com/a/pine_bark | yes (conifer bark) |
| ambientCG LeafSet014 / LeafSet019 / LeafSet012 (autumn oak) | https://ambientcg.com/view?id=LeafSet014 | no (later: more species, autumn) |
| Poly Haven Island Tree 02 leaves, Grass Medium 01, Forest Leaves 02, ambientCG Foliage008, FlowerSet001, Ground037 | polyhaven.com / ambientcg.com | no (ground / meadow step) |
| Poly Haven bark_brown_02, ambientCG Bark012 / Bark014 | | no (one bark per family is enough for now) |

## 4. GPU cost at High

Method: `scenario_run.gd` in-process A/B (fixed viewpoints on the walk at
40 / 140 / 260 m, 4 rounds, interleaved configurations) with "vegetation
hidden" (`-veg`, every vegetation tier incl. the new shadow tiers) against
base, run alternately on the before build (`origin/main` 5e794a6, same bench
script) and the after build, one Godot process each, front-most window. The
GPU is not exclusive and the CPU was heavily loaded by another agent (load
3-42), so absolute frame times drift by up to 2x between runs; the ratio
inside one run is the trustworthy number.

Vegetation share of the frame = 1 - (frame with vegetation hidden / base
frame), and vegetation cost relative to the rest of the frame = (1 - r) / r,
which does not depend on the GPU clock state of the run:

| build | runs (UTC 2026-12-02) | share of the frame per run | median share | median cost / rest |
|---|---|---|---|---|
| before (`5e794a6`) | 7 runs, 02:05-04:23 | 51, 53, 54, 65, 56, 64, 52 % | 54 % | 1.15 |
| first version (`9aebcfa`: one uber-shader) | 5 runs, 02:44-03:09 | 53, 60, 54, 55, 55 % (one 44 %) | 55 % | 1.20 |
| final family (`cca1a1b` .. `8f34d2e`) | 5 runs, 03:15-04:18 | 54, 47, 50, 49, 44 % | 49 % | 0.97 |

Interleaved pairs (before, after, run back to back): `walkA` 1-3: share
65 -> 54 %, 56 -> 47 %, 64 -> 50 %; `walkF`: 52 -> 44 %. Every pair has the
after build cheaper. In milliseconds inside the same run (base - hidden):
before median 41 ms (34-66), after median 28 ms (17-31) at frame times that
drifted between 38 and 100 ms. **Reading: vegetation costs ~0.85x of its
previous GPU time relative to the rest of the frame (median of ratios), and
~0.7x in milliseconds; the target "less than before" is met (PASS, with the
noise stated).** The first version of this branch (uber-shader, before the
per-part shader split) was *not* cheaper (55 % vs 54 %); that is why the
split is in.

Per tier on the final family (walk, `after_walk5`, 4 rounds, ratio = frame
with the tier hidden / base): LOD0 0.85, LOD1 0.78, impostors 0.95, all
vegetation shadows 0.87; near shadows cast by LOD0 itself instead of the LOD1
mesh: 1.054 (+5.4 %). Before (`before_walk1`): LOD0 0.93, LOD1 0.79,
impostors 0.98, vegetation shadows 0.72. The tiers do not add up (hiding
every tree saves more than the sum of the tiers): on this tile-based GPU part
of the cost is shared by any alpha-tested vegetation in view.

Walk benchmark (`tools/bench.sh neighbourhood_walk high --repeat=1`, IPC,
interleaved before / after / before / after, load 3-9 except where noted):

| build | FPS | frame avg / p50 / p95 / p99 ms | draw phase avg ms | draw calls avg | primitives avg |
|---|---|---|---|---|---|
| before | 14.0 | 71.4 / 68.9 / 85.9 / 136.0 | 66.0 | 4,447 | 3.64 M |
| after | 19.3 | 51.8 / 50.3 / 69.7 / 74.6 | 48.0 | 2,336 | 3.76 M |
| before | 15.6 | 64.0 / 64.2 / 71.7 / 76.6 | 60.7 | 4,408 | 3.60 M |
| after | 17.3 (load rose to 27 at the end: marked contended) | 58.0 / 56.8 / 77.1 / 84.0 | 54.2 | 2,354 | 3.78 M |

Vegetation MultiMesh instances at the walk's A/B viewpoints: before 1,326
impostor + 1,093 LOD0 + 1,093 LOD1 + 311 grass = 3,823; after 919 + 806 +
806 + 222, plus 806 near-shadow and 806 hull-shadow instances (shadows-only).

Texture memory: the vegetation library's textures measured in isolation 4.4
MB before (painted 256 px textures) -> 13.2 MB after (12 DDS, compressed on
the GPU: S3TC/BPTC are supported on this Metal device). The game's texture
monitor in the walk read 172.7 -> 228.5 MB; the other ~47 MB of that
difference is not attributed (UNVERIFIED; candidates: impostor textures,
render targets).

Forest scenario (`scenario=forest`, the 18 m-high flight over the 2 km
forest, viewpoints 100 / 500 / 900 m): **UNVERIFIED**. The window was
occluded on the owner's desktop for most of the attempts (segments with no
drawn frame: `median_ms -1`); the only usable data is the 100 m viewpoint,
vegetation share 28 % and 51 % in two before segments, 44-58 % in four after
segments (primitives in view 3.6-3.8 M before, 2.2-3.9 M after). That is
not enough to say whether vegetation got cheaper there. The forest is the case
with the most LOD0 trees (~1,500 within 60 m) and therefore where the
higher triangle count per tree matters most.

## 5. Captures (before / after, identical cameras and seed)

`docs/screenshots/veg-realism/<shot>_{before,after}.jpg`, from
`game/devtools/veg_capture.gd` (High preset, 1600x900 window, 10:30 on day
172, clear; winter: day 20, snow). Cameras depend only on the world seed and
the core's plant list, so both builds see the same view: `forest_interior`
and `lod_transition` in `forest:7`, the rest in `suburb:7`.
`game/devtools/veg_specimen.gd` renders every species (LOD0, LOD1 and
impostor in a row) on a lawn and was used to iterate on shapes.

| shot | before | after | judgement |
|---|---|---|---|
| forest interior | flat grey-blue planks overhead, posts | scanned bark (spruce/pine plated, oak furrowed, birch white with lenticels), sprays and fronds overhead | much better; birch trunks a little bright in direct sun; the floor is still the beige soil + painted grass |
| single conifer | stylised plank spruce | pine and spruce with sprigs and tufts; the spruce reads as a spruce up close | better up close; crowns sparse from far |
| single broadleaf | half-metre leaf blobs | real-size oak leaves on sprays, branch structure visible | much better; crowns still lighter and more see-through than a real oak, a little "layered" |
| trunk close-up | smeared grey post | scanned oak bark at real scale with normal map | much better |
| aerial | dense blob canopy, uniform | individual crowns, gaps, lighter yellow-green broadleaf canopy | mixed: more realistic structure, less "full"; pine/spruce stands show more trunk and limb than before |
| winter | ~10 thick spokes per tree | primaries + secondaries, fine twig look | much better |
| LOD transition (30 m up, 20-300 m) | stylised but full, dark spruce cones | photo foliage, no visible pop at 60 m (dithered fade), impostors match the LOD1 colour | **regression for conifers seen from above**: the stand reads lighter and shows reddish limbs and trunks where the old spruces read as solid dark cones |

Near shadows: LOD0 trees casting their own shadow vs the shadows-only LOD1
mesh were compared at the broadleaf and trunk views; the dappled ground
shadow is close in both and trees stay grounded (comparison not committed;
LOD0 self-shadows cost +5.4 %).

## 6. Honest assessment against the reference, and the next step

Closer, not there. What the reference has that this does not:

1. **Crown density and shape.** Its spruces are dense, dark, drooping cones;
   ours are narrower and show their limbs, worst seen from above. Its
   broadleaf trees have full rounded crowns; ours are lighter and somewhat
   tiered. Cause: card count per tree is capped by the forest's LOD0 load
   (~1,500 trees within 60 m) and the skeletons are still the simple
   per-whorl / per-primary ones. Fix in step 3 (parametric skeletons with
   more, shorter limbs and more branch cards per limb, per-species variants)
   and a LOD2 billboard cloud so LOD1 can afford more cards.
2. **The ground and the light under the canopy.** The trees now look better
   than what they stand on: beige soil, painted grass clumps, no litter, and
   the under-canopy ambient is still the open sky's (blue-grey). The reference
   has knee-high meadow, flowers and a dark, green forest interior. This is
   the most visible difference in every view now. **The next step should take
   this on first** (research §5: grass cards from scanned clumps, meadow /
   forest-floor layers, a canopy-density raster for terrain colour, AO and
   the far forest carpet, fog / saturation grade).
3. Far distance: impostors are still two crossed quads (no normal, flat from
   above) and nothing beyond `veg_far`; step 4 (octahedral impostors, forest
   carpet).
4. Colour: leaf tints are hand-set sRGB multipliers over spring-green scans;
   the broadleaf canopy from above reads light yellow-green next to the
   reference's deeper green. Worth a calibrated pass once the ground and
   ambient are fixed (the ambient changes how every tint reads).

## 7. Tests

New in `game/tests/test_vegetation.gd`: `test_assets_present_and_licensed`,
`test_alpha_mips_preserve_coverage`, `test_mesh_budgets_per_lod`,
`test_cards_at_real_scale`, `test_bark_uv_scale`,
`test_tree_meshes_deterministic`, `test_seasons_still_switch`,
`test_multimeshes_grouped_and_shadow_tiers`. Changed assertions:
`test_core_species_table_mapping` expected a 26 m oak to be 2x "the 13 m
mesh"; the oak mesh is now generated at the core's nominal 22 m, so the
factor is 26/22 (the fact it pins - core height rescales the mesh - is the
same). `test_controls_live:test_wind_direction_one_convention` reads the
foliage wind code from `foliage_inc.gdshaderinc`, where it moved.
`test_species_meshes_have_lods_and_impostors` passes unchanged.

`tools/test.sh` locally after merging main (a7dc29f): all checks passed,
Godot 208 passed, 0 failed, 0 skipped. An earlier full run (before the merge)
had Godot 207 passed, 1 failed:
`test_fidelity:test_ipc_highest_fidelity` ("a detached wall becomes a debris
body", 8.1 s at load ~20); it passed twice in a row when rerun alone (3.0 s).
It concerns building debris, not vegetation; recorded as a load-dependent
flake, cause not investigated.

## 8. Not verified

- Forest scenario GPU cost before/after (window occluded during most of the
  attempts; partial data in §4 is inconclusive).
- GPU numbers on an idle machine; all runs here shared the CPU (load 3-42)
  and the GPU with the desktop.
- Medium / Low / Ultra presets: not measured (no setting was changed; the
  same meshes and shaders apply).
- Texture memory rise in the game monitor beyond the vegetation textures.
- Desktop GPUs, Windows, Linux rendering.
- Whether the reference uses GI under the canopy (research could not read the
  author's statements).
