# Backpack straps at rest

[Matched replay](../screenshots/realism/strap-rest.mp4) at 0.4×. Left is 21b37fc. Both views follow seed 11 walking at 1.25 m/s, turning from profile towards the camera. Look at the opening above the chest near the start.

At [MOT17-02, 12 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,13), the backpack carrier in cropped trousers has an arm down and a continuous shoulder outline. In [MOT17-09, 12 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12,13), a black shoulder bag on the right swings away from the hip while its straps stay close over the shoulder. These are silhouette observations. Neither clip resolves millimetre gaps.

The in-game strap on the gripping side was shaped to accommodate a hand even when the hand was down. Both straps now follow the jacket until the hand pulls one away. The grip and mesh use the same resting point. The curve accounts for body proportions and garment ease.

Peak strap-centre depth from the skinned shirt in chest space, three rings on each side at ticks 18, 35 and 52 of a straight walk, seed 11 with a pack.

| Rig | Before (mm) | Revised (mm) |
|---|---:|---:|
| Male | 61.79 | 16.80 |
| Female | 52.45 | 15.08 |
| Child | 43.24 | 12.17 |

The held-pack test on seed 442 measured digit clearances of 0.56 and 1.14 mm. The strap still has a faceted shoulder bend. Centre samples cannot rule out clipping along the edges or during the reach. [Linux results](../../BENCHMARKS.md#strap-rest--2026-12-25).
