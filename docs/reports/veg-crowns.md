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
- **GPU cost at High: see §5** (walk measured on a quiet machine before the
  measuring had to stop; forest partly UNVERIFIED).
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
   and from above), not evenly along the limbs. Palm: a curved trunk and
   arching pinnate fronds (rows of leaf sprays on both sides of the rachis).
6. **Crown core**: a dark, opaque-but-holed lathe hull (96 triangles) at
   `core` x the measured envelope radius, textured with the species' own leaf
   atlas at real leaf size (wrapped into the branch cell, alpha threshold
   lowered so it is mostly closed with leaf-shaped holes). It fills the gaps
   between shell cards: through a gap one sees deeper, darker leaves instead
   of sky and limbs. Deciduous cores thin out (dithered) with leaf fall.
7. **Depth-in-crown shading**: the foliage envelope is measured from the
   generated cards (85th-percentile radius per height ring and sector, the
   highest foliage per XZ cell); vertex AO = depth in the crown (min of the
   radial depth and the depth below the crown top), so the shell is lit and
   the interior dark; card normals blend the envelope normal (outwards,
   turning up near the top) with the card's own.

LOD1 is built from the same skeleton (every n-th branch / twig card grown
about its centre, trunk and some limbs, the same core), so the silhouette
does not change at the 60 m switch.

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
  `INSTANCE_CUSTOM.w` = variant + 1 (impostors pick the variant's baked
  column; 0 = no variant). Near shadows: the shadows-only second instance of
  each LOD1 MultiMesh (as before). Mid-range shadows: one crown hull per
  species built around all variants.
- Rejected after measuring: a single LOD1 mesh holding all four variants whose
  shader collapses the other variants' vertices (no extra draw calls). The
  walk's primitives went 4.1 M -> 9.8 M (collapsed vertices are still
  transformed and submitted); kept only as a diagnosis switch
  (`VegetationSystem.lod1_merged_variants`). Per-variant shadow hulls in one
  mesh were dropped for the same reason.
- Impostors: the four variants are baked side by side into one texture.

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
| oak | 3,544 / 1,008 | 3,444 / 1,046 | 3,538 / 1,084 | 3,506 / 1,094 | 104 | 4,500 / 1,080 |
| spruce | 4,320 / 908 | 4,972 / 1,100 | 2,920 / 692 | 3,024 / 688 | 104 | 4,724 / 992 |
| birch | 4,062 / 1,124 | 3,586 / 1,076 | 3,754 / 1,096 | 3,400 / 928 | 104 | 3,240 / 820 |
| pine | 4,240 / 928 | 3,982 / 876 | 4,186 / 916 | 4,008 / 876 | 104 | 3,340 / 544 |
| beech | 3,858 / 1,072 | 3,732 / 1,048 | 4,132 / 1,188 | 3,734 / 1,092 | 104 | (oak) |
| alder | 4,614 / 936 | 3,814 / 992 | 4,272 / 1,088 | 3,974 / 1,136 | 104 | (oak) |
| tropical | 3,842 / 1,200 | 3,846 / 976 | 3,880 / 1,096 | 4,012 / 1,024 | 104 | (oak) |
| palm | 1,024 / 208 | 1,024 / 208 | 920 / 188 | 1,088 / 224 | 104 | (oak) |
| hazel | 1,274 / 288 | 1,398 / 312 | 1,234 / 288 | 1,206 / 272 | 96 | 624 / 204 |
| juniper | 976 / 260 | 1,168 / 288 | 1,086 / 268 | 1,086 / 284 | 96 | (hazel) |
| willow | 730 / 212 | 716 / 180 | 780 / 188 | 674 / 188 | 96 | (hazel) |
| tropical_shrub | 934 / 236 | 920 / 244 | 974 / 232 | 960 / 232 | 96 | (hazel) |

### Startup and memory (headless, `VegetationLibrary.create_default`)

Main: 212-224 ms (2 runs). This branch: first start (generate + write the
cache) 937-1,083 ms (load 4-8); later starts (cache) 242-250 ms. Vegetation
mesh data (vertex + index bytes, uncompressed estimate): 2.0 MB in 21 meshes
-> 16.4 MB in 121 meshes; cache file 8.3 MB on disk.

### GPU at High

GPU_SECTION
