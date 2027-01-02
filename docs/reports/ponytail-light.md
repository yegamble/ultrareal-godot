# Light along a dark ponytail

![Laptop suburb 7 at five metres, original above revised](../screenshots/realism/ponytail-light-street.png)

In [MOT17-09 at 12.18–13.68 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=12.18,13.68), broad bands follow the gathered hair. Its middle looks fuller and the ends sit nearer the shirt. [MOT17-02 at 14.35–15.35 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=14.35,15.35) shows loose hair blending into the coat in shadow. Both cuts and lighting differ from the game. The comparisons below use only game pixels.

## Where the highlight broke

![Side and rear on Medium, previous, first trial and revision](../screenshots/realism/ponytail-light-side-rear.png)

The dark crown scattered light while its tail relied on a strong glint. Adding diffuse light alone made the back streak brighter. Independent review still found a stiff strip. The revision shortens the highlights along the existing locks and removes the extra specular boost. It leaves the silhouette, bone motion and shared crowd alone.

| Medium walk at five metres | bd603a3 | First trial | Revised |
|---|---:|---:|---:|
| Side median luma | 33 | 35 | 36 |
| Rear median | 45 | 54 | 53 |
| Rear p95 | 108 | 114 | 97 |

Use the [side and rear views](tied-hair-flow.md) with ordinary resident styles. Measure (547, 348) at 7×9 and (559, 338) at 10×20. Use rounded display luma out of 255.

![Five residents, before and after in shade, then in sun](../screenshots/realism/ponytail-light-walk.png)

In `people_five_metres.gd` at 1600×900, `residents Laptop shade check-socket check-tied` compares two 4×4 patches down the neck with the forehead. The upper one rose from 10.2% to 15.4% and the middle from 15.5% to 19.2%. The previous capture failed the new 13–30% range. Eleven focused ponytail tests passed.

A wider lower-lid filter eased the sunlit redhead’s step from 30.7% to 29.9% in `residents Medium check-lid check-tied check-rest`. It also lowered median iris contrast from 13.3% to 13.1% and worsened the deepest shaded cheek shadow from 29.2% to 30.9%. Rejected. The revised captures reproduce the original eye measurements.

## Motion

![Laptop shade, previous above revised](../screenshots/realism/ponytail-light-shade.png)
![Medium sun, previous above revised](../screenshots/realism/ponytail-light-sun.png)

Read the [glance](satchel-rest.md#through-a-glance) at ticks 18, 36, 60, 69 and 93. At 60 the median across the core rose from 2 to 4 in shade and 6 to 14 in sun. In the 1060×318 cast strip sample seven pixels across every second row from y=75 to 91, centred at x=287, 286, 284, 283, 282, 280, 279, 277 and 276. The tail remains dark and its moving edge still speckles.

The street pair uses the [same orbit](shaded-sweep.md) with one detailed and 19 shared. Across the last 14 profile draws, median core luma rose from 19 to 25, with p10 from 12 to 23 and p90 from 42 to 43. Use the median of each per-draw statistic over seven pixels centred at x=133, 132, 130, 129, 127, 126, 124, 123, 122, 120 and 119 on alternate rows from 105 to 125. Temporal history continues across the switch. A separate review found the rear streak softer and the street profile a little fuller. In the held turn the tail still looks narrower and farther from the shoulder than the filmed one.

## Linux costs

Godot 4.5.2, AMD EPYC 9V74 VM with four CPUs of quota, Vulkan llvmpipe. [128 people](satchel-rest.md#linux-cost), fixed poses with five detailed materials switched and 123 shared. Eight pairs per preset, 24 measured draws per version including readback. No additional noise samples, bones or geometry.

| 1600×900 | Draw calls | Primitives | Median ms, bd603a3 → revised | Median paired change |
|---|---:|---:|---:|---:|
| Laptop sun 75% | 35 | 972,387 | 1,175 → 1,205 | +10 ms |
| Medium shade 80% | 15 | 324,129 | 1,279 → 1,241 | −85 ms |

Laptop slowed in four pairs (−270 to +266 ms), Medium in three (−643 to +257 ms). The spread leaves the performance impact uncertain. No M2-class GPU, M2 or Neo test. The historical [255.7 ms hitch](crowd-temple-gradient.md) remains open. See [PR #189](https://github.com/yegamble/ultrareal-godot/pull/189) for local tests and CI.
