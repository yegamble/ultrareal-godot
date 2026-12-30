# Sparse hair above the temple at five metres

![Laptop street replay, original above revision](../screenshots/realism/crowd-receding-skin-street.png)

The forehead and rear of the scalp were almost the same colour in the shaded street profile, despite the grey tufts behind the ear. In [MOT17-09, frames 487–506](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.23,16.90) short growth follows the back of the head against bright glass and a dark doorway. In [MOT17-02, frames 305–325](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.16,10.87) the silver hair can be brighter than the shaded face. Different hair lengths, sun directions and compression make an absolute brightness match misleading.

The game uses the same [street replay](crowd-grey-fringe.md) at 17:15 in suburb 7. The same 61-year-old holds the same speaking pose. Both runs had 35 active residents, with one detailed and 19 shared figures drawn. The top row shows f1588c0 and the lower row shows the revision.

## Where the falloff belongs

![Diffuse profiles, Laptop on the left and Medium on the right](../screenshots/realism/crowd-receding-skin-profiles.png)

The top row shows the original. The first trial in the middle was still hard to distinguish on Medium. The lower row broadens the transition into the remaining hair. It uses existing vertex shading on detailed receding cuts, fading with age and clearing the front and apex. Sunlight still follows the surface normals.

Run `res://devtools/people_five_metres.gd` with a fixed 60 Hz clock, automatic rendering disabled and `-- <output> age Laptop receding`, then repeat with Medium. From (789,430) take three adjacent 8 × 9 patches in the 1600 × 900 output. Report the drop from front to rear relative to the front. The last column gives the largest step between adjacent column means on the revision in 8-bit luma.

| View | Original | First trial | Revision | Peak step |
|---|---:|---:|---:|---:|
| Diffuse Laptop | 0.18% | 2.26% | 3.63% | 0.78 |
| Diffuse Medium | −0.17% | 1.86% | 3.30% | 0.56 |
| Street Laptop | −0.14% | — | 3.03% | 1.33 |

Only the diffuse fixture requires a steady drop of 2–12% and no column step above four levels. These bounds catch a uniform patch, a heavy painted band and an abrupt seam. Both original frames failed and both revised frames passed. Excess luma behind the ear stayed at 40 on each preset.

![Five residents in front, three-quarter and both profile views](../screenshots/realism/crowd-receding-skin-views.png)

![Same turn before and after, frames 24, 30 and 36](../screenshots/realism/crowd-receding-skin-turn.png)

Five residents aged 35–77 face morning sun on Medium, turn into shade on Laptop and show both profiles under the same sun on Laptop. Each pair of rows shows the original above the revision. In the first resident’s left-facing tile, three 8 × 9 patches starting at (35,21) still brighten from left to right, from 123 to 141. The forehead is in shadow. Facing right, they go from 96 to 127, with the forehead in light. In the last sheet, three samples from a 0.2 second turn at 60 Hz precede the same samples on the revised build.

The independent review saw no cap or moving line in the turn. The root shading still follows a common pattern across receding styles, and the rounded back of the skull meets the neck in a conspicuously straight taper. [Linux results with all 128 residents](../../BENCHMARKS.md#sparse-roots--2026-12-29). Tier 2 Characters remains open.

## Checking foot placement during the turn

After removing unused floor queries, repeat the Medium front, Laptop shaded three-quarter and both Laptop sunlit profiles, then the full 37-frame Laptop turn. All 41 PNGs were byte-identical to ecfdae6. [Paired High walks and pose timings](../../BENCHMARKS.md#standing-foot-placement--2026-12-30) cover the CPU change and the earlier stalls.
