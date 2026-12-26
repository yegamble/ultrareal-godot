# Waiting on the pavement

[Matched replay, baseline 1233932 on the left and revised on the right](../screenshots/realism/idle-stance.mp4)

In [MOT17-02 at 10.53–11.67 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.53,11.67), the pale blue jacket wearer's trousers shift 11 pixels over planted shoes, about 4.2% of image height for that person. In [MOT17-09 at 1.4–2.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=1.4,2.8), the adult carrying a coat sustains an asymmetric reach towards a child. [Earlier measurements](crowd-stance.md) support a shift and a hold as distinct actions. Neither clip measures a typical waiting interval.

The previous idle pose swung continuously. Nearby outdoor pedestrians now settle onto a preferred leg with unequal pauses. They reuse the conversation leg solver after both feet plant. The clock and amplitude are animation choices. The straight arms of the red jacket wearer still hang unusually symmetrically.

Godot 4.5.2, Linux Vulkan llvmpipe, PeoplePreview lighting. Canonical male 803 and female 442 at x ±0.52 m facing +Z. Camera (0.32, 1.16, 4) aimed at (0, 0.94, 0), 29° vertical field. Sample ticks 60–540 every five updates at 60 Hz. Each 640×360 image is cropped to its centre 440 pixels. Across 14 capture intervals (1.17 s), maximum travel of the red jacket midpoint rose from 3.5 to 8.5 pixels, about 2.9% of the figure height after the change. Use the outermost red pixels on row 185 in source x 340–469 with R > 1.35G and R > 1.2B. This includes the sleeves.

| Seed | Maximum hip travel in 1.13 s, mm | Longest quiet stretch, s |
|---|---|---|
| 803 | 12.7 → 55.1 | 1.02 → 1.53 |
| 442 | 13.3 → 53.1 | 0.83 → 3.25 |

Quiet counts consecutive ticks with under 2 mm net lateral travel over the preceding half second. Ankle and toe drift stayed below 0.001 mm. No steps or IK clamps. See [performance](../../BENCHMARKS.md#waiting-pedestrians--2026-12-24).
