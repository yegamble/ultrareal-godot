# Jacket release after a step

[Matched replay at 0.4×](../screenshots/realism/jacket-settle.mp4). Left is 9f6ad30. Watch the lower white opening as the wearer turns. The change is subtle.

In [MOT17-02 at 7–7.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7,7.8) the purple layer shifts around the hip below the bag. In [MOT17-09 at 5.23–5.43 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.23,5.43) the lower green jacket moves while the wearer holds the chest fabric. Hands and bags also affect the cloth. The clips support local motion but cannot establish a decay time.

The near shader used the instantaneous hip controls for both contact and release. Each panel now follows rising load immediately and relaxes toward a falling load with an authored 135 ms time constant. The trousers remain independent. A full release left 47.7% displacement at 100 ms at 30, 60 and 120 Hz, versus zero before. The small residual clears within a second. The fixed-pose test still moved only the loaded edge by 6–7 pixels.

At tick 32 the right hip load was 0.182 with 0.217 retained. The screen-left undershirt edge moved 3 px outward relative to baseline. At tick 52 the opposite edge moved 1.5 px. Measured median edges 9–18 rows above the last row with at least seven bright shirt pixels, x 302–454 and y 320–447, red over 165 and absolute red–blue difference below 22. Only seed 11 was rendered. The cloth has no independent wind or bag contact solver. [Linux timing](../../BENCHMARKS.md#jacket-release--2026-12-25).
