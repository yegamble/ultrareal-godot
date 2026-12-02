# Vegetation realism, step 3: parametric crowns, species habits, shape variants

Branch `feat/veg-crowns`, 2026-12-02. Status words: PASS / FAIL / BLOCKED /
UNVERIFIED; numbers only from executed runs. Target look: Toni Macaroni,
"Realistic forest environment showcase in Godot (V2)": spruces are dense dark
cones of drooping branchlets down to near the ground, broadleaf crowns are
full rounded masses, no skeleton shows through.

## 1. Result

- **Shape: much fuller, species read as species.** Every core tree and shrub
  species has its own parametric habit (no more aliases: beech, alder,
  tropical broadleaf, palm, juniper, dwarf willow and tropical shrub were
  borrowing the oak or hazel mesh), four shape variants each, crowns filled
  on their shell over a leafy dark core. Crown coverage metric (§4) from the
  side, fraction of rays whose first hit is foliage: spruce 0.68 -> 0.99,
  birch 0.75 -> 0.97, oak 0.92 -> 0.99, pine 0.84 -> 0.91; crown fill
  (foliage over the silhouette span) spruce 0.41 -> 0.88, birch 0.30 -> 0.72,
  oak 0.62 -> 0.83.
- **GPU cost at High (§5)**: walk vegetation share 45.5 % (main e573f46,
  median of 3) -> 43.0 % (median of 4), vegetation cost -10 %: PASS. Forest
  (dense stands at crown height) 47.3 % -> 49.5 % (2 / 4 runs), vegetation
  cost +9 %: FAIL; reported, with the trade.
  High draws half of the LOD0 crown cards (new `veg_crown` setting per
  preset); Ultra keeps the full crowns.
- **Sunlit crowns no longer frost white**: leaf cards had roughness 0.55 and
  specular 0.4, so the blue sky's reflection washed sunlit crowns (and
  shrubs) pale blue-white; now 0.8 / 0.2 (core 0.9 / 0.15).
- No protocol, core or save change; `core/veg` untouched; no preset default
  changed. Tree collision unchanged (capsule from the core trunk radius and
  the species' trunk height; every variant keeps the species' base radius).

## 2. How trees are generated now (`game/vegetation/vegetation_mesh_gen.gd`)

One parametric skeleton generator in the spirit of Weber & Penn (1995)
replaces the five per-shape generators:

1. **Trunk** (or several stems for shrubs): height x `leader`, base radius,
   root flare, taper, a sinuous lean.
2. **Primaries**: in whorls (`whorl_dz`, `per_whorl`; conifers) or a
   golden-angle spiral (`l1_n`; broadleaf), from the crown base to `l1_top`;
   pitch interpolated from the crown base to the top (`l1_pitch`), droop,
   tip curl, radius ratio to the parent, segment count.
3. **Crown envelope**: a Weber-Penn shape function of the height in the crown
   (conical, spherical, hemispherical, flame, tend-flame, ovoid, ...) times
   the crown radius and a per-variant one-sided asymmetry. Primary lengths
   are chosen so their tips land on the envelope and are pruned to it, so the
   crown has the species' outline.
4. **Secondaries** along the primaries (`l2_per_m`, spread angle, up bias,
   length ratio, droop), pruned to the envelope; inner ones carry fewer cards.
