# Speaking through a beard at five metres

Tier 2 Characters stays open. [MOT17-09 at 17.20–17.40 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=17.2,17.4) shows a gradual transition into short fibres as a head turns. An earphone cord partly obscures the jaw. The denser beard in [MOT17-13 at 20.28–20.64 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.28,20.64) reads as one mass. That head spans about 20 pixels, too few for a brightness target.

The first three comparisons show 9034627 above the beard revision. The camera is five metres from the eyes with a 42° vertical field of view. Coordinates below refer to the 1600×900 source frames.

![Suburb 7, front, three-quarter and profile](../screenshots/realism/crowd-beard-street.png)

Laptop at 17:15, suburb 7. We paused a staged conversation at tick 132 and swapped one mesh and material. Each view settled for 12 draws with 21 other models. Background and temporal reconstruction can vary. Only this street replay disabled LLVM optimisation.

In profile the mean largest one-row drop into the beard fell from 16.5 to 11.6 (Pillow L, x780–789, y458–478). The first crossing below 125 moved down 1.9 pixels. Obliquely the lip cleared both adjacent rows by over ten levels in five of nine columns, up from zero (encoded Rec.709, x795–803, y475). Frontally it rose from six to seven (x804–812).

![Medium sun, Laptop shade, Laptop sun and Laptop profile](../screenshots/realism/crowd-beard-views.png)

An independent review found little difference at native size in the first trials. The sideburn looked painted. One full cut now curves lower, and the shader lets more skin through dark roots and tips. In shade, mean peak drop across the blue vest’s beard went from 10.38 to 8.54 to 7.46 after widening the transition (x538–550, from y448 through two rows past the first crossing below 37, ending by y467).

![Two speakers over 25 frames, every sixth tick shown](../screenshots/realism/crowd-beard-turn.png)

The shaded mouth still loses detail, and the edge near the ear remains sharp. Use `people_five_metres.gd` with `residents Laptop moustache`. Both sides failed on main. Tip-to-lip ratios rose from 0.395 and 0.537 to 0.626 and 0.756. The close beard replay found zero exposed pixels.

## Linux cost

Godot 4.5.2 on an EPYC VM with four CPUs of quota and llvmpipe. Five detailed models and 123 shared residents, identical draw and primitive counts (Laptop sun 35 and 974,985, Medium shade 15 and 324,995). Median draw plus readback in milliseconds, baseline → revision.

| Runs | Laptop | Medium |
| --- | --- | --- |
| Both launch orders, 10 draws after 4 warm-ups each | 1508 → 1729 | 1654 → 1505 |
| Both orders, 20 draws after 10 warm-ups each | 1455 → 1534 | — |
| Same session, swap five detailed models | 1644 → 1522 | — |

The last run held the shared crowd fixed, warmed both versions, then measured eight draws per block after two settling frames in ABBA BAAB order. One initial Laptop draw took 23.36 s. A Laptop regression remains possible. No reliable speed gain or real Mac measurements. The historical 255.7 ms hitch remains open.

## Animation and frame timing follow-up

Compared with ad92e4c, the rig now reuses the current pose and rig references. The crowd caches three fixed dimensions and shares the leg solve when the two ankle targets coincide. Two interleaved 205-pair trials saved a median 109 and 174 µs per 128 walkers, 50 and 86 µs for mixed activities. The isolated rig replay saved 0.46 µs per update. All 61,440 crowd updates and 28,896 local bone transforms matched their controls.

The earlier 38.5 ms satchel interval included the decision to skip the reach. The trace now reports actual calls and separate time windows for the longest check and rig placement. A High IPC walk failed at 86.8 ms of people work, including 45.2 ms in gaze and spine and no satchel reaches. High native peaked at 48.3 ms. Laptop native failed at 148.9 ms in frame 251. An independent sampler went 252.4 ms between observations, overlapping 80.6 of 83.0 ms in visibility. The heartbeat was 186.4 ms late. The enclosing CPU counters span other work. These samples cannot isolate the cause of the historical 255.7 ms hitch.

The two 1600×900 crowd frames and all 25 Laptop turn frames matched ad92e4c pixel for pixel. The crops below show five detailed models within the 128-person scene. The top row uses Laptop in sun, the bottom Medium in shade. Same draw and primitive counts. Median draw plus readback over ten samples after four warm-ups was 1529 → 1529 ms on Laptop and 1335 → 1407 ms on Medium, one pair per preset on llvmpipe. These draws replay a held pose and exclude per-frame simulation. The cropped hair still ends abruptly behind the ear, and the shaded eye sockets read too dark.

![Five-metre crops with 123 shared residents behind the speakers](../screenshots/realism/crowd-beard-density.png)

### Checking the gaze spike

On 2e283d7 the full local suite failed one test. Laptop frame 556 spent 90.8 ms in people, including 54.1 ms across four gaze and spine steps. Three rotation variants reproduced 28,800 poses each but did not speed up the full walk. We kept the original motion.

