# Cheek contour on a turn at five metres

The black jacket walker's cheek sloped almost straight from the cheekbone to a pointed chin. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) the leading edge stays broad longer. Its median retreat between a quarter and halfway down the eye-to-chin span was about zero pixels in frames 445–453. Changing the luma threshold from 80 to 110 kept that result. [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) shows how shade softens this edge. A pole and jacket obscure the outline. The people differ in build, pose and lighting.

In each pair 9844d40 is above the revision. The Medium turn shows ticks 6, 12, 18 and 24. The second strip enlarges a diagnostic render with unlit head and hair colours three times.

![Native turn sequence](../screenshots/realism/crowd-jaw-turn-motion.png)
![Silhouette check](../screenshots/realism/crowd-jaw-turn-mask.png)

The detailed mesh now rounds the lower cheek where two width traits made the jaw especially narrow. At 20° the exposed edge stood −0.25 to +0.20 mm off a straight line on three walkers. It now stands 1.04–1.98 mm outside that line. The regression projects both sides of the actual rings at 38%, 26% and 13.9% of head height from the chin.

At ticks 18 and 24 the edge retreated 2.54 → 1.74 and 4.07 → 3.19 pixels respectively. Interpolate the half-height green minus red edge, taking three-row medians 7 and 13 rows below the eye. The first two turns showed no change there. Blind review found no clear winner at native size. The chin still blends into the neck. Extending the curve down around the chin produced eight new inward bends over 2° in a 28-person check. Discarded that trial. Inspect the join where the neck radius overtakes the jaw next.

## Checks

Run `people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop`, an output directory and `residents Medium turn`, `residents Medium check-lid check-tied check-rest`, `residents Laptop shade check-socket` or `residents Medium side check-temple check-jaw`.

![Medium sun and Laptop shade](../screenshots/realism/crowd-jaw-turn-cast.png)
![Side and oblique views](../screenshots/realism/crowd-jaw-turn-side.png)

Jaw shadow measured 12.0% in profile and 33.1% on the tied walker. Minimum moving iris contrast was 12.8%. The mean difference between detailed and shared jaw normals increased from 1.98° to 3.26° on the canonical female model. The 4° check passed with little room on some additional builds. The [Laptop street replay](crowd-nape-corners.md) kept one detailed and 19 shared residents. All 65 eye samples and 13 rear hair samples passed. The blue jacket is a control with a deliberately bare crown.

![Laptop street replay at draw 17](../screenshots/realism/crowd-jaw-turn-street.png)

Both builds failed the old `residents Laptop speech` check at 86.3% on the same bearded face. Across columns 822–824 the four row means were 40.7, 29.3, 27.3 and 45.0. The old lower rim was inside the dark band. The [two-row check](crowd-speaking-lips.md) gives 66.1% on both builds, retains the 82% ceiling and checks the 22% floor on each row.

![Laptop speech at tick 132](../screenshots/realism/crowd-jaw-turn-speech.png)

## Linux costs

Godot 4.5.2 ran with Vulkan llvmpipe and a four CPU quota. The change runs when building detailed meshes. All ten cast members kept identical indices and vertex counts, with byte-identical shared meshes. Five detailed and 123 shared residents remained in the render test. Laptop sun held at 35 draws and 974,985 primitives, Medium shade at 15 and 324,995.

Median milliseconds across 24 warmed draws per version including readback follow. The first three trials switched between separate material resources with identical shader code. Keeping the production material fixed reversed the direction on Laptop. The results leave the rendering cost uncertain. No M2 or Neo hardware was available.

| Trial | 9844d40 | Revised |
|---|---:|---:|
| Laptop | 1096 | 1172 |
| Laptop, reversed order | 1172 | 1291 |
| Medium | 1178 | 1189 |
| Laptop, same material | 1294 | 1174 |

In 300 alternating pairs of full builds the median thread time was 36 ms on both revisions. The 95th percentile went from 65.6 to 67.9 ms. One baseline and five revised samples exceeded 250 ms. A second, instrumented run reversing order had one and four wall times over 250 ms, including both versions of an identical mesh. At the 351.5 ms peak, 324.4 ms elapsed in the trunk including the head. Linux recorded about 149 ms of queue delay and 190 ms of CPU steal on that core. These counters can overlap. The game builds these meshes on workers. This probe cannot attribute the historical 255.7 ms frame.
