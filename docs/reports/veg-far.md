# Vegetation realism, step 4: far trees, crown cores, forest interior, forest cost

Branch `feat/veg-far`, 2026-12-02. Status words: PASS / FAIL / BLOCKED /
UNVERIFIED; numbers only from executed runs. Targets: the owner's two
reference videos (Toni Macaroni's Godot forest showcase: haze-blue forested
slopes, dark green crowns; reference 2: lumpy dark broadleaf masses at a
meadow edge, a continuous canopy to the distance). Before = main `5a7eeb5`
(PR #43), captures `docs/screenshots/veg-crowns/`; after =
`docs/screenshots/veg-far/` (same cameras).

## 1. Result

__RESULT__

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
  and 40 degrees up, blended by the view elevation (an elevation-only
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

__LODCMP__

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

__COST__

## 6. Captures (`docs/screenshots/veg-far/`, High, same cameras as veg-crowns)

__CAPTURES__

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

`tools/test_godot.sh` (headless, HOME pointed at a scratch directory, see §9):
__TESTS__

## 8. Honest view against the references

__HONEST__

## 9. Not verified / notes

__NOTES__