The trace now separates aiming, rotations and eye and cheek movement within the same longest step. With the sampler on a separate vCPU, Laptop frame 2051 spent 77.3 ms in people. That step took 11, 14 and 1 µs respectively. Visibility took 37.8 ms and upper-body targets 37.8 ms. High native peaked at 100.1 ms with a 96.4 ms sampler gap. Swapping CPU affinity did not eliminate spikes. In another Laptop frame, 83.3 ms landed in batch setup. Between 11.8 and 91.8 ms into the frame, the sampled thread and CPU steal counters stayed flat. In the next 9.5 ms they advanced by 83.8 and 90 ms respectively. Late accounting prevents attributing those intervals to a specific call. Neither counter is deducted from the tests.

Both crowd images and all 25 turn frames still matched after splitting the timer. Repeat draw plus readback medians were 1847 and 1386 ms on Laptop and Medium, with unchanged model, draw and primitive counts. The software timings vary substantially even for an identical image.

### Contact shadows and the heartbeat

The local suite on 1939bbc missed a deliberate 400 ms stop. The heartbeat now signals readiness after its first timestamp and covers time between wakes through shutdown. After joining, only the overlapping delay counts toward each stalled frame. A regression keeps an adjacent stall visible. All 20 stop and resume trials passed. The next full suite on 004e64b passed the heartbeat checks, but Laptop frame 928 took 125.7 ms in people, including 11.5 ms under contacts.

In MOT17-09 at 17.0–17.2 s the rear heel rises over a small toe shadow. In [MOT17-02 at 12.0–12.4 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12,12.4) the leading sole flattens as the rear foot rolls forward. Sharing dimensions and fade kept both projections independent. Across 60 paired blocks of 1,200 updates the median saving per person was 0.54 µs standing, 0.74 µs walking and 0.52 µs walking with distance fade. All 7,200 slot checks matched. These savings cannot account for the spike.

![Ten contact projectors in a five-metre walking replay, cropped to the central shoes](../screenshots/realism/crowd-beard-contacts.png)

Both 128-person frames matched ad92e4c byte for byte. Laptop sun above, Medium shade below with the projectors explicitly enabled for this comparison. Standard Medium uses screen-space occlusion. Ten held draws plus readback after four warm-ups gave medians of 1498 → 1733 and 1341 → 1615 ms respectively. This excludes the contact update. A separate Laptop walk with the sampler on CPU 0 and the game on CPUs 1–4 peaked at 34.4 ms in people but failed at 12.24 ms p99. No quota throttles during that run.

### Profile feedback at five metres

MOT17-09 at 17.10–17.40 s shows a softer transition behind the ear. MOT17-13 supports the broad shape only. The two lower rows of close receding cuts now taper surface normals and hair coverage together toward the ear. The mean steepest one-row rise behind it (Pillow L, x798–808, y455–467 inclusive) fell from 15.55 to 11.27 in Laptop side light and 6.64 to 5.00 in Medium shade. Two wider fades gave 11.73 and 12.00 in side light. These are game comparisons with 33a80af. The controlled views use separate launches, ten draws and the same speech pose, with the sun direction reflected across X for side light.

![Threefold nearest-neighbour crops, original left, revision right, side light above shade](../screenshots/realism/crowd-beard-profile.png)

The suburb replay changed only the mesh on the speaker, with 20 other people visible. The profile result was smaller at 12.73 → 11.18. The independent review saw little difference from the front or at an angle. In the 37-frame Medium walk the two measured nape ridges peaked at 1.61 and 2.25 against the existing limit of 4. Four of the five subjects still show a similar upper band. Check the temple and transitions between detail levels next.

![Suburb 7 at 17:15, previous mesh above the new one](../screenshots/realism/crowd-beard-hairline.png)

![Remaining temple edge, Laptop sun and Medium shade at walk frames 0, 24 and 36](../screenshots/realism/crowd-beard-temple.png)

On 33a80af the full local suite failed at 101.29 ms in High native people, including 55.79 ms in visibility. Skipping one redundant history lookup saved 7–12 µs per 128 stationary residents across three paired trials. Each matched 614,400 actor updates and 28,800 boundary cases. This cannot explain the peak. With all 128 residents, draw and primitive counts stayed unchanged. Median draw plus readback against ad92e4c was 1431 → 1450 ms for Laptop and 1441 → 1344 ms for Medium (ten draws after four warm-ups). In the 25 Laptop turns at most 63 pixels per 880×158 strip changed by more than two channel levels. The software renderer varies between launches.

### The temple and forehead at five metres

Compared with 9d97012. In MOT17-09 at 16.9–17.4 s, the short cut darkens gradually behind the ear. An earphone partly obscures it. MOT17-02 at 11.8–13.8 s shows how deep the shadow around a face can get. MOT17-13 at 20.2–20.6 s resolves a silhouette, too little to measure the cut. With head crops scaled to 35×36, the range of seven row means behind the ear was 8.5–21.5 levels in three frames of 09. The blue vest in the game went from 3 to 7.25. The different heads, light and compression make that a diagnostic only.

