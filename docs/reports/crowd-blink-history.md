# A pinprick during a turn blink

Tier 2 Characters remains open. At five metres, a single dark pixel survived as the lid covered the iris. In [MOT17-02 in shade](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=13.46,13.73) the orbital shadow is broad. In [MOT17-09 in mixed light](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10) the dark edge connects to the lash. The darkest isolated pixels in three and six sampled eye patches were 1–2 and 5–17 levels below their darkest direct neighbour. Exposure, blur and head size differ. Neither sequence resolves the timing of a blink.

## Five residents

Each pair shows ffbe9fe above this revision. Frame 12 at original size in Medium sun and Laptop shade, followed by enlarged frames 10, 12, 16, 18, 23 and 29.

![Five residents during closure](../screenshots/realism/crowd-blink-history-cast.png)
![Frontal and angled eyes in sun](../screenshots/realism/crowd-blink-history.png)
![Frontal and angled eyes in shade](../screenshots/realism/crowd-blink-history-laptop.png)

Run `people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop` and `<directory> residents Medium blink-pulse`, then Laptop. The existing 25-level limit now includes frame 12 and both reopened samples, 23 and 29. The old shader failed on 12. The new shadow follows the upper lid using its existing falloff. A weaker version left a 25.5-level speck on frame 29.

| Six 9×6 eye patches | Worst dark speck over eight draws | Frame 12 | Frame 16 response | Frame 29 residual |
|---|---:|---:|---:|---:|
| Medium | 29.7 → 20.0 | 29.7 → 11.3 | 37.6% → 35.8% | 25.1% → 20.0% |
| Laptop | 11.5 → 11.3 | 3.7 → 4.0 | 32.0% → 34.0% | 23.3% → 22.1% |

[Response](crowd-closing-lids.md#temporal-response) measures similarity to a sustained closure using ffbe9fe controls. Medium lost some closure signal but recovered more cleanly. A blind review preferred the frontal recovery and found the prior angled eye narrowed more clearly. Both still read as squints.

## Still gaze

A separate stress test held gaze at zero and used a temporary copy of the shader to start each spontaneous cycle at draw 8 or 8½. It replaced the clock with `fract((frame − start) / (60 × (3.05 + 2.2 × trait)))` and disabled turn blinks. A trial that shaded all blinks raised the worst isolated dot from 117.3 to 120.9 and 121.7 to 122.9. The final change scales shadow by the turn contribution and reuses the actual lid opening, including overlapping blinks. All 42 spontaneous strips (draws 6–26) matched ffbe9fe byte for byte. The existing fixed-gaze artifact still needs work.

![Stress test at draw 8 start, draws 8, 11, 12, 14, 18 and 24](../screenshots/realism/crowd-blink-history-still.png)

## Street and motion

![Front, 43°, profile and rear quarter at draw 17](../screenshots/realism/crowd-blink-history-street.png)

The [Laptop street replay](crowd-iris-edge.md) kept one detailed and 19 shared residents in both runs. All 65 eye samples passed. The 43° temple check passed 12/13 samples and the profile retained hair at both heights in 13/13. The moving Medium turn kept at least 12.8% iris contrast and backlit hair held 19.55% contrast. The street pose has no turn blink. Differences in lighting history and neighbourhood activity make it a regression check only.

The clipped cut still ends in a wedge. Across the rear crop at x 146–164, the median brightness midpoint over draws 11–23 dips 4.6 px below the line between its ends. Compare a hair mask with the neck shadow before changing the cut.

## Linux cost

Five detailed people held halfway through a turn blink alongside 123 shared rigs. The shader reuses the corner falloff without adding texture reads, pose work or geometry. Godot 4.5.2 on a four-CPU Linux quota, Vulkan llvmpipe, 1600×900. [Alternating renders](crowd-stubble-rise.md#linux-cost), 24 samples per version and preset including readback.

| Preset | Median wall ms | Median process CPU ms | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop sun, 0.75 | 1,025.2 → 1,026.7 | 1,995 → 1,990 | 35 | 974,985 |
| Medium shade, 0.80 | 1,033.7 → 1,047.5 | 2,065 → 2,085 | 15 | 324,995 |

Paired wall differences ranged from −67 to +36 ms on Laptop and −48 to +58 ms on Medium. No clear speed change. Software rendering cannot establish M2-class GPU or MacBook Neo performance. The historical [255.7 ms hitch](crowd-temple-gradient.md) remains open.