5. **Foliage per habit**: spruce: whole-branch sprites along every limb in a
   shallow V pair (they draw the limb's own stem, so no limb tubes), curtains
   of hanging branchlets, a frond at each tip; pine: an upturned limb, side
   shoots, a pom-pom of needle tufts at every shoot end; broadleaf and
   shrubs: spray and branch cards on the secondaries plus the **shell fill**:
   `shell_cards` directions spread evenly over the sphere are cast from the
   crown centre to the envelope, and at each hit a branch or twig sprite grows
   from the nearest twig point of the skeleton towards the shell, facing
   out. Cards are spent where the crown is seen (its surface, from the side
   and from above), not evenly along the limbs. **Clumped crowns** (oak,
   beech, alder, tropical, hazel, tropical shrub; second reference: lumpy
   masses of rounded foliage clusters): every primary's outer end is a
   sub-crown centre; each shell point is drawn towards its nearest clump
   (points far from any clump sink in by up to 28 %: shadowed gaps between
   clumps) and its card is shaded as part of that clump (normal out of the
   clump, AO darker on the clump's underside), so a crown reads as rounded lit
   lumps over dark hollows. Palm: a curved trunk and arching pinnate fronds
   (rows of leaf sprays on both sides of the rachis).
6. **Crown core**: a dark, opaque-but-holed lathe hull (96 triangles) at
   `core` x the measured envelope radius, textured with the species' own leaf
   atlas at real leaf size (wrapped into the branch cell, alpha threshold
   lowered so it is mostly closed with leaf-shaped holes). It fills the gaps
   between shell cards: through a gap one sees deeper, darker leaves instead
   of sky and limbs. Deciduous cores thin out (dithered) with leaf fall. The
   core is first in the merged mesh (it writes depth before the cards), and
   cards whose centre lies deeper than the core (hidden behind it) are mostly
   dropped (75 %).
7. **Depth-in-crown shading**: the foliage envelope is measured from the
   generated cards (85th-percentile radius per height ring and sector, the
   highest foliage per XZ cell); vertex AO = depth in the crown (min of the
   radial depth and the depth below the crown top), so the shell is lit and
   the interior dark; card normals blend the envelope normal (outwards,
   turning up near the top) with the card's own.

LOD1 is built from the same skeleton (every n-th branch / twig card grown
about its centre, trunk and some limbs, the same core), so the silhouette
does not change at the 60 m switch. A third build of the skeleton, the
**near shadow caster** (LOD1's limbs, half its cards grown 1.2x, the core
1.12x), casts the shadows of trees in the LOD0 range.

### Per-species habits (`VegetationMeshGen.form`)

| core species | form | habit |
|---|---|---|
| oak | oak | broad, heavy sinuous limbs spreading near horizontal low down, rounded crown from ~25 % of the height, trunk dissolving into limbs at ~60 % |
| beech | beech | tall smooth grey bole (bark style 2), dense ovoid crown of ascending limbs, flat layered sprays |
| birch | birch | slender white stem to the top, narrow tend-flame crown, thin arching limbs, pendulous sprays |
| alder | alder | straight stem to the top (excurrent), narrow conical-ovoid crown of many short limbs, dark dense leaves |
| spruce | spruce | dense spire: whorls of drooping limbs turning up at the tips, curtains of hanging branchlets; open-grown variants foliated to ~1 m, closed-forest variants with a clear lower trunk (crown base ~36 %) |
| pine | pine | bare bole to ~half the height, wide irregular upper crown of upturned limbs with tuft clumps, some limbs missing |
| tropical_broadleaf | tropical | tall buttressed bole, wide flat umbrella crown of a few big ascending limbs |
| palm | palm | slender curved trunk, a crown of arching pinnate fronds, the oldest hanging |
| hazel | hazel | many stems from the root arching out, dense rounded mound |
| juniper | juniper | evergreen columnar shrub, tight upright stems, spruce sprigs (now KIND_CONIFER on the client: no leaf fall) |
| dwarf_willow | willow | low spreading mat of creeping stems, small leaves |
| tropical_shrub | tropical_shrub | open vase of stems, large leaves |

No new textures: beech, alder, palm, hazel and willow use the birch leaf
atlas (beech and hazel leaves drawn up to 1.4x the scanned birch leaf, inside
the 1.6x the real-scale test allows), tropical trees the oak atlas, juniper
the spruce sprigs. A palm-frond scan would be the first texture to add.

### Variants (`VegetationMeshGen.VARIANTS` = 4)

A variant is the skeleton of (species, variant) with the seed
`seed + 7919 * variant`; the variant changes the crown radius (0.86-1.14x),
asymmetry (direction and strength), lean, droop, branch counts and, for
spruce, the crown base. `VegetationSystem.variants_for` picks one per
instance from the hash the client already computes (`hash(cx, cz, index)`).
Spruce (forms with a closed-forest crown base) picks variants 2-3 when the
tree has at least 3 tree neighbours within 4.5 m **in its own chunk's
instance list** (destroyed trees still count), else 0-1. The choice uses only
that fixed list, so a tree never changes variant when other chunks load or
when a neighbour is felled (`test_variant_choice_per_instance`). It is a
client-side reading of the core's spacing, not a core signal: a tree at a
chunk edge sees fewer neighbours than one inside, so edge trees lean towards
the open-grown variants (deterministically).

### Draw structure (`vegetation_system.gd`)

- LOD0 and LOD1: one MultiMesh per (mesh group, 32 m cell, variant);
  `INSTANCE_CUSTOM.w` = variant + 1 (0 = no variant selection).
- Near shadows (LOD0 range): one shadows-only MultiMesh per group and cell
  of variant 0's near shadow caster for every tree of the cell (a dappled
  shadow does not show the variant; one per variant would multiply the
  shadow-pass draws). Mid-range shadows: one crown hull per species built
  around all variants' LOD1 foliage, at 72 % of the 85th-percentile radius.
- **Impostors: one MultiMesh per chunk for every species.** One shared
  material and texture atlas (8 x 8 cells of 160 px; cell = species slot x 4
  + variant, baked side views of each variant's LOD0), unit crossed quads
  scaled per instance to the species' crown width and height;
  `INSTANCE_CUSTOM.w` = cell + 1 (+512 for deciduous: the season flag is per
  instance). Before, every species group had its own impostor MultiMesh per
  chunk; with every core species now its own group that came to ~1,800
  impostor draws in the forest.
- Rejected after measuring: a single LOD1 mesh holding all four variants whose
  shader collapses the other variants' vertices (no extra draw calls). The
  walk's primitives went 4.1 M -> 9.8 M (collapsed vertices are still
  transformed and submitted); kept only as a diagnosis switch
  (`VegetationSystem.lod1_merged_variants`). Per-variant shadow hulls in one
  mesh were dropped for the same reason.

### Startup

Generation runs on `WorkerThreadPool` (48 jobs: 12 species x 4 variants;
plain data), then the meshes are cached: `user://cache/vegetation/
veg_<md5>.bin` (zstd-compressed plain arrays, 8.3 MB, one file; the key
hashes `GEN_VERSION`, the generator sources when readable, forms, seeds and
atlas metadata; stale files are removed). Not the save directory.

## 3. Fixes found on the way

- **Shadow hulls were 0.1 m poles on main.** `VegetationSpecies.shadow_proxy`
  appended the foliage radii to copies of the packed arrays held in an Array,
  so every bin stayed empty and the hull fell back to a 0.1 m radius: the
  mid-range (60-200 m) tree shadows of PR #39 were effectively only the
  trunk prisms. Fixed (same bug in the new envelope code caught by the core
  being 0.2 m wide). Its cost is reported separately in §5.

## 4. Crown coverage (headless metric, `game/tests/veg_coverage.gd`)

CPU rasterisation of the mesh (orthographic, from above and from two sides,
foliage alpha-tested against the atlas at mip 2): *first* = of the pixels in
crown rows, the fraction whose first hit is foliage (card or core) rather than
wood; *fill* = foliage pixels / the span between the leftmost and rightmost
hit of each row. Variant 0, LOD0 (main measured with the same code on its
meshes, seed 101):

| species | main first top / side | now first top / side | main fill top / side | now fill top / side |
|---|---|---|---|---|
| oak | 0.95 / 0.92 | 0.99 / 0.99 | 0.73 / 0.62 | 0.77 / 0.83 |
| spruce | 0.97 / 0.68 | 1.00 / 0.99 | 0.73 / 0.41 | 0.75 / 0.88 |
| birch | 0.87 / 0.75 | 0.96 / 0.97 | 0.51 / 0.30 | 0.70 / 0.72 |
| pine | 0.87 / 0.84 | 0.91 / 0.91 | 0.59 / 0.53 | 0.51 / 0.61 |
| hazel | 0.87 / 0.81 | 0.99 / 0.99 | 0.30 / 0.35 | 0.64 / 0.78 |
| beech / alder / tropical | (oak mesh) | 0.99 / 0.98 / 0.99 side | | 0.79 / 0.77 / 0.80 side |
| palm | (oak mesh) | 0.81 / 0.68 | | 0.32 / 0.26 |

LOD1 of every species: first-hit 0.97-1.00. Pine is open by habit (the
fill-top drop is the wider, clumped crown with gaps between tuft clumps).

## 5. Cost

### Triangles per LOD (LOD0 / LOD1 per variant v0-v3; crown hull)

| form | v0 | v1 | v2 | v3 | hull | main LOD0 / LOD1 |
|---|---|---|---|---|---|---|
| oak | 3,128 / 812 | 3,028 / 750 | 3,122 / 736 | 3,070 / 730 | 104 | 4,500 / 1,080 |
| spruce | 3,896 / 708 | 4,348 / 744 | 2,668 / 476 | 2,640 / 516 | 104 | 4,724 / 992 |
| birch | 3,766 / 668 | 3,290 / 604 | 3,458 / 620 | 3,108 / 636 | 104 | 3,240 / 820 |
| pine | 4,228 / 456 | 3,974 / 636 | 4,178 / 668 | 3,996 / 448 | 104 | 3,340 / 544 |
| beech | 3,650 / 804 | 3,508 / 772 | 3,924 / 852 | 3,526 / 780 | 104 | (oak mesh) |
| alder | 4,446 / 708 | 3,650 / 548 | 4,104 / 600 | 3,810 / 508 | 104 | (oak mesh) |
| tropical | 3,474 / 716 | 3,478 / 668 | 3,512 / 680 | 3,640 / 724 | 104 | (oak mesh) |
| palm | 1,024 / 156 | 1,024 / 156 | 920 / 144 | 1,088 / 168 | 104 | (oak mesh) |
| hazel | 1,322 / 276 | 1,450 / 292 | 1,294 / 280 | 1,258 / 280 | 96 | 624 / 204 |
| juniper | 868 / 192 | 1,096 / 224 | 998 / 220 | 982 / 192 | 96 | (hazel mesh) |
| willow | 690 / 156 | 692 / 176 | 744 / 172 | 650 / 172 | 96 | (hazel mesh) |
| tropical_shrub | 890 / 188 | 864 / 196 | 926 / 228 | 908 / 204 | 96 | (hazel mesh) |

At High half of the LOD0 crown cards of cored crowns collapse (`veg_crown`
0.5); the triangle counts above are the meshes (Ultra draws them all).
Main's hulls were 104 / 96 triangles too, but 0.1 m wide (§3).

### Startup and memory (headless, `VegetationLibrary.create_default`)

Main: 212-224 ms (2 runs). This branch: first start (generate + write the
cache) 937-1,083 ms (load 4-8); later starts (cache) 232-250 ms (5 runs,
load 4-10). Vegetation
mesh data (vertex + index bytes, uncompressed estimate): 2.0 MB in 21 meshes
-> 16.4 MB in 121 meshes; cache file 8.3 MB on disk.

### GPU at High

Method: `bench/scenario_run.gd` in-process A/B (`ab=noveg=-veg:1/...`,
4 rounds, walk viewpoints 40 / 140 / 260 m, forest 100 / 500 / 900 m),
unattended window (AGENTS.md), one process per build and scenario, main =
`e573f46` (with the ground PR) in its own worktree, runs alternated, load
1.6-3.3 (some earlier runs up to 8; runs at load 98-132 discarded), every
segment with drawn frames (22-107 per segment). Vegetation share = 1 -
hidden / base inside one process; the fanless M2's clock drifts by up to 2x
between processes, so only these ratios are compared.

| scenario | main share (runs) | this branch, final (runs) | vegetation cost vs the rest of the frame |
|---|---|---|---|
| walk | 45.5, 45.1, 49.0 % (median 45.5 %) | 43.0, 43.0, 43.3, 42.5 % (median 43.0 %) | 0.83 -> 0.75 (**-10 %**, PASS) |
| forest | 46.9, 47.7 % (median 47.3 %) | 48.7, 50.4, 49.4, 49.5 % (median 49.5 %) | 0.90 -> 0.98 (**+9 %**, FAIL) |

The last two branch runs of each row are the final code (pine and juniper
keep all LOD0 cards; crown AO dims the sun; core from the twig cells).

(Runs against the older main 158cb4a / 115c301 earlier in the day, same
method: walk 45.4, 45.9 %, forest 44.2, 45.3 %.)

Per tier on the walk (frame with the tier hidden / base; main -> branch):
LOD0 0.894 -> 0.998 (High draws half of the LOD0 crown cards, see below),
LOD1 0.874 -> 0.908, all vegetation shadows 0.928 -> 0.931, impostors 0.957 ->
0.963, grass 0.997 -> 1.001. Forest (final): LOD1 0.854, shadows 0.869 (main
0.843-0.850), impostors 0.973 (main 0.954).

How it got there (each step measured; numbers are the walk veg share unless
noted): the first full-crown version cost more than main (walk 47.5-48.5 %,
forest up to 50.9 %, draw calls in the forest 2,546 -> 4,434). Fixes, in
order: LOD1 per variant instead of the collapsed-vertex merged mesh (4.1 M ->
9.8 M primitives avoided); one near-shadow MultiMesh per cell; every
species' impostors in one atlas and one MultiMesh per chunk (forest draw calls
4,434 -> ~2,900); matte leaves (no cost change); LOD0 crown density per
preset (`veg_crown`, below); the near shadow caster without the core and
sparser LOD1 cards (the core fills LOD1): shadows 0.883 -> 0.931, walk 48.4
-> 43.0 %.

