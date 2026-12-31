# Short hair behind the ear at five metres

Tier 2 Characters remains open. These are 1600×900 game captures with a 42° vertical field of view. Each pair shows 161fdcf above the revision.

![Five profiles on Laptop in morning sun](../screenshots/realism/crowd-nape-fade.png)

The second head had a black triangle that ended abruptly behind the ear. In [MOT17-09 at 16.23 and 16.40 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.23,16.40), light returns earlier along the clipped hair. [MOT17-02 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.6) shows softer hair edges in shade. [MOT17-13 at 20.2 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.2,20.6) resolves only the broad head shape. Exposure, hair colour and projected size differ.

![Three of the profiles at five times native size](../screenshots/realism/crowd-nape-fade-detail.png)

I measured a 16×9 strip toward the ear, starting at (525,437) in the game and (32,130) and (95,127) in MOT17-09. Take the mean Rec.709 luma of each column. Average the first, middle and last pairs of columns. The middle pair gained 11% of the total rise in the baseline and 32–41% in the footage.

Copying scalp normals reached only 13%. A strong sideways turn reached 46% but washed out the upper band. After independent review I kept the neck contact, turned the short fibres toward the sides and reduced the turn at the crown. The middle now gains 34% with 29.8 levels of contrast, previously 29.4. The steepest step fell from 21% to 16% of the rise. Shifting the strip by a pixel gives overlapping ranges of 6–26% and 24–51%. The lower edge still forms a point.

![Medium shaded walk at frames 0, 24 and 36, enlarged three times](../screenshots/realism/crowd-nape-fade-walk.png)

Run the game’s `people_hair_profile.gd` with `--fixed-fps 60 --disable-render-loop` and an output directory followed by `Laptop`, `Laptop eyes` or `Medium`. Across 37 shaded frames the two median ridge scores fell from 1.43 and 0.73 to 1.28 and 0.52. The first maximum rose from 2.91 to 2.94. The face is still underlit.

![Suburb 7 at 17:15 on Laptop from the front, 43°, 90° and 125°](../screenshots/realism/crowd-nape-fade-street.png)

The morning replay found all 34 residents indoors. In the evening replay I placed the test subject in the same outdoor resident slot for each pair. Only the mesh changed in the paused scene. Each image settled for 12 draws with one detailed and 19 shared residents visible. In this light the difference is small even in the rear view. The street replay logged an unclaimed Ambience string name on exit.

## Linux measurements

Across five seeds and five hair colours in both detail tiers, 15 of 50 meshes changed. Each changed exactly 64 normals, all on detailed dark cuts. All other arrays matched. Building the hair alone took 1.67 → 1.63 ms median over 80 four-build blocks per version. The paired difference varied from a median of −33 µs to +852 µs at p95. No speedup is established.

On this four-CPU-quota EPYC VM with Godot 4.5.2 Vulkan llvmpipe, five detailed and 123 shared people retained 35 draws and 974,985 primitives on Laptop, 15 and 324,995 on Medium. After 14 warmups per version, I alternated the five detailed meshes in ABBA and BAAB blocks. I timed the final four of eight forced draws with readback per block. A used the prior mesh.

| Median ms across 16 samples each | Prior | Revision |
|---|---:|---:|
| Laptop | 1097 | 1033 |
| Medium | 1000 | 1104 |
| Medium, reversed blocks | 1125 | 1240 |
| Medium, prior mesh created first | 1059 | 1021 |

Medium was about 10% slower in two runs. The difference reversed when I swapped the order of mesh creation. Laptop also changed direction between blocks. The cause remains uncertain. These measurements cannot establish performance on an M2-class Linux GPU or a Mac.

The Linux walk now records whether a slow statistics check included a request. The call time covers submission only. It excludes the asynchronous reply. The trace keeps the slowest check and actual request independently.

In the supplemental native Laptop minute, 8,525 frames had a 13.24 ms p99. Frame 48 failed the 100 ms ceiling at 199.62 ms. There was no request. Grass took 40.1 ms, the environment 27.0, people 22.2 and trace recording 40.4. The VM reported 80 ms of CPU steal in the sampling interval, which can overlap these timings. The longest request took 5.68 ms on frame 891. The original 255.7 ms hitch remains unexplained.
