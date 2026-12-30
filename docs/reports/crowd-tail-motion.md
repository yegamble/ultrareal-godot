# Tied hair during a conversation

At five metres two bowed heads on 46362cc carried their hair out behind them. Looking up pushed the hair through the hood. The new ends fall nearer to vertical. There is still a smooth, solid arc between the tie and the tips.

I compared the high tie in [MOT17-09 at 7.8 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=7.8,8.0) and lower tie at [14.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.5,14.7) with loose hair near the shoulder in [MOT17-02 at 15.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15.3,15.5). The lengths fall close to the back with a narrower break at the tips. Different cameras, clothing and head angles make these qualitative references. All images below come from the game.

## Five metres

![Sunlit profile during a nod, main above revised at each instant](../screenshots/realism/crowd-tail-m.png)

Laptop sun, frames 24 and 36. Each pair shows main then revised. An earlier version split the fourth dark tail too high and opened a loop in the silver one. Independent review prompted a later split and a shorter lock tucked against the bundle. Across 43 shape phases the last two rows have a visible separation in profile. The preceding row stays within one output pixel of the edge at this scale.

![Shaded walk, main above revised at each instant](../screenshots/realism/crowd-tail-h.png)

Medium shade, opposite side, frames 0, 18 and 36 while walking. The ends still move mostly as one unit.

![Front check on Medium](../screenshots/realism/crowd-tail-front.png)
![Three-quarter check on Laptop](../screenshots/realism/crowd-tail-angle.png)

Main above revised. The front and three-quarter views are controls. The rigid hairline and the broad, dark sockets still stand out.

Use the five `AGE_CAST` subjects in `people_five_metres.gd` with tied hair and contrasting colours. Force hoodies except on the first, third and fifth walkers. Keep each camera 5 m from the eye target, 42° vertical field of view, 1600 × 900. These are native crops in a controlled preview. Speakers use `ACT_TALK`, 132 ticks at 60 Hz, `talk_phase = tick / 480` and look at (0, dy, 1.25) with dy [0.23, −0.33, 0.42, −0.38, 0] m. Hold 24 frames then advance 12. Walkers move at 1.28 m/s. Orbit by 0.009 rad per moving frame. Start near +79° or −93° for profiles, −7° or +37° for controls.

## Contact and cost

* With the chin lowered about 21°, the end rose 54.6–55.3 mm relative to the tie on main and 13.0–14.5 mm after correction. Six cases cover two speakers at 30, 60 and 120 Hz. Settled deviation from the rigid rest pose was under 0.03 mm.
* The first pitch correction alone made shirt clipping worse. The revised upper-back sweep gives folded hoods more room. A separate CPU sweep tested 480 ticks for each of five bodies, three tops and six gaze targets. Use the individual dy above, then −0.70, +0.70, +0.24, −0.27 and +0.13 m for everyone. Compare skinned triangles by testing for a change of depth order across their overlapping XY projections. The 280 tail faces crossed the tee torso on 9,884 of 14,400 frames and the hood on 6,235. The revision had zero crossings in 43,200 frames. Smallest projected clearance was 1.14 mm at the hood. This covers same-tag trunk and collar faces only. Bags, other identities and GPU precision still need checks.
* Reuse the smoothed pitch and existing tail joint. The near tail retains 148 vertices and the shared version 27. The solver has no contact simulation or additional history.

## Linux measurements

Godot 4.5.2 on an EPYC Linux VM with software Vulkan. The five detailed figures all wear ponytails for this test. The other 123 retain their shared templates. Use the same 1600 × 900 camera pan with 14 draws per process and the last ten timed. Reverse the order for the second run. Each timed interval includes forced draw and image readback.

| Preset | Previous median ms (range) | Revised median ms (range) | Draws | Primitives |
|---|---:|---:|---:|---:|
| Laptop, 0.75 FSR2 | 1,211.2 (1,005–1,467) | 1,014.6 (856–1,441) | 35 | 970,857 |
| Medium, 0.80 FSR2 | 1,433.7 (1,214–2,013) | 1,493.8 (1,260–2,148) | 45 | 1,475,653 |

Both versions submitted 36,422 vertices and 213,663 indices across the five detailed bodies. Their median mesh build time per person was 36.87 → 38.88 ms across 30 batches. Laptop draw time fell 16.2% and Medium rose 4.2%. The ranges overlap. The timing includes the Linux software renderer and its readback, which makes it unsuitable for predicting laptop frame rates.

The median of four alternating headless runs of five detailed pose updates was 278 → 277.5 µs walking and 250.5 → 249.5 µs changing activities (1,450 measured ticks per run). The earlier rotation-based version composed the whole head chain again. Reusing the controls cost 266 versus 277.5 µs in their paired walking runs. Differences against main are too small to claim a speedup. These are Linux checks. Mac and hardware GPU results remain open.

## Frame stalls

After an earlier 52.72 ms debris callback, the walk test now records the counts of bodies, fragments and waiting bodies at each physics tick. It retains the largest debris total even when a different frame takes longest. The first two sampled High traces saw empty debris queues at all four peaks, none over 4.25 ms. Two IPC walks failed the existing 60 ms people limit.

* With the earlier pose, frame 1220 reached 189.44 ms. People took 91.22 ms, including 23.31 ms of visibility and 22.37 ms of crowd commit with zero uploads.
* On this revision, frame 702 reached 769.78 ms. People took 558.12 ms, hair 0.124 ms and the actual leg solves 0.185 ms. Of 322.50 ms in the leg phase, 283.92 ms fell between the timed sections. The Linux sampler had a 261.78 ms gap and observed two cgroup throttles. On a separate vCPU the same sum of 1,100 squares, repeated after 4 ms sleeps, took up to 43.81 ms of thread time during that frame against a run median of 0.09 ms.
* A third trace without the separate calculation passed IPC but failed native. Frame 1710 reached 237.90 ms with 66.55 ms of people work. A 132.14 ms gap between the first two physics ticks dominated the 136.44 ms physics interval. The sampler saw 230 ms of virtual CPU steal across the sample window.

This is evidence of shared machine interference. It cannot identify the historical 255.7 ms event. No time was subtracted or limits changed. An experimental buffer split saved about 4 µs per static commit but showed no reliable improvement across all 128 submissions. It stays out of the game.

The ordinary High walk pair without external sampling then passed. The IPC and native people peaks were 27.73 and 19.89 ms. Their longest frames were 73.41 and 37.79 ms. A passing repeat leaves the earlier stalls open.