**`veg_crown` (new Settings key, per preset)**: the fraction of LOD0 crown
cards drawn; the others collapse in the vertex shader (no fragment work), the
crown core keeps the volume. Ultra 1.0 and Experimental 1.0 (full crowns),
High 0.5, Medium 0.45, Low 0.4 (slider 0.3-1.0 in the settings screen);
open crowns (pine, juniper: core < 0.5) are never thinned (their limbs would
show). The
walk measurement with every LOD0 card drawn at High ranges (no thinning):
47.5 % (one run); with 0.5: 48.4 % before the shadow change and 43.0 % after
it. The thinning alone changed the walk little; the shadow caster's core and
LOD1 cards were the cost.

**Forest (dense stands, 18 m flight at crown height): FAIL, +9 % vegetation
cost** against main. The remaining extra is in LOD0/LOD1 crown fill (cores and
fuller shells seen edge-on at crown height); shadows and impostors are
cheaper than main. Recommended trade if the forest must match main: a lower
`veg_crown` and no crown core at LOD1 inside closed stands (both visible as
thinner crowns), or accept it for the look (the walk, the default game
situation, is cheaper than main).

**Shadows, honestly**: main's mid-range (60-200 m) shadows came from crown
hulls that were 0.1 m wide (§3), i.e. nearly absent. With real hulls the
mid-range shadows cost 0.2-1.4 % of the frame here (`nomid`: 0.994-1.008
walk, 0.987-1.011 forest; main 0.987-0.991), within noise of main.

