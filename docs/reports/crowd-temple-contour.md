# Hair and the lower lid at five metres

Tier 2 Characters remains open. These are native game crops from 5355ee1 above the revised version. The Laptop street replay uses suburb:7 at 17:15, a 42° vertical field of view and 1600×900. Each view of the same speaking resident settles for 11 draws before retaining 13.

![Front, oblique, profile and rear quarter](../screenshots/realism/crowd-temple-contour-street.png)

## Short hair in shade

In nine frames of [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.27,16.54) and seven of [MOT17-13](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.04,20.28), the short side thins gradually as it approaches the forehead. Lighting, lens blur and the haircut differ. The game resident has a deliberately bare crown. His clipped side turned a much sharper corner above the ear.

For seven rows above the ear, normalize between two skin and two hair pixels, then sum fractional coverage. Measure the largest difference from the mean of adjacent rows and the median steepest single pixel transition. In the videos those medians were 0.38 and 0.33 px, and 18% and 28% of the transition. The replay rejects a bend over one pixel, a step over 75% or less than 15% local contrast on the majority of samples. The separate coverage and seam checks still apply.

Thin the forward tips beyond the dense band and end the rear overlap sooner. In one paused scene the median bend at 43° fell from 0.34 to 0.19 px and the profile seam from 3.68% to 1.25%. A second scene gave 4.40% to 1.85% for the seam. Extra density in front of the ear sharpened the tip for little visible gain, so it was dropped.

In the fresh street replay, one detailed and 19 shared residents were visible both times. Background activity varied. The upper and lower side patches remained 21.5% and 26.1% darker than skin. The profile seam fell from 3.98% to 0.72%. Both views passed the contour test 13/13 before and after.

| Angle | Bend, px | Steepest step | Independent crossing check, px |
| --- | --- | --- | --- |
| 43° | 0.57 → 0.60 | 55% → 43% | 0.74 → 0.51 |
| Profile | 0.80 → 0.58 | 50% → 40% | 1.23 → 0.40 |

The independent review traced a single brightness crossing, varying both endpoints by one pixel either way and using five thresholds from 40–60%. The last column gives the median across 45 variants. That check improved at 43° while integrated bend slightly worsened. The side still reads too faintly, at 82% of temple brightness compared with 71% and 59% in the clips. The next target is the transition from the bare crown to the darker back.

![Draws 11, 17 and 23 in each view at three times native scale](../screenshots/realism/crowd-temple-contour-band.png)

## Eye to cheek

In nine frames each of [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) and [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) the four-column strip recovered 80% and 92% of the lash-to-cheek brightness difference three rows below the darkest row. Use the mean of rows four and five for local cheek brightness. These are small, tracked samples.

An iris change produced 22 dips in 91 overlapping strips at 43° against zero in the control. A slight reflection shift failed all 13 draws in one replay. In three further replays, rotating two trials and a control through all three positions in the draw sequence showed a strong order effect. All three had zero median dip when drawn first. Even the original had a 2.77% dip when drawn last. Draws share temporal history and shader time can advance during a paused pose. A brighter lower margin also failed the Medium walk at 31.1% against the 31% limit.

Moving the light still lower passed the walk at 29.8% but left 38 dips in 91 overlapping strips in the angled street replay. In a separate run, bracketing that trial with the same control shader gave 13/13, 8/13 and 6/13 passing draws. The second control failed with a 5.10% median dip. Repeat this with fixed blink time and equal temporal history before attributing the stripe to a specific surface.

![Same control material at 43° before and after the trial, four times native size](../screenshots/realism/crowd-temple-contour-lid.png)

Kept the original eyelids. Both front eyes and the angled eye passed 13/13 in the final replay, with 38.6% iris contrast at 43°. Recovery was 63%, still below both clips. The Medium walker retained a 28.9% step and a five-pixel eye. The moving hair step held at 2.50 levels and contrast changed from 26.7% to 25.8%.

![Medium walk in shade at frames 0, 24 and 36](../screenshots/realism/crowd-temple-contour-walk.png)
![Laptop residents in sunlight](../screenshots/realism/crowd-temple-contour-sun.png)

## Linux cost

The vertex shader changes only dark receding cuts. The shared crowd, textures, lighting, geometry, view distance and population are unchanged. All comparisons kept five detailed rigs and 123 shared people. The Laptop and Medium blink checks passed.

The first two runs switched both the material and the mesh resource, using identical geometry. The pooled median draw and readback time rose from 1,096 to 1,140 ms on Laptop and 1,278 to 1,469 ms on Medium. Each run took the last three draws of six in ABBA then BAAB order, reversing the order on the second run. A further run with shorter blocks also showed more CPU time on both presets.

Holding the mesh resources fixed and loading both shaders the same way gave these medians in milliseconds. Each shader had 24 samples per preset, the last three of four draws per block in ABAB, BABA, ABBA, ABBA groups after warmup. CPU time sums process threads at 10 ms resolution.

| Preset | Elapsed before → after | CPU before → after | Draw calls | Primitives |
| --- | --- | --- | ---: | ---: |
| Laptop sun | 1,297 → 1,219 | 2,485 → 2,395 | 35 | 974,985 |
| Medium shade | 1,337 → 1,252 | 2,630 → 2,490 | 15 | 324,995 |

Two groups went each way on each preset. The contradictory timings leave the performance effect unresolved. The four-CPU Linux VM uses Vulkan llvmpipe software rendering. M2-class GPU cost, MacBook Neo performance and the [historical hitch](crowd-temple-gradient.md) remain unverified.
