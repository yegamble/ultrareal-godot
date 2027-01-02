# The closed mouth and tied hair at five metres

In [MOT17-09 at 14.97 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.1) and [MOT17-02 at 13.60 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73), a short crease survives the turn. Hair descends gradually toward the ear. The shaded game walker lost the mouth and had a horizontal ledge above the temple.

![Laptop street, 87225f0 above revision](../screenshots/realism/temple-mouth-street.png)

Reproduce with `--fixed-fps 60 --disable-render-loop -s res://devtools/people_street_profile.gd -- <out> suburb:7 Laptop walker`. The second fixture resident walks at 1.28 m/s for 65 ticks. Hold the pose at 17.25 h and sample draws 11–23. Both runs used a live near slot. The streamed shared count was 24 then 25. The fixed crowd below isolates cost.

| Median across 13 draws | Original | Revised |
|---|---:|---:|
| Profile lip contrast at (140,124) | 8.0% | 15.5% |
| One pixel inward against darker flank | 3.4% | 9.7% |
| Frames inside existing mouth pan bounds | 0/13 | 13/13 |
| Hairline drop at 43°, x 159–164 | 0.56 px | 2.94 px |
| Hairline drop at 90°, x 144–148 | 0.70 px | 3.32 px |

Use `profile_crease` on the 320×224 crops. The oblique video samples gave 12.5% at (188,141) and 16.4% at (540,242). Interpolate where display luma first rises through 65 from the hair at row 92 into skin. Over four columns the clips gave 3.78 px (x 205→209, threshold 120 from row 100) and 3.18 px (x 531→527, threshold 32 from row 220). Scale, angle, exposure and compression differ. These observations guide visual review.

## Feedback

From left to right, original, faint trial, stronger trial and the final softer corner. Each row shows a different draw enlarged 3×. An independent reviewer spotted a hard endpoint in the stronger trial. The final shader spreads the existing corner shadow into the cheek on clean-shaven faces in profile.

![Draws 11, 14 and 17](../screenshots/realism/temple-mouth-trials.png)

Straightening the roots removed folded triangles in the first two strips above each temple on two heads across seeds 0–253. The dark tip in front of the ear still looks pointed. The lower lip needs a more distinct silhouette.

![Laptop sun, Medium sun and older residents in shade, each before and after](../screenshots/realism/temple-mouth-angles.png)
![Medium turn at ticks 0, 6, 12, 18 and 24, original above revision](../screenshots/realism/temple-mouth-turn.png)

Moving iris contrast changed by at most 0.2 percentage points. The 37-frame Medium walk retained 19.55% shaded hair contrast. The talking control retained the outer eye in all 13 profile samples. Both mouth pans passed.

## Linux cost

Godot 4.5.2, Vulkan llvmpipe, four CPUs, 1600×900 FSR2. All ten shared meshes matched byte for byte. Near vertex and index counts held. Each run kept five near and 123 shared residents. Times include readback, with 24 warmed samples per version per run.

| Preset | Draws | Primitives | Original → revised, ms | Reversed order, ms |
|---|---:|---:|---:|---:|
| Laptop sun, 75% | 35 | 976,068 | 1,129 → 1,112 | 1,156 → 1,236 |
| Medium shade, 80% | 15 | 325,356 | 1,232 → 1,210 | 1,143 → 1,194 |

Both comparisons changed direction when the order reversed. Across 16 adjacent pairs of three-frame blocks the median difference was +32 ms on Laptop and +53 ms on Medium. Pooled medians rose 5.5% and 2.1%. A slowdown is possible. Retest on a laptop GPU. No M2-class GPU or Mac was available. The historical 255.7 ms hitch remains unattributed and the Tier 2 character task stays open.

## Headless walk

After those captures the full run at 48cad7b failed High IPC at frame 2545. The frame took 203.59 ms, including 200.41 ms in people. One shared resident took 192.18 ms. At least 186.10 ms was movement setup, with zero mesh jobs. The ordinary log omitted the resident breakdown. It now retains the floor query flag, time to reset a returning pose, and the independent slowest buffer write. Reset time is part of setup.

With those diagnostics, paired IPC runs on the same four CPUs peaked at 40.0 ms on main, 75.3 and 107.9 ms on the branch, then 59.1 ms on main. Both branch misses overlapped late heartbeats. The peaks shifted to hair and bone updates. A separate 114.3 ms frame overlapped 100 ms of CPU steal on the sampled vCPU. This does not settle the cause. No time was deducted.

The final pose change reuses the same damping factor and half displacement. Across 4,200 updates on ten residents the joint transforms, hair state, gaze and speech matched the previous solver exactly. The 128-person CPU test averaged 6.94 ms, peaking at 29.44 ms. This is a different workload from the street walk.
