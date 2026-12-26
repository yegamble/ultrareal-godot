# Choosing a visible passer at a corner

[Matched replay](../screenshots/realism/corner-glances.mp4) shows the crossing above and the observer below. The left close-up uses 3fae206. At 0.83 s the nearer walker's face is screened by the corner from the observer's position. The walker in shorts approaches from the open side.

In [MOT17-02 at 9.7–11.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=9.7,11.2), a passing figure disappears behind the stationary pair while other walkers remain visible on the right. In [MOT17-09 at 1.3–2.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=1.3,2.8), the black jacket crosses in front of the shop while two others approach on a separate path. Both show why separate sightlines matter. The clips do not tell us who anyone was looking at.

The baseline abandoned each search after one blocked ray. The revised observer considers one more subject and then holds the chosen gaze. At tick 260 yaw changed from approximately zero to +22.7°. The revised gaze followed the walker in shorts for 13 sampled frames starting at tick 245. The previous gaze missed that person entirely and instead picked up the nearer walker at tick 265. The two-ray cap can still miss a third visible subject. Other people do not yet block the rays.

Use the [same wall and observer](sightlines.md). Walkers 803 and 119 move along X from −6.75 and +7.3 m at ±1.5 m/s, at Z 1.2 and 1.93 m. Camera (0.42, 1.78, 1.1) looks at (0, 1.43, 0) with 52° vertical field. Sample ticks 195–330 at five-tick intervals, 60 Hz. The overhead view is a separate camera. [Linux measurements](../../BENCHMARKS.md#corner-glances--2026-12-24).
