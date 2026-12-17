# Vegetation realism, step 5: branching and leaf-cluster crowns

Three PRs, 2026-12-02 to 2026-12-12. Status words: PASS / FAIL / UNVERIFIED; numbers only from
executed runs. Targets: the owner's two reference videos (reference 1: Toni
Macaroni's Godot forest showcase; reference 2: dark lumpy broadleaf masses at a
meadow edge).

- **Part C (current, `fix/veg-crown-shading`)**: masses shaded by the crown
  (one lit side, one shaded side), bent and varied quads, a filled interior,
  real-size leaves, deeper blue-green tints, a darker forest interior.
  [C10](#c10-crown-tops-and-forest-shade-2026-12-12) supersedes the C8
  colour and C9 impostor measurements. The five broadleaf crowns passed
  the brightness and coverage checks twice at both elevations. High
  vegetation cost passed the 2b85abd target. The visual reference
  remains unmet.
- Part B (PR #46, main `13ceae0`): every foliage cluster is a few
  large intersecting quads of a dense leaf-cluster scan; no crown cores; limbs
  hidden in foliage. The Part B captures remain in the tree of 13ceae0.
- Part A (PR #45, main `2b85abd`, kept below for the record): the branching,
  proportions and cluster placement this builds on; at High its thinned
  clusters showed their cores as dark balls and long bare limbs.

## C0. Review round (after the first Part C captures)

The first Part C crowns read as near-black silhouettes in the specimen scene
(backlit line-up, oak close-up). Changes:

- Crown-shaded quads: Godot flips NORMAL on back faces of a double-sided
  material; it is now undone for them as for the cards (both sides keep the
  crown normal). Crown normal leans up (+0.45 x UP, as the cards' crown
  normal). Baked crown AO milder (crown_ao^0.6, underside x0.82); floor 0.35
  under depth AO x canopy occlusion x underside; transmission x1 in the open
  (x0.35 under a full canopy); a daylight-scaled sky fill (EMISSION = albedo x
  0.09 x ur_daylight x (0.5..1 by AO), faded 80 % under a canopy).
- Tropical: shell probe 10 dirs x 6 rings, 8 inner dirs, masses x0.7-1.35:
  no see-through hole in any of the 4 variants (headless fill 0.83-0.88),
  within the triangle budget (LOD0 4676-4856 of 5000).
- Cost cuts applied up front: inner rings 3 -> 2 (alder keeps 3: centre fill),
  no inner masses at LOD1.
- Impostor gains after the fill: oak 0.86, birch 0.76, beech 0.74, alder 0.65,
  tropical 0.41.
- Tests: shaded / lit displayed luminance of an isolated tree, all 4 variants
  of the 5 crown-shaded species, sun-side view 0.3-0.7 and backlit view
  0.3-0.8 (measured 0.50-0.66 and 0.60-0.75; shading ratio 0.07-0.28; fill 0.81-0.92; the CPU render has no shadow maps,
  so it reads the shaded side lighter than the game).

Measured (windowed, 6 launches):

| | Status |
|---|---|
| Specimen line-up / oak close / oak stand | Review round: shaded sides dark green, not black. Completion round (C8): still so with the specimen's own sky fill 0.2 (specimen_close / front / stand, launch C8-4) |
| In-world (forest_edge, meadow, aerial, broadleaf_close) | Review round: overshoot (lighter, flatter). Completion round: fixed in part (C8): darker and more contrasted than the review round in every view (forest_edge shaded p10 29.4 -> 18.3, meadow 17.6 -> 11.5, broadleaf_close p50 63.6 -> 39.3), still lighter than the first Part C captures, whose darkness came largely from the back-face normal bug; aerial depth only slightly recovered (mean 47.2 -> 43.0, first Part C 28.6) |
| lodcmp | Review round: FAIL / UNVERIFIED. Completion round: eye-level luma inside the 0.85-1.2 band for all five changed species (0.97-1.17), but within the run-to-run offset of about +-0.15 seen on the unchanged control species (oak 1.15 and tropical 1.17 are inside that noise of failing); beech at 35 degrees 1.24, out of band (35 degrees 1.10-1.24); cover 0.98 / 0.93 / 0.98 for oak / birch / tropical, beech 0.71, alder 0.76 (FAIL by the tool's metric; C8) |
| GPU cost, walk and forest | UNVERIFIED in both rounds. Completion round: no window with 1-minute load below 4 in 45 minutes of polling (load 5.2-193; C8); no cost run started |
| forest_interior, lod_transition captures | Retaken in the completion round (C8) |

## C1. Result (Part C)

| Fault (priority order) | Change | Status |
|---|---|---|
| 1. Masses lit as boxes | Cluster quads take crown-ellipsoid normals (0.72) blended with the mass normal and a little quad normal, no normal map; AO from depth in the crown and darker underside (`_shape_crown_quad`); far-half culling by the crown direction in the tangent (UV2.y flag +16) | PASS headless: shading ratio (mass-scale / crown-scale luminance) 0.07-0.26 on 4 variants x 5 species (C8), main 13ceae0 0.35-0.90. In-world: lit and shaded sides read (aerial, broadleaf_close). Specimen: shaded sides dark green, not black (C8) |
| 2. Flat plates, sheen, uniform round masses | Matte (rough 1, spec 0), backlight x0.7 (x0.45 more under a stand); mass radius x0.5-1.35, aspect 0.75-1.35, random tilt +-0.4 rad, dome bend; edge-on fade cut by leaf-scale noise; lobed, feathered leaf-cluster cells | Partial: no sheen, varied masses; lit patches still read as flat plates up close |
| 3. Hollow crowns | Inner probe layer (3 rings x 6 dirs at 25-55 % of the envelope) adds inner masses where the centre is open | PASS headless: centre-third fill 0.70-0.97 at High (test >= 0.7) |
| 4. Colour, leaf size | Tints deeper and bluer, warmer alternates (lit tips); leaf-cluster cells at real leaf size (cells 2.4-3.8 m, leaf_scale_max 1.3); impostor gains retuned | Colour: lit tops still yellow-green in-world (C8); impostor luma in band at eye level (0.97-1.17) but within run-to-run noise, beech 1.24 at 35 degrees (C8); cover FAIL for beech / alder (0.71 / 0.76) |
| 5. Forest interior too bright | Canopy sky occlusion 0.62 -> 0.72; crown-shaded quads take it up to the crown top; less transmission inside stands; LOD2 shadow caster = the horizontal quad of each mass, never dissolved | FAIL against the reference: undersides seen from below still lit green; forest_interior (C8) mean luma 45.4 vs 37.0 in the first Part C capture |

## C2. Headless metrics (VegRender, High density, side sun)

| species | quad area A0 / A1 / shadow (m^2, proxy) new | 13ceae0 | 2b85abd | shading ratio new | centre fill |
|---|---|---|---|---|---|
| oak | 873 / 527 / 155 | 823 / 735 / 436 | 352 / 397 / 108 | 0.16-0.25 | 0.81-0.93 |
| beech | 867 / 597 / 162 | 893 / 803 / 397 | 328 / 345 / 121 | 0.11-0.13 | 0.80-0.89 |
| birch | 258 / 190 / 50 | 233 / 226 / 136 | 138 / 134 / 58 | 0.10-0.11 | 0.87-0.88 |
| alder | 306 / 227 / 71 | 290 / 282 / 182 | 248 / 235 / 85 | 0.11-0.12 | 0.81-0.87 |
| tropical | 1270 / 843 / 242 | 1321 / 1165 / 683 | 427 / 398 / 168 | 0.13-0.24 | 0.81-0.97 |

(Area proxy: visible quad area from two side views, thinned as High draws it;
it does not predict GPU cost across generations: 13ceae0 measured cheaper than
2b85abd in Part B at more than twice the area.)

## C3. Far trees (`veg_specimen.gd lodcmp`, launch 7, before the gain retune)

Impostor / LOD1 luma (1 deg view; 35 deg view): oak 1.19; 1.51, birch 1.34; 1.59,
beech 1.44; 1.94, alder 1.65; 1.94, tropical 2.07; 2.41: FAIL. Cover 0.82-0.99
(beech 0.82 at 1 deg: FAIL by 0.03). The gains were then set from the geometric
mean of both views (oak 0.75, birch 0.68, beech 0.6, alder 0.56, tropical 0.38),
which predicts 0.86-1.16 for every changed species; not re-rendered: UNVERIFIED.
Unchanged species stay in range (spruce 0.77 at 1 deg was already so on main).

## C4. Cost (in-process `-crowns1` / `-crowns3` A/B, walk, High)

UNVERIFIED. All three walk runs were contended by other processes on the
machine (a Go test loop; load 15-47 during the runs while each started below
5): launch 1 (load 47 at start), launch 5 (new relative frame time 1.0, no
vegetation 0.787, 2b85abd crowns 0.953, 13ceae0 crowns 0.825; load 35 at the
end), launch 6 (13ceae0 crowns 0.700, below no vegetation 0.848: noise). Per
segment ratios range from 0.6 to 30. Two retries were used; the forest A/B was
not run. Taken at face value, launch 5 says the new crowns cost ~1.3x 2b85abd's
on the walk: treat the cost gate as not met until re-measured on a quiet machine.

## C5. Against the references

Reference 2 (dark lumpy broadleaf masses at a meadow edge): crowns now read as
volumes with a lit top side and deep shaded side, and the colour is close; still
short of it: lit patches show as flat plates up close, no aerial haze on the
far canopy, and seen from below inside a forest the undersides are lit green
where the reference's interiors are dark. Reference 1 (forest showcase): the
meadow and edge read similar in structure; its conifers and mixed stands are not
part of this step.

## C6. Tests

New `test_crown_shaded_as_one_tree_no_hollow_centre` (shading ratio < 0.3,
crown spread > 0.02, centre-third fill >= 0.7, matte quads); flag decoding of
+24 cluster quads; cell size up to 4 m. `tools/test_godot.sh`: 256 passed.

## C7. Windowed launches (budget 8, all used)

1 walk A/B (contended), 2 specimen (window occluded mid-run: lodcmp lost),
3 in-world look, 4 in-world look, 5 walk A/B retry (contended), 6 walk A/B
retry (contended), 7 lodcmp + specimen, 8 final in-world captures.

## C8. Completion round (2026-12-03)

Four open items. Every number below is from a run in this round, except the
"first Part C" and "review round" comparison columns, which are measured on
the earlier commits' captures.

| Item | Status | Measured |
|---|---|---|
| 1. In-world overshoot, settings that work in both scenes | PASS for the overshoot (darker than the review round in every in-world view; specimen shaded sides green, not black); FAIL against reference 2 (lit tops yellow-green, forest undersides lit green) | below |
| 2. Impostor match | Luma not a plain PASS: eye-level luma inside the 0.85-1.2 band for all five changed species (0.97-1.17), but within the run-to-run offset of about +-0.15 seen on the unchanged control species (oak 1.15 and tropical 1.17 are inside that noise of failing); beech at 35 degrees 1.24, out of band; cover FAIL for beech (0.71) and alder (0.76) at eye level by the tool's metric | below |
| 3. Captures | Retaken, all 10 files of this part (lineup_winter unchanged) | below |
| 4. GPU cost at High | UNVERIFIED: no quiet window | below |

**What changed (old -> new).**

- Sky fill: a constant (0.09 x daylight) -> the global `ur_foliage_fill` x daylight,
  an environment property: the sky light that environment's ambient does not
  already bring to the shaded side. Game default (`project.godot`) **0.0**: the
  game's sky ambient is strong: fill 0.06 lifted forest_edge's shaded masses
  (p10 23.2 -> 27.0, launch 1) back towards the overshoot. The specimen scene (plain
  ProceduralSky, far dimmer ambient) sets **0.2** (`veg_specimen.gd`
  SPECIMEN_FILL); its lodcmp runs with the game's value, so the far-tree match
  is measured as the game lights LOD1. Not measured from the probe per frame:
  a per-environment constant.
- Crown normal up-lean `CROWN_UP` 0.45 -> **0.2** (mesh).
- Crown AO exponent 0.6 -> **0.8** (`CROWN_AO_POW`), underside 0.82 -> **0.76** (mesh).
- Crown-shaded quads' transmission x1 -> **x0.6** in the open (material
  uniform `crown_backlight`), AO floor 0.35 -> **0.25** (`crown_ao_floor`;
  `VegRender` mirrors it).
- Impostor gains oak 0.86 -> **0.72**, birch 0.76 -> **0.63**, beech 0.74 ->
  **0.62**, alder 0.65 -> **0.57**, tropical 0.41 -> **0.33** (from the
  geometric mean of the measured eye-level and 35-degree ratios, launch 3).
- Tools: `ground_capture.gd looks=<fill/backlight/floor,..>` takes each shot
  again per look variant; `veg_specimen.gd <view>@fill<v>`.

**Item 1, in-world look.** Luma (sRGB, Rec.709) of the foliage-coloured pixels
of each view: p10 = the shaded masses, p50, p90 = the lit tops.

| view | first Part C (626637a) | review round (bd1d723) | completion round |
|---|---|---|---|
| forest_edge (upper 55 %) | p10 13.5, p50 27.9, p90/p10 8.6 | 29.4, 43.4, 4.3 | **18.3, 30.8, 6.6** |
| meadow (upper 55 %) | (not kept) | 17.6, 30.2, 6.7 | **11.5, 24.3, 9.9** |
| aerial (canopy) | mean 28.6, p50 14.7 | 47.2, 44.5 | **43.0, 37.3** |
| broadleaf_close (upper 60 %) | (not kept) | 13.9, 63.6 | **8.2, 39.3** |
| forest_interior | mean 37.0 | (not retaken) | **45.4** |

Look variants in one launch (launch 2): transmission 1.0 -> 0.5 and floor
0.35 -> 0.2 move forest_edge p10 23.2 -> 17.5 and leave the aerial unchanged
(it is lit tops). The first Part C captures
were darker most likely because Godot's back-face normal flip lit half the quads
from the wrong side (fixed in the review round), so they are not the target;
the aerial's remaining lightness is the sunlit tops, which none of these
knobs touches.

Headless (`test_crown_shaded_as_one_tree_no_hollow_centre`, 4 variants x 5
species, thresholds unchanged; VegRender now scales transmission by
CROWN_BACKLIGHT on crown-shaded quads and takes the backlight and the AO floor
from the constants the materials are set from): shaded / lit side 0.33-0.47
(the test's reference range 0.35-0.5; band 0.3-0.7), backlit 0.45-0.65,
shading ratio 0.07-0.26, centre
fill 0.75-0.97. A headless sweep (lean 0 / 0.2 / 0.3 / 0.45 x fill 0-0.09)
moved the side ratio by at most 0.1: the CPU render has no shadows or sky
probe, so it could not choose the values; the windowed views did.

**Item 2, impostor match** (`veg_specimen.gd lodcmp,lodcmp_hi`, launch 4, gains
above; impostor / LOD1 luma, eye level / 35 degrees; cover eye level / 35):

| species | luma | cover |
|---|---|---|
| oak | 1.15 / 1.10 | 0.98 / 0.99 |
| birch | 1.13 / 1.13 | 0.93 / 0.95 |
| beech | 0.97 / **1.24** | **0.71** / 0.93 |
| alder | 1.03 / 1.12 | **0.76** / 0.97 |
| tropical | 1.17 / 1.19 | 0.98 / 1.00 |
| control: spruce, pine, hazel (unchanged) | 0.80, 1.16, 1.15 / 0.84, 1.13, 0.98 | 1.05, 0.96, 1.02 / 0.96, 0.85, 0.97 |

The same controls read 0.95, 1.36, 1.30 at eye level in launch 3 with the same
code for them: the eye-level reading carries a run-to-run offset of about
0.15. The gain cut of 12-20 % moved the broadleaf ratios by 8-12 % at eye
level and 0-3 % at 35 degrees: luma follows the gain weakly (not
investigated).
Cover: the tool counts pixels that differ from the empty scene by more than 18
(sum of RGB) against a very dark backdrop; beech's and alder's impostor
interiors are a flatter, greyer dark green than LOD1's lit-top / dark-bottom
crown, so part of them falls under that threshold. On the saved JPEGs a
threshold of 8 gives beech 0.95, alder 0.96 (12: 0.89, 0.90): the silhouettes
match; what is short is the impostor's crown contrast. Recorded as FAIL by the
tool's metric; not fixed (the impostor's normal / AO bake would need more
contrast).

**Item 3, captures** (`docs/screenshots/veg-leafy/`, all from commit c4e6eb9's
code; ground_capture `suburb:7`, `then=forest:7`, VegShots cameras; specimen
at 1280 px). What they show:

- lineup_summer_high, lineup_summer: broadleaf crowns as lumpy masses, dark
  green with a lit upper side, not black; spruce a near-black spire
  (unchanged species); tropical the darkest broadleaf crown.
- oak_close_high: lit upper masses mid-green, the lower crown dark green with
  leaf texture visible (the review round's lower crown was near black);
  thin dark twig lines cross the masses.
- oak_stand_high: dense dark canopy; lit masses still show straight quad
  edges and read as flat plates; black twig strokes on the surface and a black
  triangular stroke near the centre bottom.
- forest_edge: crowns darker than the review round with lit clumps on top;
  the upper canopy is still a light yellow-green, and less clumped and dark
  than reference 2.
- meadow: dark crowns behind the meadow, lit tops lime green; reads as a
  forest edge, colour lighter / yellower than reference 2.
- aerial: crowns read as separate rounded masses with lit tops and shaded
  sides; the lit tops are a pale yellow-green; mid-distance canopy (LOD1 /
  impostors) slightly lighter than the near crowns; no aerial haze.
- broadleaf_close: masses with deep shaded sides, but the lit masses are flat
  bright yellow-green plates with hard, straight-edged shadow wedges.
- forest_interior: crown undersides seen from below are lit bright green
  (FAIL against reference 1's dark interior); birch trunks bright white.
- lod_transition: the camera (VegShots, 248 m) sits inside a card-foliage
  crown (not a Part C species); far forest a flat green band; little to
  judge about the LOD switch (the heading differs from the earlier file:
  VegShots picks it from the loaded trees).

**Item 4, GPU cost.** UNVERIFIED. The machine was polled every 2.5 minutes
(and every 20 s at the end) from 02:08 to 02:53 for a 1-minute load below 4:
118, 126, 95, 117, 43, 14, 14, 9.2, 9.3, 8.1, 6.4, 7.4, 10.8, 6.0, 7.2, 7.6,
9.9 (lowest sample 5.15 at 02:43); the load rose to 193 right after.
No cost run was started, so no number is reported; the review round's face
value (~1.3x 2b85abd on the walk, contended) stays unconfirmed. This round's
changes are normals, AO values and two shader constants: no geometry or
draw-call change.

**Tests.** `tools/test_godot.sh test_vegetation`: 34 passed. `tools/test.sh`:
all checks passed (Godot 256 passed, 0 failed), on the fourth attempt with
`GOFLAGS=-p=2 GODOT_TEST_TIMEOUT=2400`. Earlier attempts failed on the loaded
machine only: twice `core/cabi TestNativeHostServesRealEngine` (180 s timeout
waiting for WorldInfo at load ~120; passes alone in 82 s; no Go code changed
in this PR), once the Godot suite's 900 s limit (255 of 256 passed when cut).

**Windowed launches (budget 8, used 6; all unattended, scratch HOME):**
1 ground_capture suburb, fill variants (broadleaf_close not drawn: window
covered); 2 ground_capture suburb + forest, 4 look variants (all drawn);
3 specimen look variants + lodcmp (gains before retune); 4 lodcmp after
retune + final specimen captures; 5 final in-world captures (lod_transition
not drawn: window covered); 6 lod_transition. Load during them 13-193 (the
reason no cost run was made). The eye-level lodcmp offset between launches 3
and 4 (controls 0.15 lower) is unexplained.

## C9. Matching the LOD switch (2026-12-12)

**PASS for the five crown-shaded species.** On the M2 with Godot 4.5.2
Forward+ and Metal, the original eye-level beech and alder coverage failures
reproduced at 0.71 and 0.76. The corrected bake measured 0.99 and 1.03 on
the first comparison. The backdrop, camera and RGB difference threshold
(sum > 18) are unchanged. This measures visible contrast against the
backdrop, including how much of a dark crown remains distinguishable.

The bake ran in an unshaded viewport that still applied ambient occlusion
(AO) and sRGB encoding. A temporary constant-output probe writing
`(0.25, 0.50, 0.75)` to the normal pass produced values up to about
`(137, 188, 225)` and darkened inside the canopy. With AO set to 1, emission
cleared and the sRGB transform cancelled, every fully opaque atlas pixel
read `(64, 127, 191)`. The normal texture is sampled as linear data.

The bake now applies those corrections to the data pass and stores unlit
albedo in the colour pass. A Lambert azimuthal equal-area projection keeps
the sign of the view-space normal in the existing two channels. Mirrored
instances mirror the normal as well. Orthographic bake rays are parallel
across all four variants. The crown flag in instance data selects the same
matte finish, transmission and AO floor used at LOD1. This removes the five
species brightness adjustments. Fine evergreen foliage retains a shared
1.3 multiplier. The mesh and impostor caches both invalidate on upgrade.

### Rendered regression

Two successive comparisons in one launch on `d71e82e` at 180 m, variant 0.
Each entry gives the first and second impostor / LOD1 ratios. The later
limb fix only affects LOD0. `lodcheck` exits nonzero if frames are missing,
luma is outside 0.85–1.20 or coverage is below 0.85 for a crown-shaded tree.

| Tree | Eye-level luma | Eye-level cover | 35° luma | 35° cover |
|---|---|---|---|---|
| Oak | 0.99 / 1.03 | 1.02 / 1.04 | 0.99 / 1.02 | 1.00 / 1.01 |
| Birch | 1.02 / 1.08 | 0.99 / 1.01 | 1.04 / 1.08 | 0.95 / 0.97 |
| Beech | 0.99 / 1.04 | 0.99 / 1.01 | 1.06 / 1.08 | 0.94 / 0.94 |
| Alder | 0.99 / 1.06 | 1.03 / 1.05 | 0.99 / 1.01 | 0.97 / 0.98 |
| Tropical | 0.98 / 1.07 | 0.98 / 1.00 | 1.07 / 1.09 | 1.01 / 1.01 |

The other seven species use the same data conversion. Their results remain
diagnostic. Hazel and pine reached 1.28 eye-level luma on the repeat. Palm
and dwarf willow had 35° coverage below 0.85 in both comparisons. The C8
issues with bright tops and flat patches up close remain open.

Run from the repository root with `GODOT` pointing to Godot 4.5.2.

```sh
scratch="$(mktemp -d)"
HOME="$scratch" ULTRAREAL_SAVE_ROOT="$scratch/saves" ULTRAREAL_UNATTENDED=1 \
  "$GODOT" --log-file "$scratch/specimen.log" --path game --windowed --resolution 800x450 \
  -s res://devtools/veg_specimen.gd -- "$scratch/shots" lodcheck,lodcheck@repeat,atlas summer 1600 </dev/null
```

### Near branches

The LOD0 filter treated small leaf clusters covering bare limbs as inner
crown masses. It dropped one of their two crossed cards. The regression
`test_limb_covers_keep_both_cards_only_at_lod0` observed 487 cards instead
of 530 for oak seed 101 before the fix. All 530 now render at full density.
LOD1 and the shadow mesh still omit these clusters. All 35 headless
vegetation tests passed, including the per-variant triangle budgets.

### High preset timing

The A/B profiler counted 2,553 steady frames across 48 walk segments on
`b908cd7`. The window stayed drawable, but system load exceeded the
profiler threshold of 12. Seven of twelve 2b85abd baseline comparisons
had a negative denominator. GPU cost remains **UNVERIFIED**. See the
[walk benchmark](../../BENCHMARKS.md#high-neighbourhood-walk-with-crown-shading-2026-12-12).

## C10. Crown tops and forest shade (2026-12-12)

### Close geometry

All six vertices of a leaf-cluster card used to lie on its rim. Bending
only the rim left two broad, nearly flat triangles through the centre.
At LOD0, exposed horizontal cards in the upper third of the crown now
have a seventh vertex at the mean position and UV of the rim. The six
triangles meet there. The existing bend pulls the rim back around it.
The other cards keep four triangles. LOD1 and both shadow meshes keep
their geometry. Mesh cache version 4 rebuilds old exports on first use.

Giving every outer horizontal card a centre cost 5,076 and 5,034
triangles on two tropical variants. Restricting it to the upper third
keeps all four variants of all five species inside the original 5,000
triangle budget. The maxima from `veg_stats.gd` are 4,818 oak, 3,902
birch, 4,348 beech, 4,208 alder and 4,988 tropical.
`test_crown_top_dome_keeps_uv_and_winding` checks both orientations
of an oak card, including centre relief above 10% of its length.

### Colour and lighting

The five broadleaf species now use less red and more blue in both tints.
To check the result, `VegRender.shading_metrics` averages visible leaf
colours in the brightest fifth of the blurred crown under its white sun.
These are linear ratios to green. The comparison holds the new mesh fixed
and changes just the tints.

| Metric across 20 variants at High | Previous tints | New tints |
|---|---|---|
| Red / green | 0.36–0.52 | 0.28–0.36 |
| Blue / green | 0.09–0.21 | 0.23–0.33 |

The colour regression bounds are local checks for a return of the yellow
cast. The reference videos have no calibrated colour target. The existing
tests also passed with the new tints. Mass / crown shading was 0.067–0.254,
centre fill 0.754–0.964, shaded / lit side 0.327–0.469 and backlit
0.443–0.645.

Near and distant crowns share the same sRGB backlight colour and
translucency. Previously the distant shader interpreted the colour
components directly as linear values. The shader also uses the existing
12 m stand average to decide whether neighbouring crowns can lower the
ambient light floor. A single tree can have high cover at its own trunk.
The headless colour test has no stand map. Only the world captures test
the appearance of that lighting.

### Metal verification

Two successive `lodcheck` comparisons on the code in `32794aa`, at
180 m and variant 0, passed the same limits as C9. Each cell gives the
first and second impostor / LOD1 ratios.

| Tree | Eye-level luma | Eye-level cover | 35° luma | 35° cover |
|---|---|---|---|---|
| Oak | 0.99 / 1.03 | 1.02 / 1.04 | 0.99 / 1.01 | 1.00 / 1.01 |
| Birch | 1.02 / 1.07 | 0.99 / 1.01 | 1.05 / 1.07 | 0.96 / 0.96 |
| Beech | 0.98 / 1.04 | 0.99 / 1.01 | 1.07 / 1.10 | 0.94 / 0.95 |
| Alder | 0.98 / 1.06 | 1.03 / 1.05 | 0.99 / 1.01 | 0.97 / 0.98 |
| Tropical | 0.98 / 1.07 | 0.98 / 1.00 | 1.07 / 1.09 | 1.01 / 1.01 |

Other species remain diagnostic. On the repeat, eye-level luma was
1.29 for hazel, 1.28 for pine and 1.22 for palm. At 35° the palm
covered 0.77 / 0.82 and dwarf willow 0.65 / 0.58 of LOD1. Pine
coverage was 0.84 / 0.86. These results fall outside the five-species
acceptance check.

Use the C9 command with the view list
`lodcheck,lodcheck@repeat,one_oak@high,stand_oak@high,top_oak@high,front@high`.
All 36 vegetation and nine unattended tests passed locally.

### In the game

The High world captures show cooler lit leaves and darker patches under
the canopy. In the upper 55% of the 1280 × 720 broadleaf close-up, mean
sRGB of the brightest fifth of green pixels changed from (133, 155, 65)
in C8 to (117, 158, 90). The same comparison at the forest edge went
from (109, 130, 79) to (105, 130, 91). Green here means G exceeds R and
B by more than 8. Brightness is Rec.709 luma on the JPEG values. The
mask changes with the scene and can include other plants.

In the forest interior, mean luma in a single 240 × 160 patch of shaded
leaves starting at (720, 220) fell from 22.9 on `bbca261` to 19.8 on
`32794aa`. Both captures used the same camera. This patch describes one
underside. Other leaves still catch strong light from below. In the
close-up, twig strokes and angular shadows are still visible. Reference
match remains **FAIL**. The existing screenshots in the repository are
from C8. Reproduce the new close-up and edge with the built native core
and the isolated environment from C9.

```sh
HOME="$scratch" ULTRAREAL_SAVE_ROOT="$scratch/saves" ULTRAREAL_UNATTENDED=1 \
  "$GODOT" --log-file "$scratch/ground.log" --path game --windowed --resolution 800x450 \
  -s res://devtools/ground_capture.gd -- "$scratch/ground" suburb:7 \
  meadow,forest_edge,veg_broadleaf_close high --sim-transport=native </dev/null
```

The forest and aerial views come from the
[High A/B runs](../../BENCHMARKS.md#high-crown-comparisons-on-metal-2026-12-12).

### High vegetation cost

**PASS against 2b85abd.** The median of twelve paired ratios was
0.747× on the walk and 0.494× in the forest. Against the more recent
13ceae0 meshes the walk measured 1.057× and the forest 0.811×.
Both comparisons keep the same shaders and distant atlas. The results
cover the mesh swap on this M2. Desktop GPU cost remains unverified.

## B1. Result (Part B)

| Item | Status |
|---|---|
| At High no core geometry seen, at any distance | PASS: there is none (no core in LOD0 or LOD1 of the clustered forms, `test_crown_built_from_clusters`); headless first-hit share of core 0.00 from the side and from below at High (2b85abd: 0.10-0.41) |
| At High every broadleaf crown reads as full leafy masses | PASS by the metrics: crown fill at High 0.78-0.93 for oak, beech, birch, alder, tropical, all variants (2b85abd 0.43-0.72; `test_crown_full_at_high_no_core_limbs_hidden` requires >= 0.7); visually PASS in lineup_summer_high, forest_interior, meadow, broadleaf_close, oak_stand_high; up close (oak_close_high) the masses still read somewhat as rounded "pom-poms" with flat lit tops (§B6) |
| Limbs disappear into foliage; only trunk, fork and main limbs show | PASS: of the wood in the crown's rows 0.12-0.36 stays visible at High (2b85abd 0.39-0.72; test <= 0.4) |
| Preset knob scales quads per cluster, never removes clusters | PASS: 5 quads per crown cluster at LOD0, High / Medium / Low keep 3, Ultra 5 (`test_quads_per_preset_one_sided_and_dissolve`) |
| Vegetation GPU cost at High not above main 2b85abd (in-process `-crowns`, final commit) | PASS: walk x0.823, forest x0.593 (median of 12 interleaved pairs each; §B4) |
| Far impostors matched (lodcmp; oak at eye level within 0.85-1.2) | PASS for oak (x0.99 eye level, x1.10 at 35 degrees), beech, birch, tropical; alder x1.25 at eye level (1.15 at 35 degrees) just outside, in a run where unchanged pine / hazel read x1.34 (§B5) |
| Winter line-up with the recolour | PASS: deciduous crowns bare, branching and twig work visible (lineup_winter) |
| No protocol or core change; generation serial; determinism | PASS |

## B2. How crowns are built now

`VegetationMeshGen._tree_clustered` with `quads` > 0 (oak, beech, birch,
alder, tropical broadleaf; `form()` merges these over Part A's parameters):

1. **Masses.** Part A's dart-thrown clusters (now mostly inner, 1.3x larger:
   a leafy backdrop behind the shell), then a **shell fill**: 6 jittered height
   rings x 9 jittered directions just inside the crown envelope; wherever no
   mass covers a probe point, an outer mass (0.7-1.3x `cluster_r`) goes
   there. Long limbs (> 4 m) get a few small cover masses on their outer part
   (cap 20 % of the masses; 2 quads, LOD0 only). 60-100 masses per tree.
2. **Branching** as Part A (fork, scaffolds, laterals), but **progressive**:
   masses nearest the fork first, each limb leaving the nearest point of the
   limbs already built when that is nearer than its scaffold or stem point,
   so far masses fork off nearer masses' limbs; one twig per mass, 3-segment
   limbs. The long wire-like limbs to far clusters are gone.
3. **Quads.** Each mass is 5 large intersecting quads (`CARD_CLUSTER`) of its
   species' dense leaf-cluster cell (new `leaf_clusters` atlas), sized 2.5x
   its radius (capped so leaves are at most 2x their scanned size): quad 0
   faces out of the crown, quad 1 vertical at right angles, quad 2 near
   horizontal; quads 3-4 diagonal. High (and Medium, Low) draws 0-2, Ultra all
   five; LOD1 draws 0-2 of every crown mass (no cover masses), the near shadow
   caster quad 0. Normals bend out of the mass (crown_w blend), AO = crown
   depth x the mass's underside, as before.
4. **One-sided outward quads.** Quad 0 of every outer mass is flagged (UV2.y
   + 4) and gets one normal for the whole quad; the vertex shader drops the
   quad when that normal faces away from the camera as seen from the crown
   centre (the far half of the crown's shell is behind the near half). This
   halves those quads' fill from any view.
5. **Edge-on dissolve.** Every cluster quad (UV2.y + 8) fades its alpha with
   the angle to the view (plane from the screen-space derivatives), so an
   edge-on quad is not a straight line or a lit plate.
6. **No cores**, no veg_crown thinning of anything but the diagonal quads.

The impostor bake got a per-species albedo factor (`impostor_gain`, tropical
0.85) for crowns the shared `albedo_gain` over-brightens.

Triangles LOD0 / LOD1 (variant 0): oak 4,170 / 1,200 (2b85abd 3,410 / 724),
beech 3,660 / 1,116, birch 3,330 / 816, alder 3,430 / 840, tropical 4,152 /
1,068 (budgets: LOD0 5,000, LOD1 1,300 for oak / beech, 1,200 others).

## B3. Asset (`tools/veg_textures/build.py`)

| File | Source | Licence | Size |
|---|---|---|---|
| `leaf_clusters_albedo.dds`, `leaf_clusters_normal.dds` (1024 px, 4 cells of 512) | dense rounded leaf masses at real leaf size composited from the scanned leaves already used: ambientCG Leaf Set 016 (oak, 1.84 m mass), Leaf Set 001 (beech-type, 1.61 m), Leaf Set 024 (birch, 1.31 m), Poly Haven Island Tree 01 leaves (tropical, 2.24 m); a branching twig network from the base through each mass (the winter twigs); coverage of the outline 0.73-0.78 | CC0 | 1,365.5 + 682.8 KiB |

Added 2.0 MiB (both step-5 PRs together 4.5 MiB, above Part A's 4 MiB aim).
Same pinned sources (no new downloads); the other atlases rebuild byte for
byte.

## B4. Cost (in-process against main 2b85abd's crowns)

`scenario_run.gd ... ab=noveg=-veg:1/main=-crowns:1/... crowns_base=1`:
`VegetationMeshGen.legacy = 1` reproduces 2b85abd's meshes exactly (vertex
sums of all 12 species, variants 0 and 3, LOD0 and LOD1 identical); `-crowns`
swaps every vegetation MultiMesh to them. Unattended window, High.

| scenario (final commit 2f28b6e) | vegetation cost new / 2b85abd, median of 12 pairs | per view | frame 2b85abd / new | load |
|---|---|---|---|---|
| walk (40 / 140 / 260 m) | **x0.823** | 0.811 (0.797-0.830 in all 4 rounds) / 0.967 / 0.728 | 1.071 | 2.2-2.4 |
| forest (100 / 500 / 900 m) | **x0.593** (first round, which drifted, dropped: 0.80 / 0.59-0.71 / 0.52-0.59) | 0.687 / 0.654 / 0.560 | 1.175 | 2.2-2.5 |

Draw calls walk 3,323 vs 3,285, primitives 3.47 vs 3.22 M. Calibration runs on
intermediate code: walk x0.713, forest x0.714. Why it is cheaper than
2b85abd although its cards cover twice the area at LOD0: 2b85abd's 16-19 small
alpha-tested cores per tree (hole noise, no early rejection behind them)
were expensive, and its shadow casters heavier; the one-sided outward quads
cut the far half of every crown shell.

## B5. Far trees (`veg_specimen.gd lodcmp`, final code)

Impostor / LOD1 luma (eye level / 35 degrees up): oak 0.99 / 1.10, beech 1.10 /
1.15, birch 1.16 / 1.13, alder 1.25 / 1.15, tropical 1.08 / 1.17; coverage 0.95-1.07.
Unchanged species in the same run: spruce 0.91 / 0.87, pine 1.34 / 1.12, hazel
1.34 / 0.96 (pine read 1.15 in an earlier run of the same code), so the run
carries an offset of about +0.1-0.2; alder is the weakest clustered match.

## B6. Captures and honest view

Same cameras as `docs/screenshots/veg-far/` (lineup: veg_specimen front;
forest_interior, lod_transition: veg_capture's forest cameras via
`scenario_run shots=`; meadow, forest_edge: ground_capture; aerial,
broadleaf_close: veg_capture's suburb cameras via ground_capture `veg_*`):
lineup_summer (every card), lineup_summer_high, lineup_winter, oak_close_high,
oak_stand_high, forest_interior, meadow, forest_edge, aerial, broadleaf_close,
lod_transition.

Against the references:

- **Closer:** at eye level and mid distance broadleaf trees are now full
  crowns of leafy masses (meadow edge, suburb close-up, forest canopy from
  below, oak stand); no dark balls, no wires, no core outline anywhere; the
  winter line-up shows branching and twigs.
- **Still short:** up close the masses read as rounded, uniform "pom-poms"
  with flat, brighter tops (the near-horizontal quad), not as the irregular
  leaf clumps of reference 2; a lit horizontal quad at a shallow angle can
  show as a bright straight stripe (meadow, top left); crowns are a lighter,
  yellower green than both references (the scans are spring-light; the tints
  were tuned for the darker cored crowns); leaves are drawn up to 2x their
  scanned size, so close up they look large; the forest interior is brighter
  than reference 1's.

## B7. Tests (Part B)

New: `test_quads_per_preset_one_sided_and_dissolve`,
`test_crown_full_at_high_no_core_limbs_hidden` (VegRender at High, 4
variants: core 0, fill >= 0.7, visible wood <= 0.4; from below core 0, fill >=
0.6). Rewritten: `test_crown_built_from_clusters` (>= 30 masses, sizes vary,
every mass carries 5 quads (2 for limb cover), no core geometry at LOD0 /
LOD1). Changed: asset count (7 atlases), budgets (LOD1 1,300 for oak / beech),
real-scale (cluster quads: leaves <= 2x), winter stems (leaf_clusters),
coverage fill back to >= 0.55 for clustered crowns, dense-atlas test (leaf
cluster cells cover > 0.65). `VegRender` mirrors the one-sided culling and the
edge-on dissolve, has `crown_keep` and `limb_visible`.

## B8. Windowed launches (budget 8; all unattended, scratch HOME, none contended)

1 walk A/B (calibration), 2 specimen look, 3 forest A/B (calibration), 4
specimen look, 5 walk final A/B, 6 forest final A/B + forest shots, 7
ground_capture (meadow, forest_edge, aerial, broadleaf_close), 8 specimen
final (line-ups, close, stand, lodcmp, winter). 8 of 8.

## B9. Not verified

- Medium / Low / Ultra cost (High only); desktop GPUs; Windows / Linux.
- Impostor match measured windowed only (`lodcmp`).

---

# Part A (PR #45, main 2b85abd): branching and clustered crowns with cores

## A1. Result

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

(The files in `docs/screenshots/veg-leafy/` now show Part B; Part A's versions are in the tree of main 2b85abd.)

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
