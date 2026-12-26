# Forehead and hairline variation

[Quarter-speed comparison](../screenshots/realism/fringe.mp4) of the [passing glance](glance-release.md), seed 442, ticks 112–155. Left is 18c5019. Right uses the revised mesh and shading.

The black-bag carrier in [MOT17-02 at 11.8 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.8) shows an open forehead during the turn. The gray-shirted walker in [MOT17-09 at 14.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4) has a clear part and long hair falling to either side. These frames suggest silhouettes only. They cannot establish population frequencies or individual strand contrast.

Previously every long style dipped above one brow. The seed now controls the depth and lateral sweep, with less regular waviness at the front. The near shader lets skin colour show between sparse roots using the existing strand sample. No new textures, geometry or passes.

For the same female body with long hair, seeds 436–451, the lowest scalp sample with coverage ≥0.5 in the central 72° moved from 16 full fringes to 4 full, 6 intermediate and 6 swept back. The test uses thresholds of 69% and 75% of chin-to-crown height.

Across ticks 133–139 the median strongest downward lightening per column fell from 47 to 45 with geometry alone and to 28 with shading. Measured on 8-bit grayscale pixels x=257–324, y=85–147 in the original 640×360 renders. This measures the hard edge in this shot only. Some strands still terminate in small straight segments, and the crown highlights look uniform. [Performance](../../BENCHMARKS.md#forehead-and-hairline--2026-12-24).
