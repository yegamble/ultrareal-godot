# Cheek and lower lid at five metres

![Walking pose in the suburb replay](../screenshots/realism/cheek-and-lower-lid-street-zoom.png)

The [previous street replay](ear-and-sideburn.md) showed a broad patch of almost uniform skin below the grey hair. The dark line under the eyes stayed nearly as strong across two successive rows. In [MOT17-02 at 13.0 and 13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13,13.2) the lower lid turns quickly back into light. In [MOT17-09 from 14.7 to 15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.7,15.2) some shadow persists. The side of the cheek is rounded under the eye and darker towards the jaw in the silver profile at [6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.5). Different faces, expressions and exposures limit the comparison.

## Form and lighting

![Prior mesh, first recess and revised contour in each row](../screenshots/realism/cheek-and-lower-lid-trials-zoom.png)

The first recess left a small dimple. Widening the recess towards the ear removed that spot but left a lighting ridge where the cheek meets the jaw. The full suite and CI caught a 1.076° deviation from the neighbouring surface normals on the older test face. Reducing the maximum depth from 3.0 to 2.2 mm on a 230 mm head brought it to 0.936°, inside the existing 1° limit. Fullness and age control the contour. The beard follows the same radius. The effect fades out towards the jaw, the nose and the crest of the cheek. The small area of reflected light below an open eye sits lower on mature faces and moves back up as the cheek lifts. Both the lid and the socket boundary share one falloff.

Across nine positions in the oblique pan, the fraction of eye shadow remaining three rows below the lash dropped from 35.6% to 28.7% on Laptop and 33.4% to 24.0% on Medium. Eye contrast changed less than 0.4 percentage points. The two video samples gave −4.3% and 11.0%. On shifting the sample by a pixel in either direction, the revised Laptop result ranges from 26.3% to 31.9%. A dark band remains.

The variation across the cheek at three quarters rose from 1.15% to 2.72% on Laptop and 1.24% to 2.69% on Medium. In profile the change was smaller, from 1.20% to 1.82% and 1.38% to 1.89%. The lit MOT17-09 examples are around 4.5–5.1%. On a balding walker the separate upper-to-lower cheek difference eased from 11.83 to 11.22 luma levels, inside the existing 5–20 range.

[Front, three quarters and profile](../screenshots/realism/cheek-and-lower-lid-combined-zoom.png) show the prior and revised walker on Laptop, then the same pair on Medium. The trials above alternate oblique and profile on each preset. [Eye movement across a slow camera pan](../screenshots/realism/cheek-and-lower-lid-eyes-zoom.png) shows every second frame at 5×. [Side light](../screenshots/realism/cheek-and-lower-lid-side-zoom.png), [mixed cast](../screenshots/realism/cheek-and-lower-lid-controls-zoom.png), [head turn](../screenshots/realism/cheek-and-lower-lid-turn-zoom.png) and [open and closed eyes](../screenshots/realism/cheek-and-lower-lid-gaze-zoom.png) pair old and new.

[Two-second glance on Medium](../screenshots/realism/cheek-and-lower-lid-mature-zoom.png) follows the same 61-year-old with his usual balding cut. Each row pair shows five instants in order, original above revision. The closed lip check at the start gave the same 34.5-level dip in both versions. The head rises, turns and returns. Another staged walker intersects the subject at ticks 60 and 72 in both versions. Those frames obscure part of the jaw.

## Street replay

[Both render orders](../screenshots/realism/cheek-and-lower-lid-order-zoom.png) use the same 122-tick walking pose as the previous replay. The top picture shows the original above the revision at 2×. The three-quarter and profile views repeat in reverse order to check temporal variation. The suburb replay uses the Laptop preset and short hair.

In the first and reverse comparisons, cheek variation at three quarters rose from 2.37% to 3.48% and from 2.91% to 3.64%. In profile it rose from 1.91% to 2.66% and from 2.05% to 2.80%. The oblique eye shadow fell from 40.2% to 36.1% and from 34.7% to 33.2%. That second change is smaller than the drift between repeated captures of the same version. All 14 captures kept one close rig and 19 crowd residents.

## Procedure and limits

Use the [five-metre procedure](short-crown-profile.md#reproduction). The oblique age pan tracks the darkest seven-pixel row within two rows of (810 − frame, 470). The cheek reference averages rows five and six below that row. Divide the shadow three rows below the eye by the full eye shadow, using this same cheek reference. A negative value means the sampled row was brighter than the cheek.

For the cheek itself, take a 9×9 patch of luma after 3×3 averaging, then divide the standard deviation by the mean. Use the median over nine placements centred within one pixel of (807 − frame, 478) in profile and (799 − frame, 478) at three quarters. Report the median across nine pan positions or six settled street frames, with fixed centres in the street frames. Use (810,470) for the oblique eye and (799,478) and (807,478) for the oblique and profile cheeks respectively.

Independent review found no new dark patch on the balding profile or bright line under the eyes. The cheeks still flow into a smooth, unusually symmetric mouth. The silver hair reads as a single surface in strong light. Tier 2 Characters remains open. [Linux timings](../../BENCHMARKS.md#cheek-and-lower-lid--2026-12-27).
