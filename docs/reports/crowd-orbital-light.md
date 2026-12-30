# Where the brow meets the eyelid

In [MOT17-09 at 14.83 and 15.07 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.10), a dark sweep above the eye curves into a half-lit socket. Two 5 × 2 brow patches were 37% and 41% darker than nearby forehead skin. In [MOT17-02 at 15.17 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15.16,15.4), the shaded face retains a broad shadow even as the brow and lid merge. Compression, age, viewpoint and exposure differ. The video samples guide the shape only.

An unlabelled review found isolated pupils in the original, pencilled arches in the trial and a softer socket under the slightly lower, broader shadow in the revision.

![Pan with original, higher arch and softer shadow for Laptop, followed by Medium](../screenshots/realism/crowd-orbit-pan.png)

Rows within each preset show 1e809ee, trial and revision at pan offsets 0, 4 and 8 px. All crops retain native pixels at 1600 × 900 and 42° vertical field of view. Use `res://devtools/people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop` and `-- <out> age Laptop bridge`, then Medium.

| Weakest of both eyes over nine frames | Laptop, original → trial → revision | Medium, original → trial → revision |
|---|---:|---:|
| Brow centre | 15.4 → 21.0 → 21.2% | 16.9 → 21.3 → 22.6% |
| Two pixels out | 11.2 → 15.4 → 16.0% | 11.9 → 15.1 → 16.3% |
| Light between centre and lid | 2.1 → 6.5 → 7.2% | 3.8 → 8.1 → 8.8% |

Compare a 3 × 2 shadow and the lit row above the eye with a 3 × 3 forehead patch. Main failed both pans at the new 18%, 13% and 4% regression floors.

## In the street

![Front, three-quarter and profile on the paused suburban walk, previous above revision](../screenshots/realism/crowd-orbit-walk.png)

These next three panels isolate the brow change at 55c4a5c. Repeat the [80-year-old walker](crowd-neck-profile.md) at tick 102 and 1.28 m/s in suburb 7, Laptop at 17:15. Hold one detailed and 19 shared figures. Orbit at 5 m, rotating the root for the profile. After 12 draws per material the front face changed by 1.98 luma levels on average, less than the 2.45 between identical baselines. Temporal history limits this comparison.

![Five people, each pair before and after, neutral and speaking in sun then speaking in shade](../screenshots/realism/crowd-orbit-cast.png)

Five residents aged 35–77 at 5 m. The first two pairs use Medium in sun and the third uses Laptop in shade. Each pair shows original then revision.

![Speaking profile turn on Laptop, original sequence followed by revision](../screenshots/realism/crowd-orbit-speaking.png)

Frames 24, 30 and 36 on Laptop. The red profile still loses its eye during the turn.

## The disappearing eye

![Walking turn on Medium at ticks 6, 12, 18 and 24, original above revision](../screenshots/realism/crowd-orbit-iris.png)

The 22-year-old in `residents Medium turn` lost the iris twice on main. The check now saves all four samples even after a failure. Keep the same 11% minimum. Compare a 2 × 2 core with patches three pixels to either side, relative to cheek luminance. The same measure gave 32% in MOT17-09 and 28% in MOT17-02, where a shadow obscures one flank.

| Treatment | Tick 6 | 12 | 18 | 24 |
|---|---:|---:|---:|---:|
| Main | 12.4% | 6.8% | 9.6% | 19.9% |
| Earlier brows from 37f1ae3 on the current mesh | 12.3% | 7.0% | 9.6% | 20.2% |
| No outer lid rise in the mesh | 13.2% | 9.5% | 9.4% | 19.9% |
| Brighter corners | 14.5% | 12.3% | 11.3% | 20.3% |
| Darker pupil | 17.0% | 13.4% | 11.9% | 20.1% |
| Softer core and wider ring | 21.7% | 17.5% | 13.3% | 18.1% |

Brighter corners alone cost two of five pixels of sunlit eye width. A darker pupil restored width but left pinpoints on the tied-haired and bald walkers. Spreading pigment over the rim raised the darkest pixels from 35 and 30 to 52 and 48. At tick 12 the original and final samples still find the core at (579, 323). The last sample shifts by a pixel and loses contrast.

![Sun on Medium, then shade on Laptop, previous above revision in each pair](../screenshots/realism/crowd-orbit-residents.png)

`residents Medium check-lid` kept all five pixels and raised median iris contrast across six eyes from 14.4% to 17.9%. `residents Laptop shade check-socket` retained the falloff below the eye.

![Blink at five metres with original above revision for each state](../screenshots/realism/crowd-orbit-blink.png)

Hold the walking pose on Medium. Shift the eye offset from −0.015 to +0.021 over ticks 10–17. Close from tick 10 to 14 and reopen from tick 16 to 23. The pairs show ticks 10, 12, 16 and 29. Temporal reconstruction softens the blink. Dark sockets and grooves in tied hair still give the models away.

[Performance and remaining stalls](../../BENCHMARKS.md#brows-and-moving-eyes--2026-12-30)