Draw calls (average over the A/B viewpoints, final): walk 2,797 -> 3,283
(+17 %), forest 2,562 -> 2,925 (+14 %). Primitives: walk 3.69 M -> 3.27 M,
forest 4.02 M -> 3.20 M.

## 6. Look: shading fixes

- **Frosted crowns** (main and the first version of this branch): sunlit
  crowns and shrubs read pale blue-white. Cause: leaf cards had roughness
  0.55 and specular 0.4 and their normals lean up and out of the crown, so the
  blue sky's reflection (Fresnel) washed them out, worst against the light.
  Now roughness 0.8 / specular 0.2 (core 0.9 / 0.15): saturated mid-to-dark
  greens with small highlights. Verified with captures from the same camera
  (meadow, forest edge; main: `docs/screenshots/veg-ground/meadow_after.jpg`,
  `forest_edge_after.jpg`).
- **Dark interiors**: the crown AO (depth in the crown) also dims direct
  sunlight (`AO_LIGHT_AFFECT` 0.6 leaves and limbs, 0.8 core), so limbs and
  cards inside a crown are shadowed, not sunlit; crowns read as a lit shell
  over a dark interior, closer to both references.

## 7. Captures (`docs/screenshots/veg-crowns/`, High, same cameras as main)

Final code. "Before" is on main: `docs/screenshots/veg-realism/<shot>_after.jpg`
(PR #39's trees; taken before the ground PR, so the ground differs) and
`docs/screenshots/veg-ground/<shot>_after.jpg` (main e573f46, current ground).

| file | camera (tool) | judgement against the references |
|---|---|---|
| forest_interior | veg_capture forest:7 | fuller, saturated broadleaf and pine foliage at eye level; birches still show long white arching limbs (thinner than main) |
| lod_transition | veg_capture forest:7 | crowns from above read as dark green masses; some limbs of near trees still visible at High (half the LOD0 cards); no visible pop at 60 m |
| aerial | veg_capture suburb:7 | the clearest gain: dense, dark, lumpy broadleaf crowns instead of light thin ones |
| broadleaf_close | veg_capture suburb:7 | full, varied crowns (variants visible), no skeleton |
| conifer_close | veg_capture suburb:7 | pines and spruces with dense crowns |
| trunk_close | veg_capture suburb:7 | unchanged bark |
| winter | veg_capture suburb:7 | bare crowns with fine twigs (the sprays' stems), spruces green |
| forest_floor | ground_capture forest:7 (main: veg-ground/forest_floor_after) | foliage now at eye level looking downslope, a juniper/hazel layer; birches still white trunks with some arching limbs |
| meadow, forest_edge | ground_capture suburb:7 | no frosting; dark green edge with shrubs stepping down |
| lineup_summer, lineup_winter | veg_specimen (all 12 species, variant 0) | oak, spruce, birch, pine, beech, alder, tropical, palm, hazel, juniper, dwarf willow, tropical shrub; winter: deciduous bare with twigs, conifers green |

Honest assessment: much closer to reference 1 and 2 (full dark crowns,
spruces as dense cones, crowns from above are masses, stands not cloned).
Still short: beech / alder / hazel look lacy and their core shows a regular
pattern (they borrow the birch atlas; a beech scan is a follow-up), the palm
has no frond texture, birch limbs read as white arcs in the forest interior,
the forest scenario costs more than main, and the line-up's crowns are
smoother ovals than the references' irregular ones.

## 8. Tests

New in `game/tests/test_vegetation.gd`: `test_variants_deterministic_and_distinct`,
`test_every_core_species_has_its_own_form`, `test_crown_coverage` (VegCoverage,
`game/tests/veg_coverage.gd`), `test_crown_ao_from_depth`,
`test_winter_twigs_present`, `test_variant_choice_per_instance` (incl. a
felled neighbour does not change a variant), `test_generated_meshes_cached`.
Changed (the fact changed): `test_mesh_budgets_per_lod` (every species and
variant, hull <= 128, near shadow caster lighter than LOD1),
`test_cards_at_real_scale` (all forms), `test_multimeshes_grouped_and_shadow_tiers`
(beech has its own group; per-variant LOD0/LOD1 MultiMeshes; one near-shadow
and one hull MultiMesh per group and cell; one impostor MultiMesh per chunk
with each instance's atlas cell), `test_seasons_still_switch` and
`test_world_env:test_deciduous_flag_per_species` (impostors share one
material, the season flag is per instance).

## 9. Not verified

- Medium / Low / Ultra GPU cost (only High measured); Ultra draws every LOD0
  card (the walk with every card at High ranges measured 47.5 %, one run, on
  an earlier version).
- Desktop GPUs, Windows / Linux.
- Startup on a clean machine without other agents (runs at load 2-10).
- Texture memory in the game monitor (impostor atlas 1280 x 1280 RGBA8 with
  mips ~8.7 MB replaces per-species impostor textures).
