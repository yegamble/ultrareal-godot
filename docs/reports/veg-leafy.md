# Vegetation realism, step 5: branching and clustered crowns

Branch `feat/veg-leafy`, 2026-12-02. Status words: PASS / FAIL / UNVERIFIED;
numbers only from executed runs. Targets: the owner's two reference videos
(reference 1: Toni Macaroni's Godot forest showcase; reference 2: dark lumpy
broadleaf masses at a meadow edge). Before = main `02bea1f` (PR #44), captures
`docs/screenshots/veg-far/`; after = `docs/screenshots/veg-leafy/` (same
cameras).

## 1. Result

| Item | Status |
|---|---|
| Trunk divides into visible heavy limbs (oak, beech, tropical fork; birch, alder carry laterals) | PASS (`test_trunk_divides_into_heavy_limbs`; captures lineup_summer, oak_close_high, broadleaf_close, lineup_winter) |
| Crown built from several distinct foliage masses of different sizes, sky and shadow between them, irregular outline | PASS for structure: 10-19 clusters per tree, sizes 0.65-1.3x, kept apart; outline concavity 0.20-0.40 vs main's ovals 0.12-0.20; sky between masses 0.23-0.51 vs 0.18-0.33 (side views, §4) |
| Believable proportions (oak low and wide, tropical umbrella lower and wider) | PASS against the per-species ranges in `test_crown_proportions_per_species` (oak width 0.78-1.0 H, base 0.13-0.25 H; main 0.65-0.69 / 0.26-0.30) |
| The core is hidden support, never the thing you see | **FAIL at High.** Full density: cores are the first hit on 0.12-0.28 of the crown (main 0.51-0.71); at High (`veg_crown` 0.5) 0.23-0.38 (main 0.47-0.83). The numbers are about half of main's, but in the GPU captures the remaining core area shows as discrete dark round lumps inside thinned crowns (forest_interior, meadow, broadleaf_close, oak_close_high): a new artefact, "pom-poms" instead of main's one smooth oval (§7) |
| Beech / alder / hazel dense leaves; palm fronds | PASS: new CC0 scans (beech_leaves, palm_fronds), 2.50 MiB (§3) |
| Vegetation GPU cost at High not above main 02bea1f | Walk **FAIL** (in-process: x1.016 median of 12 interleaved pairs, inside the run-to-run noise but not below 1); forest PASS (x0.997) (§5) |
| Far impostors matched to the new crowns (`veg_specimen.gd lodcmp`) | PASS within the #44 tolerance except oak at eye level (luma x0.74; unchanged spruce x0.76 in the same run, see §6) |
| Bake and mesh caches invalidate | PASS (mesh key hashes the generator; the impostor key now also hashes the atlas pixels, `test_impostor_key_covers_atlas_pixels`) |
| Mesh generation serial | PASS (unchanged; `test_generation_serial_repeatable`) |
| Determinism, existing tests | PASS (`tools/test_godot.sh`: 253 tests before the last test additions, see §8) |
| No protocol or core change | PASS |

## 2. How crowns are built now (`VegetationMeshGen._tree_clustered`)

For oak, beech, birch, alder and tropical broadleaf (forms with `clusters` >
0). Conifers, palm geometry, shrubs keep their generators.

1. **Foliage clusters.** `clusters` masses (oak 16, beech 19, birch / alder /
   tropical 16; x0.88-1.12 per variant) are placed inside the species' crown
   envelope by dart throwing with a minimum spacing (`cluster_gap` x the sum
   of the radii, vertical squash `cluster_flat`): a top cluster on the leader,
   an outer layer whose shells touch and bulge past the envelope (the lumpy
   outline; `outer` 0.8-0.85 of them) and an inner layer that fills the depth.
   Radii vary 0.65-1.3x around `cluster_r` x the crown radius.
2. **Branching.** Decurrent forms end the trunk at `fork` (oak 0.30 H, beech
   0.42, tropical 0.44; the trunk keeps most of its girth to the fork) in
   `scaffolds` heavy limbs (3-5), each aimed at the clusters on its side,
   radius by the pipe model (cross-section = the leaf area it carries); every
   cluster gets a sinuous limb from the nearest point of its scaffold
   (da Vinci exponent 0.4). Clusters below the fork, and every cluster of the
   excurrent birch and alder, hang on a lateral limb from the stem at the
   form's ascent (`lat_pitch`) and bow (`lat_bow`: birch limbs arch). Each
   limb ends inside its cluster in a fan of 2-5 twigs (the winter twig work
   and the cards' attachment points).
3. **Cards.** Each cluster's shell gets its share of `shell_cards` by area
   (branch sprays for half of them), now **shingled over the surface** (card
   plane near the tangent plane, facing out, tip lifted out of it so the
   outline stays leafy) instead of radiating as fins; the underside gets
   `under_share` (0.3, tropical 0.36) of the cards so a crown seen from below is
   leaves. Cards are shaded as their cluster (normal out of it, dark
   underside) times the depth in the whole crown.
4. **Cores.** Instead of one lathe hull per crown, a small irregular ellipsoid
   per cluster (0.52 x its radius at LOD0, birch 0.48, tropical 0.45; 0.78 at
   LOD1; 6 x 2 / 4 x 2 rings), drawn first so it depth-rejects the cards behind
   it (this is what keeps the cost near main's, §5). Since `46b67ba` they are
   dark (AO 0.2-0.4) and their outline dissolves harder into holes than the
   old hull's.
5. **LOD and thinning.** LOD1: every 7th twig / 5th branch card grown 1.8 /
   1.5x, the larger cores, trunk and scaffolds. Near shadow caster: a third of
   LOD1's cards. High (`veg_crown` 0.5) thins the inner clusters' cards, the
   outer clusters' twig cards and 60 % of their branch sprays; the outer
   branch sprays the rest keep the masses' outline.

Measured on the generator (headless, variant 0): triangles LOD0 / LOD1 oak
3,410 / 724 (main 3,128 / 812), beech 3,748 / 860 (3,650 / 804), birch 3,746 /
744 (3,766 / 668), alder 3,230 / 664 (4,446 / 708), tropical 3,722 / 700 (3,474
/ 716). Startup (headless `VegetationLibrary.create_default`, scratch cache):
first start 1.17 s (main 1.63 s), cache hit 34-38 ms (main 35-36 ms); cache file
6.7 MB (main 6.9 MB).

`VegetationMeshGen.legacy` (diagnosis only) makes `form()` return main's
broadleaf forms; it reproduces main's meshes exactly (vertex sums of all 12
species, variants 0 and 3, LOD0 and LOD1, identical) and is what the
in-process cost comparison swaps in (§5).

## 3. Assets (`tools/veg_textures/build.py`, licences in `game/assets/LICENSES.md`)

| File | Source | Licence | Size |
|---|---|---|---|
| `beech_leaves_albedo.dds`, `beech_leaves_normal.dds` (1024 px) | ambientCG "Leaf Set 001" (6 hornbeam/beech-type leaves, Color / Opacity / NormalGL 2K), composited into a 1.75 m leafy branch tip and two ~0.7 m **dense** clusters (coverage of the outline 0.38 / 0.52 / 0.57; the birch sprays beech used before: 0.23 / 0.35 / 0.42) | CC0 | 1,365.5 + 682.8 KiB |
| `palm_fronds_albedo.dds`, `palm_fronds_normal.dds` (512 px, new `half` option) | Poly Haven "Island Tree 01" (Rob Tuytel, Rico Cilliers), 8 leaves of the leaves map narrowed into pinnate leaflets on a drawn rachis: a 1.85 m frond, two 0.9 m sections | CC0 | 341.5 + 170.8 KiB |

Total added 2.50 MiB (2,622,032 bytes). No CC0 palm-frond scan exists on Poly
Haven or ambientCG (both catalogues searched); the frond is composited from
scanned tropical leaves. Sources pinned by URL + SHA-256 of the file used;
the build reproduces the existing atlases byte for byte. Downloads were in a
scratch directory, deleted afterwards. Both scans are olive; `leafier()` keeps
the leaves clearly green, because the shader's winter test keeps texels with
red >= green as bare twig (beech stem share 0.25-0.35 -> 0.06-0.09, palm 0.43-0.54
-> 0.10, oak / birch 0.08-0.15 for comparison).

Beech, alder and hazel use beech_leaves; the palm uses palm_fronds (its fronds
are chains of frond sections along the arching rachis, two per step in a
shallow V).

## 4. Crown metrics (headless CPU render, `tests/veg_render.gd`)

New tool: `VegRender`, a CPU perspective rasteriser (z-buffer, cards
alpha-tested against the atlas at mip 1, cores with the shader's holes, rough
foliage shading), and `devtools/veg_render_cpu.gd`, which renders the line-up,
variants or one tree to PNG headless in about a second (no window, no GPU).
It is not the game's lighting; it judges shapes, branching and crown
structure. `VegRender.crown_metrics` measures, from a near-orthographic side
or bottom view: the share of crown pixels whose first hit is a core,
outline concavity (row spans vs their convex hull), gaps (pixels inside the
row spans that see through), width and crown base.

Variant 0, LOD0 (side view at yaw 0 / 90 degrees; branch final, main 02bea1f):

| species | core seen first, full / High | from below, full / High | concavity | gaps | width / H | crown base / H |
|---|---|---|---|---|---|---|
| oak | 0.23-0.28 / 0.31 (main 0.51-0.52 / 0.66) | 0.30 / 0.38 (0.33 / 0.47) | 0.20-0.22 (0.12-0.19) | 0.41 (0.18-0.19) | 0.84 (0.69) | 0.21 (0.30) |
| beech | 0.14 / 0.23 (0.70-0.71 / 0.83) | 0.22 / 0.30 (0.53 / 0.68) | 0.34-0.40 (0.17) | 0.34-0.38 (0.20-0.21) | 0.61 (0.48) | 0.22 (0.37) |
| birch | 0.23-0.26 / 0.36 (0.59-0.61 / 0.78) | 0.20 / 0.26 (0.33 / 0.49) | 0.19-0.23 (0.23-0.25) | 0.44-0.51 (0.29-0.33) | 0.63 (0.59) | 0.33 (0.21) |
| alder | 0.12-0.13 / 0.24 (0.61-0.62 / 0.75) | 0.18 / 0.26 (0.37 / 0.51) | 0.22-0.24 (0.18-0.20) | 0.23-0.28 (0.21-0.22) | 0.57 (0.58) | 0.15 (0.23) |
| tropical | 0.20 / 0.29 (0.51-0.53 / 0.71) | 0.25 / 0.34 (0.36 / 0.58) | 0.33-0.37 (0.15-0.17) | 0.45-0.47 (0.19-0.21) | 0.69 (0.58) | 0.43 (0.49) |

## 5. Cost (GPU at High)

**Method (new):** in-process A/B against main's crowns. `scenario_run.gd` got
a `-crowns` toggle: it generates main's meshes (`VegetationMeshGen.legacy`)
once before the first timed segment and swaps every vegetation MultiMesh's
mesh to main's for that species, variant and LOD (shadow casters and hulls
included; impostors stay the new bake). New and main crowns are thus compared
on the same instances, in the same process and thermal state, interleaved
(base, noveg, main, ... per viewpoint and round). Vegetation cost = segment
median minus the no-vegetation median of the same view and round.
Unattended 800x450 window (render 1600x900), High, every segment with drawn
frames (46-91).

| scenario (commit 158f5af) | vegetation cost new / main, median of 12 pairs | per view | frame main / new | load (1 min) |
|---|---|---|---|---|
| walk (40 / 140 / 260 m) | **x1.016** (mean 1.065, sd 0.31; the 260 m view had frame-time spikes of +10-18 ms in 2 of 4 rounds) | 1.016 / 0.997 / 1.139 | 0.993 | 1.7-2.1 |
| forest (100 / 500 / 900 m) | **x0.997** (first round dropped: x0.994) | 0.980 / 1.137 / 0.983 | 1.000 | 2.1-2.25 |

The same comparison one revision earlier (more cards, lighter cores) gave walk
x1.016 too (sd 0.068). Tiers (frame with the tier hidden / new base): walk
LOD0 0.945 new vs 0.973 main-crowns, LOD1 0.853 vs 0.846; forest LOD1 0.845 vs
0.827 (main's LOD1 costs more there). Draw calls and primitives are the same
within 1 % (walk 3,315 vs 3,281 draws, 3.24 M primitives each; forest 3,029 vs
3,038, 3.17 vs 3.27 M).

Verdict: the forest is at main's cost; the walk is 1.6 % above it, which is
inside the noise of this method but not at or below main, so it does not meet
"must not rise": **FAIL (small)**. The LOD0 tier is the difference (the
clustered LOD0 crowns cost ~3 % of the walk frame more than main's at 40 m;
LOD1 and shadows are equal or cheaper).

Measured after `158f5af`: the cluster cores' darker AO (no cost change) and
the harder silhouette dissolve (`46b67ba`; a little less core occlusion, not
measured), and the leaf recolour (no cost change).

How it got there (cross-process vegetation shares are noisier: the non-vegetation
frame drifted 14 % between two processes of this day): the first clustered
version cost walk 48.3 % of the frame vs main 42.7 % (LOD0 tier 8.1 % vs 0.7 %):
cards without an occluder behind them. Per-cluster cores as early occluders
(47.2 %), sparser LOD1 cards with larger cores, a third of the cards in the
shadow caster (45.9 %), then the in-process comparison above.

## 6. Far trees (`veg_specimen.gd lodcmp`, final code, launch 12)

Impostor / LOD1, 180 m, dark backdrop: luma side 0.74 (oak), 0.76 (spruce,
unchanged code), 0.81-0.98 (birch, beech, alder, tropical), 1.00-1.15
(shrubs, pine, palm); coverage 0.95-1.18 (palm 1.39, was 1.66). 35 degrees up:
luma 0.83-1.10, coverage 0.86-1.12. #44 reported luma 0.83-1.22 and coverage
0.83-1.07 (palm 1.66). Spruce, whose meshes and impostor did not change,
measured 0.88 in #44 and 0.74-0.76 in both runs here, so part of the low oak
value is this scene's offset; oak at eye level is still the weakest match
(its baked frames carry the dark cluster cores). PASS with that caveat.

## 7. Captures (`docs/screenshots/veg-leafy/`)

| file | camera (tool) | judgement against the references |
|---|---|---|
| lineup_summer | veg_specimen front@full (camera of veg-far/lineup_summer, every card as there) | no lollipops: oak and tropical fork into heavy limbs under wide clustered crowns, beech and alder are stacks of leafy masses with sky between them, birch an airy crown on arching laterals; palm with frond texture |
| lineup_summer_high | veg_specimen front@high (High's crown density) | the same shapes, thinner: dark cluster cores show inside oak, beech and tropical crowns |
| lineup_winter | veg_specimen front@winter | oak and tropical show their branching clearly; **taken before the leaf recolour**: beech, alder and hazel still hold green leaves here (the winter test read the olive scan as stems; fixed in `46b67ba`, verified headless only, stem share 0.25-0.35 -> 0.06-0.09) |
| oak_close_high | veg_specimen close@high | limbs and clusters readable; dark round core lumps inside the clusters |
| broadleaf_close | ground_capture veg_broadleaf_close (veg_capture's broadleaf_close camera, suburb:7) | trunk forking into limbs, wide irregular crowns, lower crown base; dark round lumps inside the crowns (cores at High) |
| meadow, forest_edge | ground_capture suburb:7 | crowns at the edge are now lumpy masses with gaps instead of smooth dark ovals, but read "polka-dotted": dark core balls in each crown |
| aerial | ground_capture veg_aerial (veg_capture's aerial camera) | lumpier, wider broadleaf canopy, closer to reference 2's masses; individual crowns less distinct than on main |
| forest_interior | ground_capture veg_forest_interior (veg_capture's forest camera, forest:7) | branching and leaf clusters overhead instead of flat blobs with dithered edges, but small dark round cores show between thinned cards: a different artefact, not the leaf layers of reference 1 |
| lod_transition | ground_capture veg_lod_transition | conifers in view: unchanged |

## 8. Honest view against the references

Closer on structure, not yet there on foliage:

- What improved: crowns are no longer an oval on a pole; trunks fork into
  visible limbs, open-grown oaks and tropical trees are low, wide and lumpy,
  beech / alder read as stacked masses, birch as an airy arching crown; palms
  have fronds; outlines are irregular with sky between masses. Mid-distance
  crowns (meadow, aerial) are lumps rather than smooth shapes.
- What is short: at High the clusters are too thinly carded, so their cores
  read as **dark round balls** (forest interior, meadow, close views). Real
  clusters (reference 2) are lit leaf clumps over continuous dark depth, not
  separate spheres. The leaf surface is still made of a few hundred large
  cards, so up close crowns look like cut-out sprays rather than dense leaves.
  The forest interior is lighter and more open than reference 1's.
- Next steps (each trades cost): (a) no LOD0 cores, outer clusters never
  thinned, ~25 % fewer cards overall (no balls; LOD0 cost likely up without
  occluders: measure with the `-crowns` A/B); (b) one deep crown hull behind
  all clusters at LOD0 (dark depth between masses instead of per-cluster balls;
  outline gaps stay); (c) texture the cluster cores with the leaf atlas per
  quad so they read as leaves.

## 9. Tests

New: `test_crown_built_from_clusters` (count, size spread, spacing, cards per
cluster), `test_crown_masses_outline_and_hidden_core` (VegRender metrics: core
seen first < 0.3 from the side and from below at full density, gaps 0.12-0.6,
concavity >= 0.18), `test_crown_proportions_per_species` (crown base and width
ranges per species, all variants), `test_trunk_divides_into_heavy_limbs`,
`test_leaf_cluster_atlas_dense_and_sources_pinned` (beech cluster coverage >
0.5, atlas per species, every build.py source pinned by URL + SHA-256),
`test_impostor_key_covers_atlas_pixels`. Changed: `test_assets_present_and_licensed`
(6 atlases), `test_alpha_mips_preserve_coverage` and `test_cards_at_real_scale`
(all 6 atlases), `test_crown_coverage` (fill >= 0.45 for clustered crowns:
the gaps are intended), `test_winter_twigs_present` (beech and palm atlases;
leaves not read as stems: stem share < 15 %).

`tools/test_godot.sh`: 253 passed before the last two test additions;
vegetation suite 34 passed after them; full `tools/test.sh` result in the PR.

## 10. Windowed launches (budget 12, all unattended, scratch HOME)

1 specimen (early code), 2 forest capture that hung (the worktree had no
built core; killed, wasted), 3 forest capture (intermediate code), 4-7 walk
A/B branch / main / branch / branch (cross-process, intermediate code), 8 walk
in-process A/B vs main crowns, 9 walk final in-process A/B (+ aerial),
10 forest final in-process A/B (+ forest shots, before the core recolour),
11 ground_capture: meadow, forest_edge, aerial, broadleaf_close, then the
forest world in the same launch (forest_interior, lod_transition), 12 specimen
line-ups, close, lodcmp, winter. No launch was contended. 12 of 12 used.

## 11. Not verified

- Walk / forest cost after `158f5af` (core silhouette dissolve; expected
  within noise, not measured).
- Winter line-up with the recoloured beech / palm leaves (fixed and tested
  headless; the capture predates it).
- Medium / Low / Ultra cost; desktop GPUs; Windows / Linux.
- The impostor match is measured windowed only (`lodcmp`).
