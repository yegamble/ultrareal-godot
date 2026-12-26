# Backpack shoulder curve

[Matched replay at 0.4×](../screenshots/realism/strap-curve.mp4). Left is 8d5a4ef. Seed 11 walks at 1.25 m/s and turns toward the camera. Watch the sharp corner below the collar and the second bend toward the bag.

The blue backpack in [MOT17-02 at 12 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,13) follows the wearer's rounded shoulder in profile. The black bag on the right in [MOT17-09 at 12 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12,13) stays close at the shoulder as the bag swings. The clips support silhouette comparisons only.

Two quadratic curves meet tangentially over the shoulder. They use the original seven upper sections and leave the hand and pack anchors fixed. The regression measures peak direction change between adjacent skinned segments on both sides during a straight walk at ticks 18, 35 and 52. The 35° guard keeps all three below the original minimum peak, with room for rounding.

| Seed 11 | Before | Revised |
|---|---:|---:|
| Male | 46.16° | 28.97° |
| Female | 52.36° | 33.14° |
| Child | 59.55° | 28.70° |

The first smoother curve lifted clear of the jacket. Across 18 uncompressed turning views, the largest enclosed background count went from 0 originally to 74 in that trial. After lowering the rear control point, only tick 38 had a match (one pixel). Counted pixels in x 425–564, y 135–194 at 800×450 within five RGB levels of column 5 on the same row, excluding four-connected regions touching the image boundary.

The strap still shows straight edges up close. This check cannot rule out clipping on other outfits or during a reach. [Performance](../../BENCHMARKS.md#shoulder-curve--2026-12-25).
