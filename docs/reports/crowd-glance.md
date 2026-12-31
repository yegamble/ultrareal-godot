# Holding a street glance at five metres

Tier 2 Characters remains open. The earlier [repeat control](crowd-temple-contour.md) exposed a second dark line under a shaded eye. Run `people_street_profile.gd` with `--fixed-fps 60 --disable-render-loop` and arguments `<fresh directory> suburb:7 Laptop hold-lid`. At 43° the camera stays put for 72 draws. Each block settles for 11 draws then checks 13. A later failure cannot hide in an early pass. The regular replay keeps its original timing.

![Street replay before and after, front to rear quarter](../screenshots/realism/crowd-glance-street.png)

## From lash to cheek

In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) the shaded eye reads as one dark group. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) the margin brightens gradually. In nine frames from each, the four-pixel strip three rows below the lash had recovered 80% and 92% of the brightness difference to the cheek. Only 2 of 126 overlapping strips darkened from row two to three. Different faces, exposure and blur make these rough guides.

The resident tilts his head down but looks sideways relative to it. A temporary colour probe put the missing light on the upper side of the tear trough. A stronger reflection across the whole lid cleared the stripe but left recovery near 60%. A narrower arc follows the cheek, fading as the eye closes, the gaze centres or the skin shows a deeper fold. Independent review favoured that arc at 43°, and saw a slight bright ridge in front. The sockets still look red and the gaze stiff.

![Draws 11, 17, 23, 35, 41, 47, 59, 65 and 71 enlarged three times](../screenshots/realism/crowd-glance-hold.png)

In each pair the upper row shows 30bccd2 and the lower row shows the change. At 43° the three blocks passed 13/13 each, up from 0/13, 6/13 and 13/13. The median dips fell from 6.38%, 5.08% and 3.49% to zero. Median iris contrast held at 41.5–44.3%. Across seven overlapping four-pixel strips per draw, 131/273 darkened from crop row 101 to 102 before and 0/273 afterwards. Median recovery rose from 44% to 74%, with 68% in a separate trial of the same arc. The camera and pose matched, but a background door changed. Temporal reconstruction and blink timing can also vary across runs.

Both front eyes passed 13/13. The Medium walker kept a 28.9% lid step, 53.1% contrast and five pixels of width. Blink checks passed on both presets. In the moving profile the shaded temple step stayed at 2.50 levels with 25.8% hair contrast. The rear hair still looks painted on and the exposed crown dominates some shaded angles.

![Five walking residents on Medium](../screenshots/realism/crowd-glance-still.png)

![Three shaded profile frames on Medium](../screenshots/realism/crowd-glance-walk.png)

## Timing the people update

During verification of #171, a local High walk hit 83.45 ms in the people update. A separate Linux trace hit 60.987 ms. In frame 3289 the first of two nearby people finished eye tracking by 1,542 µs and began the guide check at 61,859 µs. The upper-body and leg phases for both people together took 266 µs. That leaves at least 60,051 µs between the two phase timers. The heartbeat was 60.27 ms late. The wider sampling interval recorded 30 ms of virtual CPU steal. These observations do not establish a cause.

The trace now returns the existing upper-body finish tick, records the gap before the leg timer and aligns the longest such window to Linux scheduling samples. It stays within the previously unassigned time. The solver reuses thigh length, direction and arm clearance during seated reaches. Against the previous method, all joint rotations, offsets and root transforms matched over 2,520 sitting and standing poses across four builds and three seeds. The [historical 255.7 ms hitch](crowd-temple-gradient.md) remains open.

The seated reach alone took 6.85 → 5.82 µs per call on one elder, medians of eight alternating batches of 5,000 solves per version. Times varied across batches.

With fixed meshes and lights, five detailed rigs and 123 shared people, only the detailed material changed. Both versions loaded the same way. After ten warmup draws each, ABBA, BAAB, BAAB and ABBA blocks kept the last three of four draws each. Medians below use 24 samples per version in ms including readback. CPU sums all process threads at 10 ms resolution.

| Linux Vulkan llvmpipe | Elapsed before → after | CPU before → after | Draw calls | Primitives |
| --- | --- | --- | ---: | ---: |
| Laptop sun | 1,397 → 1,436 | 2,730 → 2,790 | 35 | 974,985 |
| Medium shade | 1,205 → 1,185 | 2,420 → 2,350 | 15 | 324,995 |

Elapsed differences between the two pairs of block medians per group were Laptop +79, +24, +74, -369 ms and Medium +13, -86, -9, +39 ms. Positive means slower. The four-CPU VM has no hardware GPU. These timings do not establish a speedup or predict M2 or MacBook Neo performance.