![Five metres in Laptop sun, oblique light and Medium shade, previous above revised in each pair](../screenshots/realism/crowd-beard-cuts.png)

The clipped hair now sits 2.4–2.8 mm above the ears across three residents at 230 mm head scale, down from 4.0–4.8 mm. The rear keeps its depth. We eased the upper forehead into the brow at both levels of detail. At 65% head height the neutral model recedes 1.07 mm from the brow, down from 1.90 mm. The corresponding hm08 reference section recedes 0.95 mm. The forehead difference is hard to see in the frontal render.

![Four profile crops at three times native size, previous above revised](../screenshots/realism/crowd-beard-helix.png)

Under Laptop morning sun, the fourth person's bright dash above the ear fell from 23.5 to 7 levels. The second person's dark wedge shrank from 105 to 68 near-black pixels. An independent review still found it conspicuous. Reproduce with `people_hair_profile.gd` at 1600×900 using Pillow L. Measure the largest excess over the two vertical neighbours in x1070–1079, y397–407, then count L ≤ 10 in x526–537, y435–448. For the row means, box-resize the 47×55 crop at (522,415) and take columns 4–7 on rows 14–20.

Uniformly shortening the cut raised one walking ridge median to 1.91, failing the 1.5 limit. Keeping the volume behind the ears brought it to 1.38. Across 37 Medium frames, the two medians rose from 1.05/0.87 to 1.38/1.04 and maxima from 1.61/2.25 to 2.46/2.43, below the limit of 4. Before the sleeve pass, over 25 Laptop frames turning from profile, the 99th percentile absolute change between frames stayed at 9 and 8 levels for the two dark cuts in 95×71 head crops. This short replay cannot rule out shimmer.

### Vest and sleeve

The blue shirt in 09 and the draped strap in 02 show folds and shadow where materials meet. Neither is a quilted vest. In our suburb replay the pale sleeve looked plugged into the torso. Its tucked cap was brighter than the exposed sleeve. The near rig now shades the junction in the existing arm vertex data. That alone left a sliver above the armhole. A second pass tucked the first ring 12 mm lower at adult scale.

![Laptop, suburb 7 at 17:15, front, 43° and profile, earlier mesh above the combined revision](../screenshots/realism/crowd-beard-shoulder.png)

Native suburb 7, Laptop, 17:15, speech tick 132, one detailed and 19 shared people. We swapped meshes in the same paused scene, kept the pose and outfit and settled each angle for 12 draws. The previous sleeve data multiplies by one. An earlier hair-only replay timed out during shutdown. This combined replay finished cleanly. Exposure can drift between draws, so compare neighbouring regions in each frame.

In the front view, 30 of 42 pixels over the shoulder were sleeve-like before and zero after (blue minus red < 82 at x763–776 and y495–497, zero in the three rows below on both). In profile the sleeve cap went from 6.28 levels brighter than the sleeve face to 0.87 darker. Compare x807–822 at y510–514 against y522–530. The side edges went from 1.53 brighter to 7.11 darker. Medium arm swings, sitting and raised-arm poses still show a hard edge, especially when the shoulder rotates forward. The regular quilting and painted edge behind the ear remain visible at five metres.

### Gait and rendering cost

Reused landing distance, transfer angle and the rotated offset of a flat supporting foot. The update still rounds through the ball position. Compared with 9d97012 across 28,800 frames including turns, stairs, stopping and sitting, all 43 joint rotations and both foot states matched exactly. Across 1,080 alternating quartets of 60 updates per block, median traced gait plus balance went from 23.79 to 22.23 µs per pose. Whole updates with inputs in 1,800 untraced quartets went from 72.05 to 71.05 µs. Reversing load and block order changed the estimated saving from −1.16% to +4.55%. No reliable whole-frame gain or resolution of the historical 255.7 ms hitch.

Godot 4.5.2, Linux llvmpipe, 5 detailed and 123 shared residents throughout. No extra geometry or draws. Four warm-ups then ten draws with readback per launch. Times in milliseconds.

| Preset | Draws | Primitives | Earlier → revised | Reverse order, earlier → revised |
|---|---:|---:|---:|---:|
| Laptop sun | 35 | 974,985 | 1256 → 1360 | 1278 → 1710 |
| Medium shade | 15 | 324,995 | 1276 → 1346 | 1296 → 1313 |

First revised launches peaked at 22.0 and 9.3 seconds. The reverse-order runs peaked at 2.38 and 1.94 seconds after warm-up. We only recorded pipeline counters for the repeat, so the origin of those initial stalls is unverified.

We alternated the earlier and revised meshes and materials in one Laptop process. Two settling draws left extra calls, so we discarded that run. With four settling draws and four samples in each of eight blocks, all measured frames had 35 calls, 974,985 primitives and the same specialization count. Median draw plus readback was 1312 → 1228 ms. Mean differences of block medians were +281 ms in ABBA and −149 ms in BAAB. A was the earlier build. Separate launches were slower after the change and the alternating results disagree by order. These software timings establish neither a speedup nor performance on an M2-class GPU or a MacBook Neo.
