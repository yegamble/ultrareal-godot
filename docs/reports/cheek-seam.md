# Cheek shading through a turn

[Matched replay at 0.4×](../screenshots/realism/cheek-seam.mp4). Left is c61160b. Seed 11 walks at 1.25 m/s, turning from profile toward the camera. Follow the two narrow vertical bands below the ear.

In [MOT17-02 at 11.6 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.1) the bag carrier's cheek is broadly shaded. In [MOT17-09 at 14.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.1,14.8) the grey-shirted walker's cheek rounds gradually toward the hair. These are qualitative references. Neither resolves skin texture reliably.

The angular coordinate wrapped from 1 to 0 near one ear. Interpolating that jump put the frontal skin shader on a strip of side-facing triangles. Folding the coordinate symmetrically at the nose keeps the rear half negative. Stubble and subsurface scattering fade at the cheek edge and jaw occlusion eases toward the ear. The cheek and profile tests now select the same anatomical samples using the folded coordinate and vertex side.

| Check | Before | Revised |
|---|---:|---:|
| Near triangles spanning over half a turn below the forehead | 62 / 3440 | 0 / 3440 |
| Crowd triangles spanning over half a turn below the forehead | 10 / 140 | 0 / 140 |
| Largest horizontal brightness step in final cheek patch | 9 | 4 |
| Largest step between column averages | 3.76 | 2.28 |

Measured on the raw 800×450 tick 52 PNGs, x 430–470 and y 255–279 inclusive, 8-bit grayscale. The pixel result covers one view. The dark under-chin band and sharp triangular sideburn still look artificial. [Linux measurements](../../BENCHMARKS.md#cheek-shading--2026-12-25).
