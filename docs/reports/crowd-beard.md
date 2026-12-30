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
