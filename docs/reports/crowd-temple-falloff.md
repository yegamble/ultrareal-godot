# Reading a receding hairline in shade

Tier 2 Characters remains open. Game captures at five metres show 39b0a4c above the revised cut. The Laptop street replay uses a 42° vertical field of view, 1600×900 and the same conversation pose at 17:15. Each angle settles for 11 draws before 13 samples.

![Front, 43°, profile and rear quarter in the street](../screenshots/realism/crowd-temple-falloff-street.png)

## Colour and coverage

Across nine frames of [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.27,16.54) and seven of [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.04,20.28), short hair at the side measured 71% and 59% of adjacent temple brightness. The ratio of red minus green to brightness stayed warm, at 98% and 105% of the temple value. These tiny patches have different lighting and haircuts. Shifting by one pixel moved the second brightness ratio between 59% and 65%.

The game started at 85% brightness at 43°. The first two vertex blends made the moving hairline too abrupt. On Medium the single-row step rose from 2.14 to 3.21 and 3.36 levels, above the 2.7 limit. A gentler vertical fade passed the walking check at 2.50 but left the upper band faint. A colour-dependent trial worsened the step to 4.21 and was discarded.

Dark receding cuts now show less scalp under the lower tufts and more as they thin toward the upper edge. At 43° the side reached 83% of temple brightness and 94% of its relative warmth. The median steepest one-pixel step across columns 163–171 in rows 83–89 fell from 8.2 to 7.1 luma levels. The ear rim stayed at 98%. Independent review still found an angular, reddish edge and a lighter back than in the videos.

In profile, the upper patch behind the ear went from 16.3% to 21.1% darker than the exposed temple. The lower patch stayed at 25.9%. The new replay check requires both 5×4 patches to be 20–60% darker and the absolute seam above the ear at most 5% on the same draw, in a majority of 13 samples. The baseline passed 0/13, the revision 13/13. The seam grew from 0.48% to 4.63%. An earlier blend reached 6.69% and was rejected. The check covers one 35-year-old. The change also affects older dark cuts.

![Hair and ear at frames 11, 17 and 23 in each view, enlarged three times](../screenshots/realism/crowd-temple-falloff-band.png)

## Motion and cost

On the shaded Medium walk, darkening the upper tufts too far reintroduced a 3.28-level step. Concentrating the extra density below the thin tips brought the step to 2.50 and increased moving contrast from 17.3% to 26.7% within the 15–35% range.

The lower lid also caught too much light just under the eye. A trial with the previous eye code showed a 6.87% dip at 43° and failed 13/13. Moving the reflection farther toward the cheek passed 13/13 at both front eyes and the angled eye. The angled eye retained 36.4% contrast, down from 43.3% with a 35% floor. The [wider strip comparison](crowd-brow-and-sideburn.md) counted 3/273 reversals before and 0/273 after, against 2/126 in MOT17-02 and MOT17-09. The baseline itself passed the central test. Temporal history and street activity vary between launches, so these captures cannot establish that the line is gone in every light. The street showed one detailed person and 20 shared before, one and 19 after.

![Medium in shade, walk frames 0, 24 and 36](../screenshots/realism/crowd-temple-falloff-walk.png)
![Laptop in sun, five talking residents](../screenshots/realism/crowd-temple-falloff-sun.png)

The shader computes coverage at vertices and passes a gap fraction through the spare angular coordinate. The existing fibre direction stays in CUSTOM0.z. There are no new textures or passes, and no changes to the shared crowd, population, view distance or quality settings.

In the 128-person scene, five detailed and 123 shared people were present throughout. With Linux Vulkan llvmpipe, warmed draw and readback medians in milliseconds were as follows.

| Preset | 39b0a4c | Revised | Draw calls | Primitives |
| --- | ---: | ---: | ---: | ---: |
| Laptop in sun | 1,173 | 1,079 | 35 | 974,985 |
| Medium in shade | 1,115 | 1,090 | 15 | 324,995 |

Each preset used 12 samples per version, taking the last three of each six-draw block in ABBA then BAAB order after warmup. The paired differences reversed sign on both presets. The revised draws were 73 ms slower then 171 ms faster on Laptop, 42 ms faster then 66 ms slower on Medium. This gives no reliable speed advantage. The four-CPU VM renders in software. Hardware GPU costs, M2 and MacBook Neo performance and the [historical crowd hitch](crowd-temple-gradient.md) remain open.
